import 'dart:async';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'device_event.dart';
import 'nus_device_adapter.dart';
import 'standard_hrm_adapter.dart';
import '../main.dart';

const _nusSvcUuid = '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e';

/// Identifica se o device anuncia NUS (H59) ou GATT standard (H1/HW9).
bool _isNus(ScanResult r) =>
    r.advertisementData.serviceUuids
        .any((u) => u.toString().toLowerCase() == _nusSvcUuid);

/// Hub central — gerencia até 6 devices simultâneos.
/// Detecção automática de protocolo por UUID de advertising.
class HubManager {
  final _nusSubs    = <String, NusDeviceAdapter>{};
  final _gattSubs   = <String, StandardHrmAdapter>{};
  final _eventCtrl  = StreamController<DeviceEvent>.broadcast();
  final _subs       = <StreamSubscription>[];

  Stream<DeviceEvent> get events => _eventCtrl.stream;
  static const maxDevices = 6;

  bool get isFull => (_nusSubs.length + _gattSubs.length) >= maxDevices;
  Set<String> get connectedMacs => {..._nusSubs.keys, ..._gattSubs.keys};

  /// Adiciona um device pelo MAC.
  /// [isNus] = true para H59, false para H1/HW9.
  void addDevice(String mac, {required bool isNus}) {
    if (isFull || connectedMacs.contains(mac)) return;
    if (isNus) {
      final a = NusDeviceAdapter(mac);
      _nusSubs[mac] = a;
      _subs.add(a.events.listen(_eventCtrl.add));
      a.start();
    } else {
      final a = StandardHrmAdapter(mac);
      _gattSubs[mac] = a;
      _subs.add(a.events.listen(_eventCtrl.add));
      a.start();
    }
    log.d('[HubManager] Adicionado \$mac (nus=\$isNus). Total: \${connectedMacs.length}');
  }

  void removeDevice(String mac) {
    _nusSubs.remove(mac)?.stop();
    _gattSubs.remove(mac)?.stop();
  }

  void stopAll() {
    for (final a in _nusSubs.values)  a.stop();
    for (final a in _gattSubs.values) a.stop();
    _nusSubs.clear();
    _gattSubs.clear();
    for (final s in _subs) s.cancel();
    _subs.clear();
    _eventCtrl.close();
  }
}
