import 'dart:async';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import 'package:unlimit_hub_flutter/ble/hrv/hrv_calculator.dart';
import 'package:unlimit_hub_flutter/ble/parser/standard_hrm_parser.dart';
import 'package:unlimit_hub_flutter/ble/protocol/device_protocol.dart';
import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';
import 'package:unlimit_hub_flutter/domain/model/hrv_reading.dart';

/// UUIDs — Bluetooth SIG Heart Rate Profile
const _uuidHrService = '0000180d-0000-1000-8000-00805f9b34fb';
const _uuidHrMeasurement = '00002a37-0000-1000-8000-00805f9b34fb';
const _uuidBatteryService = '0000180f-0000-1000-8000-00805f9b34fb';
const _uuidBatteryLevel = '00002a19-0000-1000-8000-00805f9b34fb';

/// Circuit breaker: falhas consecutivas antes de entrar em DEGRADED
const _circuitBreakerThreshold = 5;

/// Backoff exponencial em segundos: 1 → 2 → 5 → 10 → 30
const _backoffSteps = [1, 2, 5, 10, 30];

/// Intervalo de polling de bateria após conexão inicial
const _batteryPollInterval = Duration(minutes: 5);

/// Adapter BLE para devices GATT padrão (H1 e HW9).
///
/// Implementa [DeviceProtocol].
/// Gerencia ciclo de vida completo: scan → connect → subscribe → reconexão.
///
/// **Não usar diretamente** — sempre criar via [HubManager].
class StandardHrmAdapter implements DeviceProtocol {
  final Logger _log;

  @override
  final String mac;

  @override
  final String hubId;

  // ── State ─────────────────────────────────────────────────────────────────

  DeviceState _state = DeviceState.disconnected;
  final _stateController = StreamController<DeviceState>.broadcast();
  final _eventController = StreamController<DeviceEvent>.broadcast();
  final _hrvController   = StreamController<HrvReading>.broadcast();
  final _hrv = HrvCalculator(windowSize: 20);

  @override
  DeviceState get currentState => _state;

  @override
  Stream<DeviceState> get stateStream => _stateController.stream;

  @override
  Stream<DeviceEvent> get events => _eventController.stream;

  /// Stream de leituras HRV (RMSSD) — só emite se o device enviar RRI em 0x2A37.
  Stream<HrvReading> get hrvStream => _hrvController.stream;

  // ── Circuit breaker ───────────────────────────────────────────────────────

  int _consecutiveFailures = 0;
  bool _circuitOpen = false;
  bool _intentionalDisconnect = false;

  // ── Internals ─────────────────────────────────────────────────────────────

  BluetoothDevice? _device;
  StreamSubscription? _connectionSub;
  StreamSubscription? _hrSub;
  StreamSubscription? _batterySub;
  Timer? _batteryPollTimer;
  Timer? _reconnectTimer;
  int _backoffIndex = 0;

  StandardHrmAdapter({
    required this.mac,
    required this.hubId,
    Logger? logger,
  }) : _log = logger ?? Logger();

  // ── DeviceProtocol ────────────────────────────────────────────────────────

  @override
  Future<void> connect() async {
    if (_state == DeviceState.connecting || _state == DeviceState.streaming) {
      _log.d('[$mac] connect() ignorado — já em estado $_state');
      return;
    }
    if (_circuitOpen) {
      _log.w('[$mac] connect() bloqueado — circuit breaker aberto');
      return;
    }
    _intentionalDisconnect = false;
    await _doConnect();
  }

  @override
  Future<void> disconnect() async {
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _backoffIndex = 0;
    await _device?.disconnect();
    _setState(DeviceState.disconnected);
    _log.i('[$mac] desconectado (intencional)');
  }

  @override
  void resetCircuit() {
    _circuitOpen = false;
    _consecutiveFailures = 0;
    _setState(DeviceState.disconnected);
    _log.i('[$mac] circuit breaker resetado');
  }

  @override
  void release() {
    _intentionalDisconnect = true;
    _reconnectTimer?.cancel();
    _batteryPollTimer?.cancel();
    _connectionSub?.cancel();
    _hrSub?.cancel();
    _batterySub?.cancel();
    _device?.disconnect();
    _stateController.close();
    _eventController.close();
    _hrvController.close();
    _hrv.reset();
    _log.d('[$mac] recursos liberados');
  }

  // ── Private ───────────────────────────────────────────────────────────────

  Future<void> _doConnect() async {
    _setState(DeviceState.connecting);
    _log.i('[$mac] iniciando conexão BLE');

    // Conecta direto por MAC, sem scan prévio.
    //
    // Auditoria 2026-07-17 (log de conexão real do usuário): o scan amplo
    // de 10s abaixo SEMPRE estourava o timeout ("No stream event") e
    // SEMPRE caía no fallback "conectar direto por MAC" — nunca uma vez
    // encontrou o device via onScanResults neste hardware/versão do
    // Android. Isso custava ~10s fixos por TENTATIVA (inclusive em cada
    // retry do backoff — ver _scheduleReconnect), multiplicado pelo número
    // de pulseiras conectando ao mesmo tempo (ver
    // HubViewModel._autoConnectDispositivos): a causa principal do "quase
    // um minuto pra conectar" reportado, e parte da causa dos
    // GATT_CONNECTION_TIMEOUT(147)/ANDROID_SPECIFIC_ERROR(133) (scans
    // repetidos e conexões concorrentes disputando o rádio BLE).
    //
    // Diferente do H59 (NusDeviceAdapter), que precisa de scanTheDevice(mac)
    // por exigência da SDK (ver checklist BLE do CLAUDE.md) — H1/HW9 são
    // GATT padrão e BluetoothDevice.fromId(mac) basta pra conectar direto,
    // exatamente como o fallback já vinha fazendo 100% das vezes.
    _device = BluetoothDevice.fromId(mac);

    try {
      await _device!.connect(
        // TODO: trocar para License.commercial antes de lançar comercialmente
        // (flutter_blue_plus 2.x exige licença paga para uso comercial).
        license: License.nonprofit,
        autoConnect: false,
        timeout: const Duration(seconds: 15),
      );
    } catch (e) {
      _onFailure('connect falhou: $e');
      return;
    }

    // Monitorar desconexão inesperada
    _connectionSub?.cancel();
    _connectionSub = _device!.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected && !_intentionalDisconnect) {
        _log.w('[$mac] desconexão inesperada');
        _onUnexpectedDisconnect();
      }
    });

    // Discover services
    List<BluetoothService> services;
    try {
      services = await _device!.discoverServices()
          .timeout(const Duration(seconds: 40)); // timeout hardcoded SDK
    } catch (e) {
      _onFailure('discoverServices falhou: $e');
      return;
    }

    final subscribed = await _subscribeCharacteristics(services);
    if (!subscribed) {
      _onFailure('subscribe falhou — characteristics não encontradas');
      return;
    }

    // Sucesso
    _consecutiveFailures = 0;
    _backoffIndex = 0;
    _setState(DeviceState.streaming);
    _log.i('[$mac] streaming iniciado');

    _emitEvent(DeviceEvent.stateChanged(
      mac: mac,
      hubId: hubId,
      state: DeviceState.streaming,
      timestamp: DateTime.now().toUtc(),
    ));

    // Polling de bateria periódico
    _batteryPollTimer?.cancel();
    _batteryPollTimer = Timer.periodic(_batteryPollInterval, (_) {
      _readBattery(services);
    });
  }

  Future<bool> _subscribeCharacteristics(List<BluetoothService> services) async {
    BluetoothCharacteristic? hrChar;
    BluetoothCharacteristic? battChar;

    for (final service in services) {
      final sUuid = service.uuid.str128.toLowerCase();

      if (sUuid == _uuidHrService) {
        for (final c in service.characteristics) {
          if (c.uuid.str128.toLowerCase() == _uuidHrMeasurement) {
            hrChar = c;
          }
        }
      }

      if (sUuid == _uuidBatteryService) {
        for (final c in service.characteristics) {
          if (c.uuid.str128.toLowerCase() == _uuidBatteryLevel) {
            battChar = c;
          }
        }
      }
    }

    if (hrChar == null) {
      _log.e('[$mac] 0x2A37 não encontrado');
      return false;
    }

    // Subscribe HR Measurement
    try {
      await hrChar.setNotifyValue(true);
      _hrSub?.cancel();
      _hrSub = hrChar.lastValueStream.listen((bytes) {
        _onHrNotify(bytes);
      });
      _log.d('[$mac] subscribed 0x2A37');
    } catch (e) {
      _log.e('[$mac] subscribe 0x2A37 falhou: $e');
      return false;
    }

    // Subscribe + Read bateria (opcional — nem todos os devices reportam)
    if (battChar != null) {
      try {
        // Leitura inicial
        final battBytes = await battChar.read();
        _onBatteryData(battBytes);

        // Subscribe NOTIFY se disponível
        if (battChar.properties.notify) {
          await battChar.setNotifyValue(true);
          _batterySub?.cancel();
          _batterySub = battChar.lastValueStream.listen(_onBatteryData);
          _log.d('[$mac] subscribed 0x2A19 NOTIFY');
        } else {
          _log.d('[$mac] 0x2A19 READ only — polling via timer');
        }
      } catch (e) {
        _log.w('[$mac] bateria não disponível: $e');
        // Não fatal — continua sem bateria
      }
    }

    return true;
  }

  void _onHrNotify(List<int> bytes) {
    final bpm = StandardHrmParser.parseBpm(bytes);
    if (bpm == null || bpm <= 0) return;

    final now = DateTime.now().toUtc();

    _emitEvent(DeviceEvent.bpm(
      mac: mac,
      hubId: hubId,
      bpm: bpm,
      timestamp: now,
    ));

    // RR intervals — presentes apenas se o device suportar (H1 chest strap)
    final rri = StandardHrmParser.parseRrIntervals(bytes);
    if (rri.isNotEmpty) {
      final rmssd = _hrv.addSamples(rri);
      if (rmssd != null) {
        _log.d('[$mac] HRV RMSSD=${rmssd}ms (${rri.length} RRI)');
        if (!_hrvController.isClosed) {
          _hrvController.add(HrvReading(
            mac:       mac,
            hubId:     hubId,
            rmssd:     rmssd,
            rriMs:     List.unmodifiable(rri),
            timestamp: now,
          ));
        }
      }
    }
  }

  void _onBatteryData(List<int> bytes) {
    if (bytes.isEmpty) return;
    final percent = bytes[0].clamp(0, 100);
    _emitEvent(DeviceEvent.battery(
      mac: mac,
      hubId: hubId,
      percent: percent,
      timestamp: DateTime.now().toUtc(),
    ));
  }

  Future<void> _readBattery(List<BluetoothService> services) async {
    for (final service in services) {
      if (service.uuid.str128.toLowerCase() != _uuidBatteryService) continue;
      for (final c in service.characteristics) {
        if (c.uuid.str128.toLowerCase() == _uuidBatteryLevel) {
          try {
            final bytes = await c.read();
            _onBatteryData(bytes);
          } catch (e) {
            _log.w('[$mac] poll bateria falhou: $e');
          }
          return;
        }
      }
    }
  }

  void _onFailure(String reason) {
    _consecutiveFailures++;
    _log.e('[$mac] falha #$_consecutiveFailures: $reason');

    _emitEvent(DeviceEvent.error(
      mac: mac,
      hubId: hubId,
      errorCode: 'BLE_FAILURE',
      message: reason,
      timestamp: DateTime.now().toUtc(),
    ));

    if (_consecutiveFailures >= _circuitBreakerThreshold) {
      _circuitOpen = true;
      _setState(DeviceState.degraded);
      _log.e('[$mac] circuit breaker aberto após $_consecutiveFailures falhas');
      _emitEvent(DeviceEvent.stateChanged(
        mac: mac,
        hubId: hubId,
        state: DeviceState.degraded,
        timestamp: DateTime.now().toUtc(),
      ));
      return;
    }

    _scheduleReconnect();
  }

  void _onUnexpectedDisconnect() {
    _hrSub?.cancel();
    _batterySub?.cancel();
    _batteryPollTimer?.cancel();
    _setState(DeviceState.disconnected);
    _emitEvent(DeviceEvent.stateChanged(
      mac: mac,
      hubId: hubId,
      state: DeviceState.disconnected,
      timestamp: DateTime.now().toUtc(),
    ));
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_intentionalDisconnect || _circuitOpen) return;

    final idx = _backoffIndex.clamp(0, _backoffSteps.length - 1);
    final seconds = _backoffSteps[idx];
    _backoffIndex = (_backoffIndex + 1).clamp(0, _backoffSteps.length - 1);

    _log.i('[$mac] reconexão em ${seconds}s (tentativa ${_consecutiveFailures})');

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      if (!_intentionalDisconnect && !_circuitOpen) {
        _doConnect();
      }
    });
  }

  void _setState(DeviceState newState) {
    _state = newState;
    if (!_stateController.isClosed) {
      _stateController.add(newState);
    }
  }

  void _emitEvent(DeviceEvent event) {
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }
}
