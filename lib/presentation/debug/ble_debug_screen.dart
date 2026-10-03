import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:unlimit_hub_flutter/presentation/theme/app_theme.dart';

/// Tela de debug — mostra em tempo real tudo que o scan BLE encontra
/// (remoteId, nome anunciado, UUIDs de serviço, dados do fabricante).
///
/// Criada para investigar por que o iOS não conecta nas pulseiras já
/// cadastradas: no iOS, `BluetoothDevice.fromId(mac)` nunca funciona,
/// porque o remoteId exposto pelo CoreBluetooth é um UUID gerado pelo
/// sistema, não o MAC real — diferente do Android.
class BleDebugScreen extends StatefulWidget {
  const BleDebugScreen({super.key});

  @override
  State<BleDebugScreen> createState() => _BleDebugScreenState();
}

class _BleDebugScreenState extends State<BleDebugScreen> {
  final _results = <String, ScanResult>{};
  StreamSubscription? _scanSub;
  StreamSubscription? _scanningSub;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _startScan();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanningSub?.cancel();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  void _startScan() {
    setState(() { _scanning = true; _results.clear(); });
    FlutterBluePlus.startScan(timeout: const Duration(seconds: 30));
    _scanSub?.cancel();
    _scanSub = FlutterBluePlus.onScanResults.listen((results) {
      for (final r in results) {
        _results[r.device.remoteId.str] = r;
      }
      if (mounted) setState(() {});
    });
    _scanningSub?.cancel();
    _scanningSub = FlutterBluePlus.isScanning.listen((active) {
      if (!active && mounted) setState(() => _scanning = false);
    });
  }

  String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');

  @override
  Widget build(BuildContext context) {
    final sorted = _results.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));

    return Scaffold(
      backgroundColor: UTheme.bg,
      appBar: AppBar(
        backgroundColor: UTheme.surface,
        title: Text(_scanning ? 'Escaneando...' : '${sorted.length} dispositivos'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _scanning ? null : _startScan,
          ),
        ],
      ),
      body: sorted.isEmpty
          ? const Center(
              child: Text('Nenhum dispositivo BLE encontrado ainda...',
                  style: TextStyle(color: UTheme.textMuted)))
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: sorted.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = sorted[i];
                final adv = r.advertisementData;
                final manufacturerHex = adv.manufacturerData.entries
                    .map((e) => 'ID 0x${e.key.toRadixString(16)}: ${_hex(e.value)}')
                    .join('\n');
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: UTheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: UTheme.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.device.platformName.isNotEmpty
                            ? r.device.platformName
                            : (adv.advName.isNotEmpty ? adv.advName : '(sem nome)'),
                        style: const TextStyle(
                            color: UTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      SelectableText('remoteId: ${r.device.remoteId.str}',
                          style: const TextStyle(color: UTheme.textSecondary, fontSize: 11, fontFamily: 'monospace')),
                      Text('RSSI: ${r.rssi} dBm',
                          style: const TextStyle(color: UTheme.textMuted, fontSize: 11)),
                      if (adv.serviceUuids.isNotEmpty)
                        SelectableText(
                          'services: ${adv.serviceUuids.map((u) => u.toString()).join(', ')}',
                          style: const TextStyle(color: UTheme.textMuted, fontSize: 11, fontFamily: 'monospace'),
                        ),
                      if (manufacturerHex.isNotEmpty)
                        SelectableText('manufacturerData:\n$manufacturerHex',
                            style: const TextStyle(color: UTheme.textMuted, fontSize: 11, fontFamily: 'monospace')),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
