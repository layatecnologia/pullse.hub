import 'dart:async';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import '../main.dart';
import 'device_event.dart';
import 'hrv_calculator.dart';

const _svcHrm    = '0000180d-0000-1000-8000-00805f9b34fb';
const _charHr    = '00002a37-0000-1000-8000-00805f9b34fb';
const _charBatt  = '00002a19-0000-1000-8000-00805f9b34fb';

/// Adaptador GATT padrão para sensores H1 e HW9.
/// BPM + RRI via 0x2A37 NOTIFY, Bateria via 0x2A19 READ+NOTIFY.
class StandardHrmAdapter {
  final String mac;
  final _eventCtrl = StreamController<DeviceEvent>.broadcast();
  Stream<DeviceEvent> get events => _eventCtrl.stream;

  BluetoothDevice? _device;
  bool _running = false;
  int _failures = 0;
  static const _maxFailures = 5;
  final _hrv = HrvCalculator();

  StreamSubscription? _connSub;
  final _charSubs = <StreamSubscription>[];

  StandardHrmAdapter(this.mac);

  void start() {
    _running = true;
    _connect();
  }

  void stop() {
    _running = false;
    _disconnect();
    _eventCtrl.close();
  }

  void _emit(DeviceEvent e) {
    if (!_eventCtrl.isClosed) _eventCtrl.add(e);
  }

  Future<void> _connect() async {
    if (!_running) return;
    _emit(DeviceEvent(mac: mac, state: DeviceState.connecting, timestamp: DateTime.now()));

    try {
      _device = BluetoothDevice.fromId(mac);
      await _device!.connect(autoConnect: false, timeout: const Duration(seconds: 15));
      _failures = 0;
      _emit(DeviceEvent(mac: mac, state: DeviceState.connected, timestamp: DateTime.now()));
      _connSub = _device!.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected && _running) {
          _scheduleReconnect();
        }
      });
      await _discoverAndSubscribe();
    } catch (e) {
      log.w('[$mac] GATT connect error: \$e');
      _failures++;
      _scheduleReconnect();
    }
  }

  Future<void> _discoverAndSubscribe() async {
    if (_device == null) return;
    final services = await _device!.discoverServices();
    _emit(DeviceEvent(mac: mac, state: DeviceState.streaming, timestamp: DateTime.now()));

    for (final svc in services) {
      if (svc.uuid.toString().toLowerCase().startsWith('0000180d')) {
        for (final c in svc.characteristics) {
          final uuid = c.uuid.toString().toLowerCase();
          if (uuid.startsWith('00002a37')) {
            await c.setNotifyValue(true);
            final sub = c.onValueReceived.listen(_onHrData);
            _charSubs.add(sub);
          } else if (uuid.startsWith('00002a19')) {
            final val = await c.read();
            if (val.isNotEmpty) {
              _emit(DeviceEvent(mac: mac, state: DeviceState.streaming,
                  battery: val[0], timestamp: DateTime.now()));
            }
            if (c.properties.notify) {
              await c.setNotifyValue(true);
              final sub = c.onValueReceived.listen((v) {
                if (v.isNotEmpty) {
                  _emit(DeviceEvent(mac: mac, state: DeviceState.streaming,
                      battery: v[0], timestamp: DateTime.now()));
                }
              });
              _charSubs.add(sub);
            }
          }
        }
      }
    }
  }

  void _onHrData(List<int> data) {
    if (data.isEmpty) return;
    final flags = data[0];
    final hr16bit = (flags & 0x01) != 0;
    int offset = 1;
    final bpm = hr16bit
        ? (data[offset] | (data[offset + 1] << 8))
        : data[offset];
    offset += hr16bit ? 2 : 1;
    // RRI está nos bytes restantes (pares de uint16, unidade 1/1024 s)
    int? rriMs;
    if ((flags & 0x10) != 0 && data.length > offset + 1) {
      final raw = data[offset] | (data[offset + 1] << 8);
      rriMs = (raw * 1000 ~/ 1024);
    }
    final rmssd = rriMs != null ? _hrv.addRri(rriMs) : null;
    _emit(DeviceEvent(
      mac: mac,
      state: DeviceState.streaming,
      bpm: bpm,
      rriMs: rriMs,
      rmssdMs: rmssd,
      timestamp: DateTime.now(),
    ));
  }

  void _scheduleReconnect() {
    if (!_running) return;
    _disconnect(noEmit: true);
    final delays = [1, 2, 5, 10, 30];
    final delay = delays[(_failures - 1).clamp(0, delays.length - 1)];
    if (_failures >= _maxFailures) {
      log.e('[$mac] Circuit breaker aberto após \$_failures falhas');
      _emit(DeviceEvent(mac: mac, state: DeviceState.disconnected, timestamp: DateTime.now()));
      return;
    }
    log.d('[$mac] Reconectando em ${delay}s (tentativa \$_failures)');
    Future.delayed(Duration(seconds: delay), _connect);
  }

  void _disconnect({bool noEmit = false}) {
    for (final s in _charSubs) { s.cancel(); }
    _charSubs.clear();
    _connSub?.cancel();
    _connSub = null;
    _device?.disconnect();
    _device = null;
    if (!noEmit) {
      _emit(DeviceEvent(mac: mac, state: DeviceState.disconnected, timestamp: DateTime.now()));
    }
  }
}
