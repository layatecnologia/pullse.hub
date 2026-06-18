import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ble/device_event.dart' as ble;
import 'hub_view_model.dart';

class DetailScreen extends ConsumerWidget {
  final String mac;
  const DetailScreen({super.key, required this.mac});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(hubViewModelProvider);
    final d = devices[mac];

    return Scaffold(
      appBar: AppBar(title: Text(mac)),
      body: d == null
          ? const Center(child: Text('Device não encontrado'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _StatusCard(d),
                const SizedBox(height: 12),
                _MetricCard('Frequência Cardíaca', d.bpm?.toString() ?? '--', 'bpm', Icons.favorite, Colors.red),
                _MetricCard('SpO₂', d.spo2 != null ? '\${d.spo2}%' : '--', '', Icons.water_drop, Colors.blue),
                _MetricCard('Bateria', d.battery != null ? '\${d.battery}%' : '--', '', Icons.battery_std, Colors.green),
                if (d.steps != null)
                  _MetricCard('Passos', d.steps.toString(), 'passos', Icons.directions_walk, Colors.orange),
                if (d.rmssdMs != null) ...[
                  _MetricCard('HRV (RMSSD)', '\${d.rmssdMs} ms', '', Icons.show_chart, Colors.purple),
                  _HrvClassification(d.rmssdMs!),
                ],
              ],
            ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  final DeviceState2 d;
  const _StatusCard(this.d);

  @override
  Widget build(BuildContext context) {
    final isOk = d.connState == ble.DeviceState.streaming;
    return Card(
      child: ListTile(
        leading: Icon(Icons.circle, color: isOk ? Colors.green : Colors.orange),
        title: Text(d.isNus ? 'H59 (NUS)' : 'GATT Standard'),
        subtitle: Text(isOk ? 'Streaming' : d.connState.name),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String title, value, unit;
  final IconData icon;
  final Color color;
  const _MetricCard(this.title, this.value, this.unit, this.icon, this.color);

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(icon, color: color, size: 32),
      title: Text(title),
      trailing: Text('\$value \$unit',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
    ),
  );
}

class _HrvClassification extends StatelessWidget {
  final int rmssd;
  const _HrvClassification(this.rmssd);

  String get _label {
    if (rmssd < 20)  return 'Baixo — estresse elevado';
    if (rmssd < 40)  return 'Moderado';
    if (rmssd < 60)  return 'Bom';
    if (rmssd < 100) return 'Muito bom';
    return 'Excelente';
  }

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.purple.shade50,
    child: ListTile(
      title: const Text('Classificação HRV'),
      subtitle: Text(_label, style: const TextStyle(fontWeight: FontWeight.bold)),
    ),
  );
}
