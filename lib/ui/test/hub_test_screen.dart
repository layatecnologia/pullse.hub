import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:unlimit_hub_flutter/ble/adapter/hub_manager.dart';
import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';

/// Devices para validação 4C — mistos (NUS + GATT)
const _devices = [
  _DeviceCfg('H59',       '30:38:44:36:BC:00', true),
  _DeviceCfg('CYCPLUS H1','FB:AC:E7:D9:5C:56', false),
  _DeviceCfg('COOSPO HW9','DB:AA:CD:3E:14:82', false),
];

class _DeviceCfg {
  final String name;
  final String mac;
  final bool isNus;
  const _DeviceCfg(this.name, this.mac, this.isNus);
}

/// Tela de validação Fase 4C — HubManager com 3 devices mistos.
///
/// Critério de aceite: H59 + H1 + HW9 estáveis por 10 min sem intervenção.
class HubTestScreen extends StatefulWidget {
  const HubTestScreen({super.key});

  @override
  State<HubTestScreen> createState() => _HubTestScreenState();
}

class _HubTestScreenState extends State<HubTestScreen> {
  final _log = Logger();
  late final HubManager _hub;

  // Métricas por MAC
  final _bpm      = <String, int>{};
  final _battery  = <String, int>{};
  final _spo2     = <String, int>{};
  final _steps    = <String, int>{};
  final _calories = <String, double>{};
  final _errors   = <String, String>{};

  // Status corrente do hub
  Map<String, DeviceStatus> _status = {};

  final _subs = <StreamSubscription>[];
  bool _permissionsGranted = false;
  bool _running = false;

  // Cronômetro de sessão
  Duration _elapsed = Duration.zero;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _hub = HubManager(hubId: 'hub-test-4c', logger: _log);
    _requestPermissions();
  }

  @override
  void dispose() {
    _clock?.cancel();
    for (final s in _subs) s.cancel();
    _hub.releaseAll();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final granted = statuses.values.every((s) => s == PermissionStatus.granted);
    setState(() => _permissionsGranted = granted);
  }

  Future<void> _startAll() async {
    if (_running) return;
    setState(() => _running = true);

    // Subscribe streams do hub
    _subs.add(_hub.statusStream.listen((s) {
      if (mounted) setState(() => _status = s);
    }));

    _subs.add(_hub.events.listen(_onEvent));

    // Conectar todos os devices por MAC (sem ScanResult — forçar tipo)
    for (final d in _devices) {
      try {
        await _hub.connectByMac(d.mac, name: d.name, isNus: d.isNus);
        _log.i('${d.name} conectando via HubManager');
      } catch (e) {
        _log.e('${d.name} erro: $e');
      }
    }

    // Cronômetro
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed += const Duration(seconds: 1));
    });
  }

  void _stopAll() {
    _clock?.cancel();
    _hub.releaseAll();
    for (final s in _subs) s.cancel();
    _subs.clear();
    setState(() {
      _running  = false;
      _status   = {};
      _elapsed  = Duration.zero;
      _bpm.clear();
      _battery.clear();
      _spo2.clear();
      _steps.clear();
      _calories.clear();
      _errors.clear();
    });
  }

  void _onEvent(DeviceEvent event) {
    if (!mounted) return;
    setState(() {
      switch (event) {
        case BpmEvent(:final mac, :final bpm):
          _bpm[mac.toUpperCase()] = bpm;
        case BatteryEvent(:final mac, :final percent):
          _battery[mac.toUpperCase()] = percent;
        case SpO2Event(:final mac, :final spo2Percent):
          _spo2[mac.toUpperCase()] = spo2Percent;
        case StepsEvent(:final mac, :final steps, :final calories):
          _steps[mac.toUpperCase()]    = steps;
          _calories[mac.toUpperCase()] = calories;
        case ErrorEvent(:final mac, :final errorCode):
          _errors[mac.toUpperCase()] = errorCode;
        default:
          break;
      }
    });
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1565C0),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Unlimit Hub — Validação 4C',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
            ),
            Text(
              '3 devices mistos × 10 min',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
        actions: [
          if (_running)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: _ElapsedChip(elapsed: _elapsed),
            ),
        ],
      ),
      body: !_permissionsGranted
          ? _buildPermissionWarning()
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: _devices
                        .map((d) => _DeviceRow(
                              cfg: d,
                              status: _status[d.mac.toUpperCase()],
                              bpm: _bpm[d.mac.toUpperCase()],
                              battery: _battery[d.mac.toUpperCase()],
                              spo2: _spo2[d.mac.toUpperCase()],
                              steps: _steps[d.mac.toUpperCase()],
                              calories: _calories[d.mac.toUpperCase()],
                              errorCode: _errors[d.mac.toUpperCase()],
                            ))
                        .toList(),
                  ),
                ),
                _buildBottomBar(),
              ],
            ),
    );
  }

  Widget _buildBottomBar() {
    final allStreaming = _devices.every((d) {
      final s = _status[d.mac.toUpperCase()];
      return s?.state == DeviceState.streaming;
    });

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111111),
        border: Border(top: BorderSide(color: Colors.white12)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_hub.deviceCount}/${_devices.length} devices',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (allStreaming && _running)
                  const Text(
                    '✅ Todos STREAMING',
                    style: TextStyle(color: Colors.green, fontSize: 12),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 160,
            child: ElevatedButton(
              onPressed: _running ? _stopAll : _startAll,
              style: ElevatedButton.styleFrom(
                backgroundColor: _running
                    ? Colors.red.withOpacity(0.2)
                    : const Color(0xFF1565C0),
                foregroundColor: Colors.white,
                side: BorderSide(color: _running ? Colors.red : const Color(0xFF1565C0)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(_running ? 'Parar' : 'Iniciar Teste'),
            ),
          ),
        ],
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
          const Text('Permissões BLE necessárias',
              style: TextStyle(color: Colors.white, fontSize: 18)),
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

// ── Widgets ───────────────────────────────────────────────────────────────────

class _ElapsedChip extends StatelessWidget {
  final Duration elapsed;
  const _ElapsedChip({required this.elapsed});

  String get _label {
    final m = elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final pct = (elapsed.inSeconds / 600).clamp(0.0, 1.0);
    final done = elapsed.inMinutes >= 10;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (done)
          const Icon(Icons.check_circle, color: Colors.green, size: 18),
        const SizedBox(width: 4),
        Text(
          _label,
          style: TextStyle(
            color: done ? Colors.green : Colors.white,
            fontWeight: FontWeight.bold,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 60,
          child: LinearProgressIndicator(
            value: pct,
            backgroundColor: Colors.white24,
            color: done ? Colors.green : Colors.orange,
          ),
        ),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  final _DeviceCfg cfg;
  final DeviceStatus? status;
  final int? bpm;
  final int? battery;
  final int? spo2;
  final int? steps;
  final double? calories;
  final String? errorCode;

  const _DeviceRow({
    required this.cfg,
    required this.status,
    required this.bpm,
    required this.battery,
    required this.spo2,
    required this.steps,
    required this.calories,
    required this.errorCode,
  });

  Color get _stateColor => switch (status?.state) {
        DeviceState.streaming  => Colors.green,
        DeviceState.connecting => Colors.orange,
        DeviceState.degraded   => Colors.red,
        _                      => Colors.grey,
      };

  String get _stateLabel => switch (status?.state) {
        DeviceState.streaming  => 'STREAMING',
        DeviceState.connecting => 'CONECTANDO',
        DeviceState.degraded   => 'DEGRADED',
        _                      => 'OFFLINE',
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A2E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _stateColor.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Icon(Icons.bluetooth, color: _stateColor, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cfg.name,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                    Text(cfg.mac,
                        style: TextStyle(color: Colors.grey[600], fontSize: 11)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _Chip(label: _stateLabel, color: _stateColor),
                  const SizedBox(height: 4),
                  _Chip(
                    label: cfg.isNus ? 'NUS' : 'GATT',
                    color: cfg.isNus ? Colors.cyan : Colors.purple,
                    small: true,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Métricas
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Metric(icon: Icons.favorite,        color: Colors.red,      label: 'BPM',      value: bpm != null      ? '$bpm'                    : '--'),
              _Metric(icon: Icons.battery_full,    color: Colors.green,    label: 'Bat',      value: battery != null  ? '$battery%'               : '--'),
              if (cfg.isNus) ...[
                _Metric(icon: Icons.air,           color: Colors.cyan,     label: 'SpO2',     value: spo2 != null     ? '$spo2%'                  : '--'),
                _Metric(icon: Icons.directions_walk,color: Colors.orange,  label: 'Passos',   value: steps != null    ? _fmt(steps!)              : '--'),
                _Metric(icon: Icons.local_fire_department, color: Colors.deepOrange, label: 'kcal', value: calories != null ? calories!.toStringAsFixed(0) : '--'),
              ],
            ],
          ),

          if (errorCode != null) ...[
            const SizedBox(height: 8),
            Text(
              '⚠ $errorCode',
              style: const TextStyle(color: Colors.red, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  static String _fmt(int n) {
    final s = n.toString();
    if (s.length <= 3) return s;
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return b.toString();
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final Color color;
  final bool small;
  const _Chip({required this.label, required this.color, this.small = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 6 : 8, vertical: small ? 2 : 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color, width: 1),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: small ? 9 : 10, fontWeight: FontWeight.bold)),
    );
  }
}

class _Metric extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  const _Metric({required this.icon, required this.color, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 14),
          const SizedBox(width: 4),
          Text(
            '$label: ',
            style: TextStyle(color: Colors.grey[500], fontSize: 12),
          ),
          Text(
            value,
            style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
