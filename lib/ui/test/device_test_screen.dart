import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:unlimit_hub_flutter/ble/adapter/standard_hrm_adapter.dart';
import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';

/// Devices conhecidos para teste 4A
const _testDevices = [
  _DeviceInfo('CYCPLUS H1',  'FB:AC:E7:D9:5C:56'),
  _DeviceInfo('COOSPO HW9',  'DB:AA:CD:3E:14:82'),
];

class _DeviceInfo {
  final String name;
  final String mac;
  const _DeviceInfo(this.name, this.mac);
}

/// Tela de validação hardware — Fase 4A.
///
/// Exibe estado, BPM e bateria de H1 e HW9 em tempo real.
/// Não usa Riverpod — StatefulWidget puro para manter simples.
class DeviceTestScreen extends StatefulWidget {
  const DeviceTestScreen({super.key});

  @override
  State<DeviceTestScreen> createState() => _DeviceTestScreenState();
}

class _DeviceTestScreenState extends State<DeviceTestScreen> {
  final _log = Logger();
  final _adapters = <String, StandardHrmAdapter>{};
  final _states = <String, DeviceState>{};
  final _bpm = <String, int>{};
  final _battery = <String, int>{};
  final _subs = <StreamSubscription>[];
  bool _permissionsGranted = false;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
  }

  @override
  void dispose() {
    for (final sub in _subs) sub.cancel();
    for (final adapter in _adapters.values) adapter.release();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final granted = statuses.values.every(
      (s) => s == PermissionStatus.granted,
    );

    setState(() => _permissionsGranted = granted);

    if (!granted) {
      _log.w('Permissões BLE negadas');
    }
  }

  void _connectDevice(_DeviceInfo info) {
    if (_adapters.containsKey(info.mac)) {
      _log.w('${info.mac} já tem adapter — ignorando');
      return;
    }

    final adapter = StandardHrmAdapter(mac: info.mac, hubId: 'test-hub');
    _adapters[info.mac] = adapter;

    setState(() => _states[info.mac] = DeviceState.connecting);

    // Subscribe state
    _subs.add(adapter.stateStream.listen((state) {
      if (mounted) setState(() => _states[info.mac] = state);
    }));

    // Subscribe events
    _subs.add(adapter.events.listen((event) {
      if (!mounted) return;
      switch (event) {
        case BpmEvent(:final bpm):
          setState(() => _bpm[info.mac] = bpm);
          _log.d('[${info.name}] BPM=$bpm');
        case BatteryEvent(:final percent):
          setState(() => _battery[info.mac] = percent);
          _log.d('[${info.name}] Bateria=$percent%');
        case ErrorEvent(:final errorCode, :final message):
          _log.e('[${info.name}] $errorCode: $message');
        default:
          break;
      }
    }));

    // Iniciar scan + connect
    FlutterBluePlus.startScan(
      withRemoteIds: [info.mac],
      timeout: const Duration(seconds: 15),
    );

    adapter.connect();
  }

  void _disconnectDevice(String mac) {
    _adapters[mac]?.disconnect();
    _adapters[mac]?.release();
    _adapters.remove(mac);
    setState(() {
      _states.remove(mac);
      _bpm.remove(mac);
      _battery.remove(mac);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1565C0),
        title: const Text(
          'Unlimit Hub — Teste 4A',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: !_permissionsGranted
          ? _buildPermissionWarning()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: _testDevices
                  .map((d) => _DeviceCard(
                        info: d,
                        state: _states[d.mac],
                        bpm: _bpm[d.mac],
                        battery: _battery[d.mac],
                        onConnect: () => _connectDevice(d),
                        onDisconnect: () => _disconnectDevice(d.mac),
                      ))
                  .toList(),
            ),
    );
  }

  Widget _buildPermissionWarning() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.bluetooth_disabled, color: Colors.red, size: 64),
          const SizedBox(height: 16),
          const Text(
            'Permissões BLE necessárias',
            style: TextStyle(color: Colors.white, fontSize: 18),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _requestPermissions,
            child: const Text('Conceder Permissões'),
          ),
        ],
      ),
    );
  }
}

// ── DeviceCard ───────────────────────────────────────────────────────────────

class _DeviceCard extends StatelessWidget {
  final _DeviceInfo info;
  final DeviceState? state;
  final int? bpm;
  final int? battery;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  const _DeviceCard({
    required this.info,
    required this.state,
    required this.bpm,
    required this.battery,
    required this.onConnect,
    required this.onDisconnect,
  });

  Color get _stateColor => switch (state) {
        DeviceState.streaming  => Colors.green,
        DeviceState.connecting => Colors.orange,
        DeviceState.degraded   => Colors.red,
        _                      => Colors.grey,
      };

  String get _stateLabel => switch (state) {
        DeviceState.streaming  => 'STREAMING',
        DeviceState.connecting => 'CONECTANDO...',
        DeviceState.degraded   => 'DEGRADED',
        _                      => 'DESCONECTADO',
      };

  bool get _isConnected =>
      state == DeviceState.streaming || state == DeviceState.connecting;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF1A1A2E),
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: _stateColor.withOpacity(0.5), width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Icon(Icons.bluetooth, color: _stateColor, size: 20),
                const SizedBox(width: 8),
                Text(
                  info.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _stateColor.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _stateColor, width: 1),
                  ),
                  child: Text(
                    _stateLabel,
                    style: TextStyle(
                      color: _stateColor,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              info.mac,
              style: TextStyle(color: Colors.grey[600], fontSize: 12),
            ),
            const SizedBox(height: 20),

            // Métricas
            Row(
              children: [
                _MetricTile(
                  icon: Icons.favorite,
                  color: Colors.red,
                  label: 'BPM',
                  value: bpm != null ? '$bpm' : '--',
                ),
                const SizedBox(width: 16),
                _MetricTile(
                  icon: Icons.battery_full,
                  color: Colors.green,
                  label: 'Bateria',
                  value: battery != null ? '$battery%' : '--',
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Botão
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isConnected ? onDisconnect : onConnect,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isConnected
                      ? Colors.red.withOpacity(0.2)
                      : const Color(0xFF1565C0),
                  foregroundColor: Colors.white,
                  side: BorderSide(
                    color: _isConnected ? Colors.red : const Color(0xFF1565C0),
                  ),
                ),
                child: Text(_isConnected ? 'Desconectar' : 'Conectar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _MetricTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.05),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              style: TextStyle(color: Colors.grey[500], fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
