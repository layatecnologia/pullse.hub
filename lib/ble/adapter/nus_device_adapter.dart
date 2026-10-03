import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import 'package:unlimit_hub_flutter/ble/parser/nus_commands.dart';
import 'package:unlimit_hub_flutter/ble/parser/nus_parser.dart';
import 'package:unlimit_hub_flutter/ble/protocol/device_protocol.dart';
import 'package:unlimit_hub_flutter/ble/queue/command_queue.dart';
import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';

// ── NUS UUIDs (confirmado Fase 2) ────────────────────────────────────────────

const _uuidNusService = '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e';
const _uuidNusWrite   = '6e400002-b5a3-f393-e0a9-e50e24dcca9e'; // WRITE_NO_RESPONSE
const _uuidNusNotify  = '6e400003-b5a3-f393-e0a9-e50e24dcca9e'; // NOTIFY

// ── Configurações ─────────────────────────────────────────────────────────────

/// Threshold circuit breaker (falhas consecutivas)
const _circuitBreakerThreshold = 5;

/// Backoff exponencial em segundos
const _backoffSteps = [1, 2, 5, 10, 30];

/// Intervalo de polling SpO2 (SpO2 interrompe HR — retomado após leitura)
const _spo2PollInterval = Duration(minutes: 2);

/// Timeout discover services (hardcoded SDK — ver CLAUDE.md)
const _discoverTimeout = Duration(seconds: 40);

/// Tempo de espera após startSpO2 antes de retomar HR
const _spo2ReadWindow = Duration(seconds: 12);

/// Adapter BLE para H59 via NUS proprietário (Nordic UART Service).
///
/// Implementa [DeviceProtocol].
///
/// Fluxo de métricas:
///   - BPM realtime: ~1/s via startRealtimeHR → notifyKey=105, type=6
///   - SpO2: poll a cada 2 min — para HR, aguarda resposta (type=14), retoma HR
///   - Passos/Calorias: snapshot na conexão, delta a cada 30 s
///   - Bateria: na conexão + a cada 5 min
///
/// Nota: SpO2 interrompe HR streaming — padrão confirmado Fase 2/3.
class NusDeviceAdapter implements DeviceProtocol {
  final Logger _log;

  @override
  final String mac;

  @override
  final String hubId;

  // ── State ─────────────────────────────────────────────────────────────────

  DeviceState _state = DeviceState.disconnected;
  final _stateCtrl = StreamController<DeviceState>.broadcast();
  final _eventCtrl = StreamController<DeviceEvent>.broadcast();

  @override
  DeviceState get currentState => _state;

  @override
  Stream<DeviceState> get stateStream => _stateCtrl.stream;

  @override
  Stream<DeviceEvent> get events => _eventCtrl.stream;

  // ── Circuit breaker ───────────────────────────────────────────────────────

  int _consecutiveFailures = 0;
  bool _circuitOpen = false;
  bool _intentional = false;

  // ── Internals ─────────────────────────────────────────────────────────────

  BluetoothDevice? _device;
  BluetoothCharacteristic? _writeChar;
  BluetoothCharacteristic? _notifyChar;
  CommandQueue? _queue;

  StreamSubscription? _connSub;
  StreamSubscription? _notifySub;
  Timer? _spo2Timer;
  Timer? _batteryTimer;
  Timer? _stepsTimer;
  Timer? _reconnectTimer;

  int _backoffIndex = 0;

  // Passos/calorias — snapshot para calcular delta
  int _lastSteps    = 0;
  int _lastCalories = 0;
  bool _firstSport  = true;

  NusDeviceAdapter({
    required this.mac,
    required this.hubId,
    Logger? logger,
  }) : _log = logger ?? Logger();

  // ── DeviceProtocol ────────────────────────────────────────────────────────

  @override
  Future<void> connect() async {
    if (_state == DeviceState.connecting || _state == DeviceState.streaming) return;
    if (_circuitOpen) {
      _log.w('[$mac] circuit breaker aberto — connect bloqueado');
      return;
    }
    _intentional = false;
    await _doConnect();
  }

  @override
  Future<void> disconnect() async {
    _intentional = true;
    _cancelTimers();
    _queue?.cancel('disconnect');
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
    _intentional = true;
    _cancelTimers();
    _queue?.dispose();
    _connSub?.cancel();
    _notifySub?.cancel();
    _device?.disconnect();
    _stateCtrl.close();
    _eventCtrl.close();
    _log.d('[$mac] recursos liberados');
  }

  // ── Private — conexão ──────────────────────────────────────────────────────

  Future<void> _doConnect() async {
    _setState(DeviceState.connecting);
    _log.i('[$mac] conectando via NUS');

    // H59 requer scanTheDevice por MAC — nunca filtrar por nome (ver CLAUDE.md).
    //
    // IMPORTANTE (corrigido 2026-07-01): o código anterior nunca esperava
    // por um resultado de scan — chamava `_device!.connect()` logo depois de
    // *iniciar* o scan (fire-and-forget), sem checar se o device foi
    // realmente encontrado. Também evitamos o filtro nativo `withRemoteIds`:
    // ele raramente retorna resultado em hardware Android real — mesmo
    // problema já enfrentado e contornado em pullse.setup/scan_screen.dart,
    // que faz scan amplo (sem filtro) e compara o MAC manualmente nos
    // resultados. Replicamos essa mesma abordagem aqui.
    try {
      if (!FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));
      }

      final results = await FlutterBluePlus.onScanResults
          .timeout(const Duration(seconds: 15))
          .firstWhere(
            (results) => results.any(
              (r) => r.device.remoteId.str.toUpperCase() == mac.toUpperCase(),
            ),
          );

      _device = results
          .firstWhere(
            (r) => r.device.remoteId.str.toUpperCase() == mac.toUpperCase(),
          )
          .device;
    } catch (e) {
      _log.w('[$mac] scan não encontrou o device: $e — tentando conectar direto por MAC (fallback)');
      _device = BluetoothDevice.fromId(mac);
    }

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
    _connSub?.cancel();
    _connSub = _device!.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected && !_intentional) {
        _log.w('[$mac] desconexão inesperada');
        _onUnexpectedDisconnect();
      }
    });

    // Discover services (timeout 40s — hardcoded SDK)
    List<BluetoothService> services;
    try {
      services = await _device!.discoverServices().timeout(_discoverTimeout);
    } catch (e) {
      _onFailure('discoverServices falhou: $e');
      return;
    }

    final ok = _findNusCharacteristics(services);
    if (!ok) {
      _onFailure('NUS characteristics não encontradas — UUID inesperado?');
      return;
    }

    // Subscribe notify
    try {
      await _notifyChar!.setNotifyValue(true);
    } catch (e) {
      _onFailure('setNotify falhou: $e');
      return;
    }

    // Inicializar CommandQueue
    _queue?.dispose();
    _queue = CommandQueue(
      tag: mac,
      logger: _log,
      onWrite: (bytes) => _writeChar!.write(
        bytes,
        withoutResponse: true,
      ),
    );

    // Subscribe incoming frames
    _notifySub?.cancel();
    _notifySub = _notifyChar!.lastValueStream.listen(_onNotify);

    // Sucesso
    _consecutiveFailures = 0;
    _backoffIndex = 0;
    _firstSport   = true;
    _setState(DeviceState.streaming);
    _log.i('[$mac] NUS streaming iniciado');
    _emitEvent(DeviceEvent.stateChanged(
      mac: mac,
      hubId: hubId,
      state: DeviceState.streaming,
      timestamp: DateTime.now().toUtc(),
    ));

    // Iniciar HR realtime
    _startRealtimeHr();

    // Bateria imediata + poll a cada 5 min
    _requestBattery();
    _batteryTimer?.cancel();
    _batteryTimer = Timer.periodic(const Duration(minutes: 5), (_) => _requestBattery());

    // Passos imediatos + poll a cada 30 s
    _requestSteps();
    _stepsTimer?.cancel();
    _stepsTimer = Timer.periodic(const Duration(seconds: 30), (_) => _requestSteps());

    // Poll SpO2 a cada 2 min
    _spo2Timer?.cancel();
    _spo2Timer = Timer.periodic(_spo2PollInterval, (_) => _doSpo2Cycle());
  }

  bool _findNusCharacteristics(List<BluetoothService> services) {
    for (final svc in services) {
      if (svc.uuid.str128.toLowerCase() != _uuidNusService) continue;
      for (final c in svc.characteristics) {
        final uuid = c.uuid.str128.toLowerCase();
        if (uuid == _uuidNusWrite)   _writeChar  = c;
        if (uuid == _uuidNusNotify)  _notifyChar = c;
      }
    }
    if (_writeChar == null || _notifyChar == null) {
      _log.e('[$mac] writeChar=$_writeChar notifyChar=$_notifyChar');
      return false;
    }
    return true;
  }

  // ── Private — comandos ────────────────────────────────────────────────────

  void _startRealtimeHr() {
    _queue?.enqueue(
      NusCommands.startRealtimeHr(),
      id: 'startHR',
      expectedAckKey: kNusKeyHeartRate,
    ).catchError((e) => _log.w('[$mac] startHR: $e'));
  }

  void _stopRealtimeHr() {
    _queue?.enqueue(
      NusCommands.stopRealtimeHr(),
      id: 'stopHR',
      expectedAckKey: kNusKeyStopHr,
    ).catchError((e) => _log.w('[$mac] stopHR: $e'));
  }

  void _requestBattery() {
    if (_state != DeviceState.streaming) return;
    _queue?.enqueue(
      NusCommands.requestBattery(),
      id: 'reqBattery',
      expectedAckKey: kNusKeyBattery,
    ).catchError((e) => _log.w('[$mac] reqBattery: $e'));
  }

  void _requestSteps() {
    if (_state != DeviceState.streaming) return;
    _queue?.enqueue(
      NusCommands.requestStepsToday(),
      id: 'reqSteps',
      expectedAckKey: kNusKeySport,
    ).catchError((e) => _log.w('[$mac] reqSteps: $e'));
  }

  /// Ciclo SpO2: para HR → inicia SpO2 → aguarda janela → retoma HR.
  Future<void> _doSpo2Cycle() async {
    if (_state != DeviceState.streaming || _intentional) return;
    _log.d('[$mac] iniciando ciclo SpO2');

    // Para HR antes de medir SpO2 (confirmado Fase 3 — SpO2 interrompe HR)
    _stopRealtimeHr();
    await Future.delayed(const Duration(milliseconds: 500));

    _queue?.enqueue(
      NusCommands.startSpo2(),
      id: 'startSpO2',
      expectedAckKey: kNusKeyHeartRate, // H59 responde com notifyKey=105, type=14
    ).catchError((e) => _log.w('[$mac] startSpO2: $e'));

    // Aguarda janela de leitura SpO2 antes de retomar HR
    await Future.delayed(_spo2ReadWindow);

    if (!_intentional && _state == DeviceState.streaming) {
      _startRealtimeHr();
    }
  }

  // ── Private — parse incoming ───────────────────────────────────────────────

  void _onNotify(List<int> frame) {
    if (frame.isEmpty) return;

    final header  = NusParser.parseHeader(frame);
    final payload = NusParser.extractPayload(frame);

    // Notifica ACK na fila antes de processar dados
    _queue?.notifyAck(header.notifyKey);

    if (header.isError) {
      _log.w('[$mac] frame com isError notifyKey=${header.notifyKey}');
      return;
    }

    switch (header.notifyKey) {
      case kNusKeyHeartRate:
        _handleHeartRate(payload);

      case kNusKeyBattery:
        final r = NusParser.parseBattery(payload);
        if (r != null) {
          _log.d('[$mac] Bateria=${r.percent}% charging=${r.charging}');
          _emitEvent(DeviceEvent.battery(
            mac: mac,
            hubId: hubId,
            percent: r.percent,
            timestamp: DateTime.now().toUtc(),
          ));
        }

      case kNusKeySport:
        final r = NusParser.parseSport(payload);
        if (r != null) _handleSport(r);

      default:
        _log.d('[$mac] notifyKey=${header.notifyKey} — sem handler');
    }
  }

  void _handleHeartRate(List<int> payload) {
    if (payload.isEmpty) return;
    final type = payload[0] & 0xFF;

    if (type == kHrTypeRealtime) {
      final r = NusParser.parseBpm(payload);
      if (r != null) {
        _log.d('[$mac] BPM=${r.bpm}');
        _emitEvent(DeviceEvent.bpm(
          mac: mac,
          hubId: hubId,
          bpm: r.bpm,
          timestamp: DateTime.now().toUtc(),
        ));
      }
      return;
    }

    if (type == kHrTypeBoRawData) {
      final r = NusParser.parseSpo2(payload);
      if (r != null) {
        _log.d('[$mac] SpO2=${r.spo2Percent}%');
        _emitEvent(DeviceEvent.spo2(
          mac: mac,
          hubId: hubId,
          spo2Percent: r.spo2Percent,
          timestamp: DateTime.now().toUtc(),
        ));
      }
      return;
    }

    _log.d('[$mac] HR type=$type — ignorado');
  }

  void _handleSport(NusSportResult r) {
    if (_firstSport) {
      // Primeiro snapshot — salvar baseline
      _lastSteps    = r.totalSteps;
      _lastCalories = r.calories;
      _firstSport   = false;
      _log.d('[$mac] Sport baseline steps=${r.totalSteps} kcal=${r.calories}');
    }

    // Deltas (dia corrente — valor absoluto acumulado desde meia-noite)
    final deltaSteps    = r.totalSteps - _lastSteps;
    final deltaCalories = r.calories   - _lastCalories;
    _lastSteps    = r.totalSteps;
    _lastCalories = r.calories;

    _log.d('[$mac] Sport +$deltaSteps passos +$deltaCalories kcal');
    _emitEvent(DeviceEvent.steps(
      mac: mac,
      hubId: hubId,
      steps: r.totalSteps,
      calories: r.calories.toDouble(),
      timestamp: DateTime.now().toUtc(),
    ));
  }

  // ── Private — falhas / reconexão ──────────────────────────────────────────

  void _onFailure(String reason) {
    _consecutiveFailures++;
    _log.e('[$mac] falha #$_consecutiveFailures: $reason');
    _emitEvent(DeviceEvent.error(
      mac: mac,
      hubId: hubId,
      errorCode: 'NUS_FAILURE',
      message: reason,
      timestamp: DateTime.now().toUtc(),
    ));

    if (_consecutiveFailures >= _circuitBreakerThreshold) {
      _circuitOpen = true;
      _setState(DeviceState.degraded);
      _emitEvent(DeviceEvent.stateChanged(
        mac: mac,
        hubId: hubId,
        state: DeviceState.degraded,
        timestamp: DateTime.now().toUtc(),
      ));
      _log.e('[$mac] circuit breaker aberto');
      return;
    }

    _scheduleReconnect();
  }

  void _onUnexpectedDisconnect() {
    _cancelTimers();
    _notifySub?.cancel();
    _queue?.cancel('disconnected');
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
    if (_intentional || _circuitOpen) return;
    final idx = _backoffIndex.clamp(0, _backoffSteps.length - 1);
    final secs = _backoffSteps[idx];
    _backoffIndex = (_backoffIndex + 1).clamp(0, _backoffSteps.length - 1);
    _log.i('[$mac] reconexão em ${secs}s (attempt $_consecutiveFailures)');
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: secs), () {
      if (!_intentional && !_circuitOpen) _doConnect();
    });
  }

  void _cancelTimers() {
    _spo2Timer?.cancel();
    _batteryTimer?.cancel();
    _stepsTimer?.cancel();
    _reconnectTimer?.cancel();
  }

  void _setState(DeviceState s) {
    _state = s;
    if (!_stateCtrl.isClosed) _stateCtrl.add(s);
  }

  void _emitEvent(DeviceEvent e) {
    if (!_eventCtrl.isClosed) _eventCtrl.add(e);
  }
}
