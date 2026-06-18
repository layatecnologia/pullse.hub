import 'dart:async';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import 'package:unlimit_hub_flutter/ble/adapter/nus_device_adapter.dart';
import 'package:unlimit_hub_flutter/ble/adapter/standard_hrm_adapter.dart';
import 'package:unlimit_hub_flutter/ble/protocol/device_protocol.dart';
import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';
import 'package:unlimit_hub_flutter/domain/model/hrv_reading.dart';

// ── UUID de advertising do NUS (H59) ─────────────────────────────────────────

/// Prefixo do service UUID NUS (6e40fff0-...).
/// Usado para detectar H59 durante advertising.
const _uuidNusPrefix = '6e40fff0';

// ── Limites por plataforma ────────────────────────────────────────────────────

/// Máximo de devices simultâneos.
/// Android: stack BLE suporta ~7-8 conexões GATT confiáveis.
/// iOS: CoreBluetooth suporta ~20.
int get _maxDevices => Platform.isIOS ? 20 : 8;

/// Estado agregado de um device no HubManager.
class DeviceStatus {
  final String mac;
  final String name;
  final DeviceState state;
  final DeviceProtocol adapter;

  const DeviceStatus({
    required this.mac,
    required this.name,
    required this.state,
    required this.adapter,
  });

  DeviceStatus copyWith({DeviceState? state}) => DeviceStatus(
        mac: mac,
        name: name,
        state: state ?? this.state,
        adapter: adapter,
      );
}

/// Gerenciador central de devices BLE — Fase 4C.
///
/// Responsabilidades:
/// - Manter `mac → DeviceProtocol` para todos os devices conectados
/// - Detectar tipo de adapter pelo UUID de advertising (NUS vs GATT padrão)
/// - Expor stream central de [DeviceEvent] de todos os devices
/// - Expor stream de status agregado `Map<mac, DeviceStatus>`
/// - Enforçar limite por plataforma ([_maxDevices])
/// - Gerenciar ciclo de vida dos adapters (connect / disconnect / release)
///
/// **Thread-safety:** todos os métodos devem ser chamados na UI isolate.
/// Os adapters internamente usam flutter_blue_plus que já lida com threading.
class HubManager {
  final String hubId;
  final Logger _log;

  // ── State ─────────────────────────────────────────────────────────────────

  final _adapters = <String, DeviceProtocol>{};
  final _status   = <String, DeviceStatus>{};

  /// Stream central de eventos de todos os devices.
  final _eventCtrl = StreamController<DeviceEvent>.broadcast();

  /// Stream de snapshots do mapa de status (emite a cada mudança).
  final _statusCtrl = StreamController<Map<String, DeviceStatus>>.broadcast();

  /// Stream de leituras HRV (RMSSD) — emitidas pelos StandardHrmAdapters.
  final _hrvCtrl = StreamController<HrvReading>.broadcast();

  Stream<DeviceEvent> get events => _eventCtrl.stream;
  Stream<Map<String, DeviceStatus>> get statusStream => _statusCtrl.stream;
  Stream<HrvReading> get hrvStream => _hrvCtrl.stream;

  /// Snapshot atual — útil para leitura síncrona.
  Map<String, DeviceStatus> get currentStatus => Map.unmodifiable(_status);

  final _subs = <String, List<StreamSubscription>>{};

  HubManager({
    required this.hubId,
    Logger? logger,
  }) : _log = logger ?? Logger();

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Conecta um device identificado pelo [ScanResult].
  ///
  /// Detecta automaticamente o tipo de adapter pelo UUID de advertising.
  /// Lança [StateError] se limite de devices atingido.
  Future<void> connectFromScan(ScanResult result) async {
    final mac = result.device.remoteId.str.toUpperCase();

    if (_adapters.containsKey(mac)) {
      _log.d('[$mac] já gerenciado — ignorando');
      return;
    }

    if (_adapters.length >= _maxDevices) {
      _log.e('HubManager: limite de $_maxDevices devices atingido');
      throw StateError('Limite de $_maxDevices devices atingido');
    }

    final name = result.advertisementData.advName.isNotEmpty
        ? result.advertisementData.advName
        : mac;

    final adapter = _createAdapter(result);
    _register(mac, name, adapter);
    await adapter.connect();
  }

  /// Conecta um device por MAC + nome (sem ScanResult — uso manual/config).
  ///
  /// [isNus] force-seta o tipo; se null, tenta detectar via scan.
  Future<void> connectByMac(String mac, {String? name, bool? isNus}) async {
    final macUpper = mac.toUpperCase();

    if (_adapters.containsKey(macUpper)) {
      _log.d('[$macUpper] já gerenciado — ignorando');
      return;
    }

    if (_adapters.length >= _maxDevices) {
      throw StateError('Limite de $_maxDevices devices atingido');
    }

    final DeviceProtocol adapter;
    if (isNus == true) {
      adapter = NusDeviceAdapter(mac: macUpper, hubId: hubId);
    } else {
      adapter = StandardHrmAdapter(mac: macUpper, hubId: hubId);
    }

    _register(macUpper, name ?? macUpper, adapter);
    await adapter.connect();
  }

  /// Desconecta e remove um device.
  Future<void> disconnect(String mac) async {
    final key = mac.toUpperCase();
    await _adapters[key]?.disconnect();
    _unregister(key);
  }

  /// Reseta circuit breaker e reconecta.
  Future<void> resetAndReconnect(String mac) async {
    final key = mac.toUpperCase();
    _adapters[key]?.resetCircuit();
    await _adapters[key]?.connect();
  }

  /// Desconecta todos e libera recursos.
  Future<void> releaseAll() async {
    for (final mac in List.of(_adapters.keys)) {
      _adapters[mac]?.release();
      _cancelSubs(mac);
    }
    _adapters.clear();
    _status.clear();
    _eventCtrl.close();
    _statusCtrl.close();
    _hrvCtrl.close();
    _log.i('HubManager: todos os adapters liberados');
  }

  /// Lista de MACs atualmente gerenciados.
  List<String> get connectedMacs => List.unmodifiable(_adapters.keys);

  int get deviceCount => _adapters.length;

  // ── Private ────────────────────────────────────────────────────────────────

  /// Detecta tipo de adapter pelo advertising.
  ///
  /// H59 anuncia o service UUID NUS (6e40fff0-...).
  /// H1/HW9 anunciam o HR service (0000180d-...) ou nada específico.
  DeviceProtocol _createAdapter(ScanResult result) {
    final mac = result.device.remoteId.str.toUpperCase();
    final services = result.advertisementData.serviceUuids
        .map((u) => u.str128.toLowerCase())
        .toList();

    final isNus = services.any((u) => u.startsWith(_uuidNusPrefix));

    _log.i('[$mac] tipo detectado: ${isNus ? "NUS (H59)" : "StandardHRM (H1/HW9)"}');

    if (isNus) {
      return NusDeviceAdapter(mac: mac, hubId: hubId, logger: _log);
    }
    return StandardHrmAdapter(mac: mac, hubId: hubId, logger: _log);
  }

  void _register(String mac, String name, DeviceProtocol adapter) {
    _adapters[mac] = adapter;
    _status[mac] = DeviceStatus(
      mac: mac,
      name: name,
      state: DeviceState.connecting,
      adapter: adapter,
    );
    _emitStatus();

    final stateSub = adapter.stateStream.listen((state) {
      _status[mac] = _status[mac]!.copyWith(state: state);
      _emitStatus();
      _log.d('[$mac] estado → $state');
    });

    final eventSub = adapter.events.listen((event) {
      if (!_eventCtrl.isClosed) _eventCtrl.add(event);
    });

    // HRV stream — apenas StandardHrmAdapter emite isso
    StreamSubscription? hrvSub;
    if (adapter is StandardHrmAdapter) {
      hrvSub = adapter.hrvStream.listen((hrv) {
        if (!_hrvCtrl.isClosed) _hrvCtrl.add(hrv);
      });
    }

    _subs[mac] = [stateSub, eventSub, if (hrvSub != null) hrvSub];
    _log.i('[$mac] registrado como "$name" (${_adapters.length}/$_maxDevices)');
  }

  void _unregister(String mac) {
    _cancelSubs(mac);
    _adapters.remove(mac);
    _status.remove(mac);
    _emitStatus();
    _log.i('[$mac] removido (${_adapters.length}/$_maxDevices)');
  }

  void _cancelSubs(String mac) {
    for (final sub in _subs[mac] ?? []) {
      sub.cancel();
    }
    _subs.remove(mac);
  }

  void _emitStatus() {
    if (!_statusCtrl.isClosed) {
      _statusCtrl.add(Map.unmodifiable(_status));
    }
  }
}
