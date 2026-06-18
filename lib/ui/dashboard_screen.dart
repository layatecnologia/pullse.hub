import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ble/device_event.dart' as ble;
import 'hub_view_model.dart';
import 'detail_screen.dart';
import 'settings_screen.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(hubViewModelProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pullse Hub'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: devices.isEmpty
          ? const Center(child: Text('Nenhum device conectado.\nUse as configurações para adicionar devices.'))
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.85,
              ),
              itemCount: devices.length,
              itemBuilder: (ctx, i) {
                final d = devices.values.elementAt(i);
                return _DeviceCard(device: d);
              },
            ),
    );
  }
}

class _DeviceCard extends ConsumerWidget {
  final DeviceState2 device;
  const _DeviceCard({required this.device});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConnected = device.connState == ble.DeviceState.streaming;
    final color = isConnected ? Colors.green : Colors.orange;

    return GestureDetector(
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => DetailScreen(mac: device.mac))),
      child: Card(
        elevation: 4,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.circle, size: 10, color: color),
                const SizedBox(width: 4),
                Expanded(child: Text(device.mac.substring(device.mac.length - 8),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 8),
              _Metric(label: 'BPM', value: device.bpm?.toString() ?? '--', icon: Icons.favorite),
              _Metric(label: 'SpO2', value: device.spo2 != null ? '\${device.spo2}%' : '--', icon: Icons.water_drop),
              _Metric(label: 'Bat', value: device.battery != null ? '\${device.battery}%' : '--', icon: Icons.battery_std),
              if (device.rmssdMs != null)
                _Metric(label: 'HRV', value: '\${device.rmssdMs}ms', icon: Icons.show_chart),
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _Metric({required this.label, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 14, color: Colors.grey),
      const SizedBox(width: 4),
      Text('\$label ', style: const TextStyle(fontSize: 11, color: Colors.grey)),
      Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
    ],
  );
}
