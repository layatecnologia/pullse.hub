import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import '../main.dart';
import 'command_queue.dart';
import 'device_event.dart';

const _nusSvcUuid   = '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e';
const _nusWriteUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
const _nusNotifyUuid= '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

const _notifyKeyHr      = 105;
const _notifyKeyBattery =   3;
const _notifyKeySteps   =  72;
const _notifySpo2       = 105; // mesmo canal, type=14
const _typeHr           =   6;
const _typeSpo2         =  14;

/// Adaptador NUS para H59 (Oudmon/Realsil) — Dart puro, sem SDK nativa.
class NusDeviceAdapter {
  final String mac;
  final _eventCtrl = StreamController<DeviceEvent>.broadcast();
  Stream<DeviceEvent> get events => _eventCtrl.stream;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _writeChar;
  BluetoothCharacteristic? _notifyChar;
  late final CommandQueue _queue;

  bool _running = false;
  int _failures = 0;
  static const _maxFailures = 5;

  StreamSubscription? _connSub;
  StreamSubscription? _notifySub;
  Timer? _spo2Timer;
  bool _spo2Active = false;

  NusDeviceAdapter(this.mac) {
    _queue = CommandQueue(mac);
  }

  void start() {
    _running = true;
    _connect();
  }

  void stop() {
    _running = false;
    _spo2Timer?.cancel();
    _disconnectClean();
    if (!_eventCtrl.isClosed) _eventCtrl.close();
  }

  void _emit(DeviceEvent e) {
    if (!_eventCtrl.isClosed) _eventCtrl.add(e);
  }

  // ── Conexão ────────────────────────────────────────────────────────────────
  Future<void> _connect() async {
    if (!_running) return;
    _emit(DeviceEvent(mac: mac, state: DeviceState.connecting, timestamp: DateTime.now()));
    try {
      _device = BluetoothDevice.fromId(mac);
      await _device!.connect(autoConnect: false, timeout: const Duration(seconds: 20));
      _failures = 0;
      _connSub = _device!.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected && _running) {
          _scheduleReconnect();
        }
      });
      _emit(DeviceEvent(mac: mac, state: DeviceState.connected, timestamp: DateTime.now()));
      await _discover();
    } catch (e) {
      log.w('[$mac] NUS connect error: \$e');
      _failures++;
      _scheduleReconnect();
    }
  }

  Future<void> _discover() async {
    final services = await _device!.discoverServices();
    for (final svc in services) {
      if (svc.uuid.toString().toLowerCase() == _nusSvcUuid) {
        for (final c in svc.characteristics) {
          final u = c.uuid.toString().toLowerCase();
          if (u == _nusWriteUuid)  _writeChar  = c;
          if (u == _nusNotifyUuid) _notifyChar = c;
        }
      }
    }
    if (_writeChar == null || _notifyChar == null) {
      log.e('[$mac] NUS characteristics not found');
      _failures++;
      _scheduleReconnect();
      return;
    }
    await _notifyChar!.setNotifyValue(true);
    _notifySub = _notifyChar!.onValueReceived.listen(_onNotify);
    _emit(DeviceEvent(mac: mac, state: DeviceState.streaming, timestamp: DateTime.now()));
    await _startHr();
    await _requestBattery();
    await Future.delayed(const Duration(seconds: 2));
    await _requestSteps();
    _scheduleSpo2();
  }

  // ── Comandos ───────────────────────────────────────────────────────────────
  Future<void> _write(Uint8List bytes) async {
    await _writeChar!.write(bytes, withoutResponse: true);
  }

  Future<void> _startHr() => _queue.enqueue(
    () => _write(_buildSimpleKey(0x69, type: _typeHr)),
  );

  Future<void> _stopHr() => _queue.enqueue(
    () => _write(_buildSimpleKey(0x69, type: 0)),
    notifyKey: _notifyKeyHr,
  );

  Future<void> _requestBattery() => _queue.enqueue(
    () => _write(_buildSimpleKey(_notifyKeyBattery)),
    notifyKey: _notifyKeyBattery,
  );

  Future<void> _requestSteps() => _queue.enqueue(
    () => _write(_buildSimpleKey(_notifyKeySteps)),
    notifyKey: _notifyKeySteps,
  );

  Future<void> _startSpo2() => _queue.enqueue(
    () => _write(_buildSimpleKey(0x69, type: _typeSpo2)),
  );

  void _scheduleSpo2() {
    _spo2Timer?.cancel();
    _spo2Timer = Timer.periodic(const Duration(minutes: 2), (_) async {
      if (!_running || _spo2Active) return;
      _spo2Active = true;
      await _stopHr();
      await Future.delayed(const Duration(seconds: 1));
      await _startSpo2();
      await Future.delayed(const Duration(seconds: 10));
      await _startHr();
      _spo2Active = false;
    });
    // Primeira leitura SpO2 em 5s
    Future.delayed(const Duration(seconds: 5), () async {
      if (!_running || _spo2Active) return;
      _spo2Active = true;
      await _stopHr();
      await Future.delayed(const Duration(seconds: 1));
      await _startSpo2();
      await Future.delayed(const Duration(seconds: 10));
      await _startHr();
      _spo2Active = false;
    });
  }

  Uint8List _buildSimpleKey(int key, {int type = 0}) {
    // Protocolo NUS H59: [key, 0x00, type, 0x00...]
    final buf = Uint8List(16);
    buf[0] = key;
    buf[2] = type;
    return buf;
  }

  // ── Parser ─────────────────────────────────────────────────────────────────
  void _onNotify(List<int> data) {
    if (data.isEmpty) return;
    final key  = data[0] & 0xFF;
    _queue.ack(key);

    if (key == _notifyKeyHr) {
      final type = data.length > 2 ? data[2] & 0xFF : 0;
      if (type == _typeHr && data.length > 3) {
        final bpm = data[2] & 0xFF;
        if (bpm > 0 && bpm < 250) {
          _emit(DeviceEvent(mac: mac, state: DeviceState.streaming,
              bpm: bpm, timestamp: DateTime.now()));
        }
      } else if (type == _typeSpo2 && data.length > 4) {
        final spo2 = data[4] & 0xFF;
        if (spo2 > 0) {
          _emit(DeviceEvent(mac: mac, state: DeviceState.streaming,
              spo2: spo2, timestamp: DateTime.now()));
        }
      }
    } else if (key == _notifyKeyBattery && data.length > 1) {
      final batt = data[1] & 0xFF;
      _emit(DeviceEvent(mac: mac, state: DeviceState.streaming,
          battery: batt, timestamp: DateTime.now()));
    } else if (key == _notifyKeySteps && data.length > 4) {
      final steps = (data[1] & 0xFF) | ((data[2] & 0xFF) << 8);
      final cal   = data.length > 6
          ? (data[5] & 0xFF) | ((data[6] & 0xFF) << 8)
          : null;
      _emit(DeviceEvent(mac: mac, state: DeviceState.streaming,
          steps: steps, calories: cal, timestamp: DateTime.now()));
    }
  }

  // ── Reconexão ──────────────────────────────────────────────────────────────
  void _scheduleReconnect() {
    if (!_running) return;
    _disconnectClean(noEmit: true);
    final delays = [1, 2, 5, 10, 30];
    final delay  = delays[(_failures - 1).clamp(0, delays.length - 1)];
    if (_failures >= _maxFailures) {
      log.e('[$mac] Circuit breaker aberto');
      _emit(DeviceEvent(mac: mac, state: DeviceState.disconnected, timestamp: DateTime.now()));
      return;
    }
    log.d('[$mac] Reconectando em ${delay}s');
    Future.delayed(Duration(seconds: delay), _connect);
  }

  void _disconnectClean({bool noEmit = false}) {
    _notifySub?.cancel(); _notifySub = null;
    _connSub?.cancel();   _connSub   = null;
    _writeChar  = null;
    _notifyChar = null;
    _device?.disconnect();
    _device = null;
    if (!noEmit) {
      _emit(DeviceEvent(mac: mac, state: DeviceState.disconnected, timestamp: DateTime.now()));
    }
  }
}
