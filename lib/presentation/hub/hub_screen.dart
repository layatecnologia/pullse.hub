import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/presentation/devices/conectar_screen.dart';
import 'package:unlimit_hub_flutter/presentation/hub/detail_screen.dart';
import 'package:unlimit_hub_flutter/presentation/hub/device_card.dart';
import 'package:unlimit_hub_flutter/presentation/hub/hub_viewmodel.dart';
import 'package:unlimit_hub_flutter/presentation/settings/settings_screen.dart';

class HubScreen extends ConsumerStatefulWidget {
  const HubScreen({super.key});

  @override
  ConsumerState<HubScreen> createState() => _HubScreenState();
}

class _HubScreenState extends ConsumerState<HubScreen> {
  Timer?    _ticker;
  Duration  _elapsed      = Duration.zero;
  DateTime? _sessionStart;
  String?   _nomeMarca;

  @override
  void initState() {
    super.initState();
    _loadMarca();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final hubState = ref.read(hubViewModelProvider);
      if (hubState.streamingCount > 0) {
        _sessionStart ??= DateTime.now();
        setState(() => _elapsed = DateTime.now().difference(_sessionStart!));
      }
    });
  }

  Future<void> _loadMarca() async {
    final m = await ref.read(authServiceProvider).getNomeMarca();
    if (mounted) setState(() => _nomeMarca = m);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _durationLabel {
    final h = _elapsed.inHours;
    final m = _elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final hubState = ref.watch(hubViewModelProvider);
    final vm       = ref.read(hubViewModelProvider.notifier);
    final devices  = hubState.deviceList;
    final totalKcal = devices.fold<double>(0, (s, d) => s + (d.kcalSessao ?? 0));

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D12),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, hubState, devices, totalKcal),
            Expanded(
              child: devices.isEmpty
                  ? _buildEmpty(context)
                  : _buildGrid(context, devices, vm),
            ),
          ],
        ),
      ),
    );
  }

  // ── Header ───────────────────────────────────────────────────────────────────

  Widget _buildHeader(
    BuildContext context,
    HubState hubState,
    List<DeviceMetrics> devices,
    double totalKcal,
  ) {
    return Container(
      color: const Color(0xFF0D1117),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // ── Branding (esquerda) ──────────────────────────────────────────
          RichText(
            text: TextSpan(children: [
              const TextSpan(
                text: 'PULL.SE',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.5,
                ),
              ),
              const TextSpan(
                text: ' · BY ',
                style: TextStyle(
                  color: Color(0xFF4A5568),
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 1.0,
                ),
              ),
              const TextSpan(
                text: 'LAYA',
                style: TextStyle(
                  color: Color(0xFF4A5568),
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 1.0,
                ),
                ),
            ]),
          ),

          // ── Stats (centro) ───────────────────────────────────────────────
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 🔥 Total da turma
                if (totalKcal > 0) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text('🔥', style: TextStyle(fontSize: 14)),
                      const SizedBox(width: 6),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _fmtKcal(totalKcal),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(height: 1),
                          const Text(
                            'TOTAL DA TURMA',
                            style: TextStyle(
                              color: Color(0xFF4A5568),
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  _kDiv,
                ],

                // Duração (valor acima, label abaixo)
                if (_elapsed.inSeconds > 0) ...[
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        _durationLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          height: 1.0,
                        ),
                      ),
                      const SizedBox(height: 1),
                      const Text(
                        'DURAÇÃO',
                        style: TextStyle(
                          color: Color(0xFF4A5568),
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 241),
                ],

                // X / Y conectados — streaming em branco, resto muted
                RichText(
                  text: TextSpan(children: [
                    TextSpan(
                      text: '${hubState.streamingCount}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    TextSpan(
                      text: ' / ${devices.length} conectados',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ]),
                ),
              ],
            ),
          ),

          // ── Botões (direita) ─────────────────────────────────────────────
          const SizedBox(width: 16),
          _IconBtn(
            icon: Icons.bluetooth_searching_rounded,
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ConectarScreen())),
          ),
          const SizedBox(width: 4),
          _IconBtn(
            icon: Icons.settings_rounded,
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
    );
  }

  // ── Grid com ratio dinâmico para encaixar 3×3 sem scroll ─────────────────────

  Widget _buildGrid(
    BuildContext context,
    List<DeviceMetrics> devices,
    HubViewModel vm,
  ) {
    const cols      = 3;
    const rows      = 3;
    const spacing   = 4.0;
    const padding   = 4.0;

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final cardW = (constraints.maxWidth  - padding * 2 - spacing * (cols - 1)) / cols;
        final cardH = (constraints.maxHeight - padding * 2 - spacing * (rows - 1)) / rows;
        final ratio = cardW / cardH;

        return GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(padding),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            childAspectRatio: ratio,
          ),
          itemCount: devices.length,
          itemBuilder: (context, i) {
            final m = devices[i];
            return DeviceCard(
              metrics: m,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DetailScreen(mac: m.mac)),
              ),
              onReconnect: () => vm.resetDevice(m.mac),
            );
          },
        );
      },
    );
  }

  // ── Empty state ───────────────────────────────────────────────────────────────

  Widget _buildEmpty(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.04),
                border: Border.all(color: Colors.white12, width: 1.5),
              ),
              child: const Icon(Icons.bluetooth_searching_rounded,
                  color: Colors.white24, size: 36),
            ),
            const SizedBox(height: 20),
            const Text('NENHUMA PULSEIRA ATIVA',
                style: TextStyle(
                    color: Colors.white24,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0)),
            const SizedBox(height: 6),
            const Text('Toque em CONECTAR para iniciar',
                style: TextStyle(color: Colors.white24, fontSize: 11)),
          ],
        ),
      );

  // ── Helpers ───────────────────────────────────────────────────────────────────

  static String _fmtKcal(double kcal) {
    final n = kcal.round();
    if (n >= 1000) {
      final t = n ~/ 1000;
      final r = (n % 1000).toString().padLeft(3, '0');
      return '$t.$r kcal';
    }
    return '$n kcal';
  }

  static const _kDiv = Padding(
    padding: EdgeInsets.symmetric(horizontal: 120),
    child: SizedBox(height: 24, child: VerticalDivider(color: Color(0xFF2D3748), width: 1)),
  );
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _HeaderStat extends StatelessWidget {
  final String value;
  final String label;
  const _HeaderStat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  height: 1.0)),
          const SizedBox(height: 1),
          Text(label,
              style: const TextStyle(
                  color: Color(0xFF4A5568),
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2)),
        ],
      );
}

class _HeaderBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _HeaderBtn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF1565C0),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 14),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0)),
            ],
          ),
        ),
      );
}

class _IconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _IconBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, color: const Color(0xFF4A5568), size: 20),
        ),
      );
}
