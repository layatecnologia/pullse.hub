import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:logger/logger.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:unlimit_hub_flutter/ble/adapter/nus_device_adapter.dart';
import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';

/// H59 confirmado Fase 2 — MAC fixo
const _h59Mac  = '30:38:44:36:BC:00';
const _h59Name = 'H59';
const _hubId   = 'test-hub';

/// Tela de validação hardware Fase 4B — H59 via NUS.
///
/// Exibe: BPM realtime, SpO2, passos, calorias e bateria.
/// Usa [NusDeviceAdapter] em Dart puro (sem SDK nativa).
class NusTestScreen extends StatefulWidget {
  const NusTestScreen({super.key});

  @override
  State<NusTestScreen> createState() => _NusTestScreenState();
}

class _NusTestScreenState extends State<NusTestScreen> {
  final _log = Logger();

  NusDeviceAdapter? _adapter;
  DeviceState _state = DeviceState.disconnected;

  int?    _bpm;
  int?    _spo2;
  int?    _steps;
  double? _calories;
  int?    _battery;
  DateTime? _lastBpm;
  DateTime? _lastSpo2;

  final _subs = <StreamSubscription>[];
  bool _permissionsGranted = false;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
  }

  @override
  void dispose() {
    for (final s in _subs) s.cancel();
    _adapter?.release();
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
    if (!granted) _log.w('Permissões BLE negadas');
  }

  void _connect() {
    if (_adapter != null) return;

    final adapter = NusDeviceAdapter(mac: _h59Mac, hubId: _hubId);
    _adapter = adapter;
    setState(() => _state = DeviceState.connecting);

    _subs.add(adapter.stateStream.listen((s) {
      if (mounted) setState(() => _state = s);
    }));

    _subs.add(adapter.events.listen((event) {
      if (!mounted) return;
      switch (event) {
        case BpmEvent(:final bpm, :final timestamp):
          setState(() {
            _bpm     = bpm;
            _lastBpm = timestamp;
          });

        case SpO2Event(:final spo2Percent, :final timestamp):
          setState(() {
            _spo2     = spo2Percent;
            _lastSpo2 = timestamp;
          });
          if (spo2Percent < 94) {
            _log.w('[$_h59Mac] ⚠️ SpO2 baixo: $spo2Percent%');
          }

        case StepsEvent(:final steps, :final calories):
          setState(() {
            _steps    = steps;
            _calories = calories;
          });

        case BatteryEvent(:final percent):
          setState(() => _battery = percent);

        case ErrorEvent(:final errorCode, :final message):
          _log.e('[$_h59Mac] $errorCode: $message');

        default:
          break;
      }
    }));

    FlutterBluePlus.startScan(
      withRemoteIds: [_h59Mac],
      timeout: const Duration(seconds: 15),
    );
    adapter.connect();
  }

  void _disconnect() {
    _adapter?.disconnect();
    _adapter?.release();
    _adapter = null;
    for (final s in _subs) s.cancel();
    _subs.clear();
    setState(() {
      _state    = DeviceState.disconnected;
      _bpm      = null;
      _spo2     = null;
      _steps    = null;
      _calories = null;
      _battery  = null;
      _lastBpm  = null;
      _lastSpo2 = null;
    });
  }

  void _resetCircuit() {
    _adapter?.resetCircuit();
    _connect();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1565C0),
        title: const Text(
          'Unlimit Hub — Teste H59 (4B)',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: !_permissionsGranted
          ? _buildPermissionWarning()
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildStatusCard(),
                  const SizedBox(height: 16),
                  _buildMetricsGrid(),
                  const SizedBox(height: 16),
                  _buildActions(),
                  if (_state == DeviceState.degraded) ...[
                    const SizedBox(height: 12),
                    _buildDegradedBanner(),
                  ],
                ],
              ),
            ),
    );
  }

  // ── Cards ─────────────────────────────────────────────────────────────────

  Widget _buildStatusCard() {
    final color = _stateColor(_state);
    return _Card(
      child: Row(
        children: [
          Icon(Icons.bluetooth, color: color, size: 28),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _h59Name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                _h59Mac,
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
            ],
          ),
          const Spacer(),
          _StatusChip(state: _state),
        ],
      ),
    );
  }

  Widget _buildMetricsGrid() {
    final bpmAge = _lastBpm == null
        ? null
        : DateTime.now().toUtc().difference(_lastBpm!).inSeconds;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.favorite,
                color: Colors.red,
                label: 'BPM',
                value: _bpm != null ? '$_bpm' : '--',
                sub: bpmAge != null ? '${bpmAge}s atrás' : null,
                alert: false,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                icon: Icons.air,
                color: Colors.cyan,
                label: 'SpO2',
                value: _spo2 != null ? '$_spo2%' : '--',
                sub: _lastSpo2 != null ? _timeAgo(_lastSpo2!) : 'polling 2 min',
                alert: _spo2 != null && _spo2! < 94,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.directions_walk,
                color: Colors.orange,
                label: 'Passos',
                value: _steps != null ? _fmt(_steps!) : '--',
                sub: null,
                alert: false,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                icon: Icons.local_fire_department,
                color: Colors.deepOrange,
                label: 'Calorias',
                value: _calories != null ? '${_calories!.toStringAsFixed(0)} kcal' : '--',
                sub: null,
                alert: false,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _MetricCard(
          icon: Icons.battery_full,
          color: Colors.green,
          label: 'Bateria',
          value: _battery != null ? '$_battery%' : '--',
          sub: null,
          alert: _battery != null && _battery! < 20,
          wide: true,
        ),
      ],
    );
  }

  Widget _buildActions() {
    final connected = _state == DeviceState.streaming ||
        _state == DeviceState.connecting;
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: connected ? _disconnect : _connect,
        style: ElevatedButton.styleFrom(
          backgroundColor: connected
              ? Colors.red.withOpacity(0.2)
              : const Color(0xFF1565C0),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          side: BorderSide(
            color: connected ? Colors.red : const Color(0xFF1565C0),
          ),
        ),
        child: Text(
          connected ? 'Desconectar H59' : 'Conectar H59',
          style: const TextStyle(fontSize: 16),
        ),
      ),
    );
  }

  Widget _buildDegradedBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.red),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber, color: Colors.red),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Circuit breaker aberto — 5 falhas consecutivas',
              style: TextStyle(color: Colors.red),
            ),
          ),
          TextButton(
            onPressed: _resetCircuit,
            child: const Text('Resetar', style: TextStyle(color: Colors.orange)),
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

  // ── Helpers ───────────────────────────────────────────────────────────────

  static Color _stateColor(DeviceState s) => switch (s) {
        DeviceState.streaming  => Colors.green,
        DeviceState.connecting => Colors.orange,
        DeviceState.degraded   => Colors.red,
        _                      => Colors.grey,
      };

  static String _fmt(int n) {
    // Formata número com separador de milhar simples
    final s = n.toString();
    if (s.length <= 3) return s;
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  static String _timeAgo(DateTime ts) {
    final diff = DateTime.now().toUtc().difference(ts);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s atrás';
    return '${diff.inMinutes}m atrás';
  }
}

// ── Widgets ───────────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A2E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: child,
      );
}

class _StatusChip extends StatelessWidget {
  final DeviceState state;
  const _StatusChip({required this.state});

  static Color _color(DeviceState s) => switch (s) {
        DeviceState.streaming  => Colors.green,
        DeviceState.connecting => Colors.orange,
        DeviceState.degraded   => Colors.red,
        _                      => Colors.grey,
      };

  static String _label(DeviceState s) => switch (s) {
        DeviceState.streaming  => 'STREAMING',
        DeviceState.connecting => 'CONECTANDO',
        DeviceState.degraded   => 'DEGRADED',
        _                      => 'OFFLINE',
      };

  @override
  Widget build(BuildContext context) {
    final c = _color(state);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c),
      ),
      child: Text(
        _label(state),
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String? sub;
  final bool alert;
  final bool wide;

  const _MetricCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.sub,
    required this.alert,
    this.wide = false,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = alert ? Colors.red : color;
    return Container(
      width: wide ? double.infinity : null,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: effectiveColor.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: alert
              ? Colors.red.withOpacity(0.6)
              : effectiveColor.withOpacity(0.3),
          width: alert ? 2 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            alert ? Icons.warning_amber : icon,
            color: effectiveColor,
            size: 22,
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              color: effectiveColor,
              fontSize: wide ? 32 : 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            label,
            style: TextStyle(color: Colors.grey[500], fontSize: 12),
          ),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(
              sub!,
              style: TextStyle(color: Colors.grey[700], fontSize: 10),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}
