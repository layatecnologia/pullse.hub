import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';
import '../ble/device_event.dart';
import '../ble/hub_manager.dart';
import '../data/reading_buffer.dart';
import '../data/providers.dart';
import '../main.dart';

/// Estado de um device no dashboard
class DeviceState2 {
  final String mac;
  final DeviceState connState;
  final int? bpm;
  final int? spo2;
  final int? battery;
  final int? steps;
  final int? rmssdMs;
  final bool isNus;

  const DeviceState2({
    required this.mac,
    required this.connState,
    this.bpm,
    this.spo2,
    this.battery,
    this.steps,
    this.rmssdMs,
    required this.isNus,
  });

  DeviceState2 copyWith({
    DeviceState? connState,
    int? bpm,
    int? spo2,
    int? battery,
    int? steps,
    int? rmssdMs,
  }) => DeviceState2(
    mac:       mac,
    connState: connState ?? this.connState,
    bpm:       bpm       ?? this.bpm,
    spo2:      spo2      ?? this.spo2,
    battery:   battery   ?? this.battery,
    steps:     steps     ?? this.steps,
    rmssdMs:   rmssdMs   ?? this.rmssdMs,
    isNus:     isNus,
  );
}

class HubViewModel extends StateNotifier<Map<String, DeviceState2>> {
  final Ref _ref;
  final _hub = HubManager();
  final _buffers = <String, ReadingBuffer>{};
  StreamSubscription? _sub;

  HubViewModel(this._ref) : super({}) {
    _sub = _hub.events.listen(_onEvent);
  }

  void addDevice(String mac, {required bool isNus}) {
    if (state.containsKey(mac)) return;
    state = {
      ...state,
      mac: DeviceState2(mac: mac, connState: DeviceState.connecting, isNus: isNus),
    };
    _hub.addDevice(mac, isNus: isNus);
  }

  void removeDevice(String mac) {
    _hub.removeDevice(mac);
    _buffers[mac]?.stop();
    _buffers.remove(mac);
    final next = Map<String, DeviceState2>.from(state);
    next.remove(mac);
    state = next;
  }

  void _onEvent(DeviceEvent e) {
    final prev = state[e.mac];
    if (prev == null) return;

    // Atualiza buffer
    if (!_buffers.containsKey(e.mac)) {
      final sessaoId = _ref.read(currentSessionIdProvider);
      final repo     = _ref.read(readingRepositoryProvider);
      final buf = ReadingBuffer(e.mac, sessaoId, repo);
      buf.start();
      _buffers[e.mac] = buf;
    }
    final buf = _buffers[e.mac]!;
    if (e.bpm     != null) buf.updateBpm(e.bpm!);
    if (e.spo2    != null) buf.updateSpo2(e.spo2!);
    if (e.battery != null) buf.updateBattery(e.battery!);
    if (e.steps   != null) buf.updateSteps(e.steps!, e.calories);
    if (e.rmssdMs != null) buf.updateHrv(e.rmssdMs!);

    // Sync após cada flush (chamado indiretamente pelo buffer via timer)
    // Aqui fazemos sync direto quando há dado novo
    _syncIfNeeded();

    state = {
      ...state,
      e.mac: prev.copyWith(
        connState: e.state,
        bpm:       e.bpm     ?? prev.bpm,
        spo2:      e.spo2    ?? prev.spo2,
        battery:   e.battery ?? prev.battery,
        steps:     e.steps   ?? prev.steps,
        rmssdMs:   e.rmssdMs ?? prev.rmssdMs,
      ),
    };
  }

  DateTime _lastSync = DateTime(2000);

  void _syncIfNeeded() {
    final now = DateTime.now();
    if (now.difference(_lastSync).inSeconds >= 15) {
      _lastSync = now;
      _ref.read(readingSyncServiceProvider).syncPending();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final b in _buffers.values) b.stop();
    _hub.stopAll();
    super.dispose();
  }
}

final hubViewModelProvider =
    StateNotifierProvider<HubViewModel, Map<String, DeviceState2>>(
  (ref) => HubViewModel(ref),
);
