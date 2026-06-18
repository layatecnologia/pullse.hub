import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';
import 'package:unlimit_hub_flutter/presentation/hub/hub_viewmodel.dart';
import 'package:unlimit_hub_flutter/presentation/theme/app_theme.dart';

class DetailScreen extends ConsumerWidget {
  final String mac;
  const DetailScreen({super.key, required this.mac});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(
      hubViewModelProvider.select((s) => s.devices[mac.toUpperCase()]),
    );

    if (metrics == null) {
      return Scaffold(
        backgroundColor: UTheme.bg,
        appBar: AppBar(backgroundColor: UTheme.surface),
        body: const Center(
          child: Text('Device não encontrado',
              style: TextStyle(color: UTheme.textSecondary)),
        ),
      );
    }

    final stateColor = _stateColor(metrics.state);

    return Scaffold(
      backgroundColor: UTheme.bg,
      body: CustomScrollView(
        slivers: [
          _buildSliverAppBar(context, metrics, stateColor, ref),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildBpmChart(metrics),
                const SizedBox(height: 20),
                _buildMetricsSection(metrics),
                const SizedBox(height: 20),
                _buildActions(metrics, ref),
                const SizedBox(height: 32),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSliverAppBar(
    BuildContext context,
    DeviceMetrics metrics,
    Color stateColor,
    WidgetRef ref,
  ) {
    return SliverAppBar(
      pinned: true,
      expandedHeight: 120,
      backgroundColor: UTheme.surface,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: UTheme.textPrimary),
        onPressed: () => Navigator.pop(context),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                stateColor.withOpacity(0.2),
                UTheme.surface,
              ],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(60, 12, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Avatar
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: stateColor.withOpacity(0.12),
                      border: Border.all(color: stateColor.withOpacity(0.5)),
                    ),
                    child: Icon(Icons.person_rounded,
                        color: stateColor, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          metrics.name,
                          style: const TextStyle(
                            color: UTheme.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          metrics.mac,
                          style: const TextStyle(
                            color: UTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _StateChip(state: metrics.state),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBpmChart(DeviceMetrics metrics) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.favorite_rounded, color: UTheme.heart, size: 16),
            const SizedBox(width: 8),
            const Text(
              'FREQUÊNCIA CARDÍACA',
              style: UTheme.tsSectionLabel,
            ),
            const Spacer(),
            if (metrics.bpm != null)
              RichText(
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: '${metrics.bpm}',
                      style: const TextStyle(
                        color: UTheme.heart,
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        height: 1,
                      ),
                    ),
                    const TextSpan(
                      text: ' bpm',
                      style: TextStyle(
                        color: UTheme.textMuted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 160,
          decoration: BoxDecoration(
            color: UTheme.surface,
            borderRadius: BorderRadius.circular(UTheme.radiusCard),
            border: Border.all(color: UTheme.divider),
          ),
          child: metrics.bpmHistory.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sensors_off_rounded,
                          color: UTheme.textMuted, size: 28),
                      const SizedBox(height: 8),
                      const Text(
                        'Aguardando dados...',
                        style: TextStyle(
                            color: UTheme.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _BpmChartPainter(history: metrics.bpmHistory),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildMetricsSection(DeviceMetrics metrics) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('MÉTRICAS', style: UTheme.tsSectionLabel),
        const SizedBox(height: 12),
        _buildMetricsGrid(metrics),
      ],
    );
  }

  Widget _buildMetricsGrid(DeviceMetrics metrics) {
    final tiles = <Widget>[];

    tiles.add(_MetricTile(
      icon: metrics.batteryAlert
          ? Icons.battery_alert_rounded
          : Icons.battery_full_rounded,
      color: metrics.batteryAlert ? UTheme.batteryLow : UTheme.battery,
      label: 'BATERIA',
      value: metrics.battery != null ? '${metrics.battery}%' : '--',
      alert: metrics.batteryAlert,
      sub: metrics.batteryAlert ? 'Trocar em breve' : null,
    ));

    if (metrics.isNus && metrics.spo2 != null) {
      tiles.add(_MetricTile(
        icon: Icons.water_drop_rounded,
        color: metrics.spo2Alert ? UTheme.degraded : UTheme.spo2,
        label: 'SpO₂',
        value: '${metrics.spo2}%',
        alert: metrics.spo2Alert,
        sub: metrics.spo2Alert ? 'Abaixo de 94%' : 'Saturação normal',
      ));
    }

    if (metrics.isNus && metrics.steps != null) {
      tiles.add(_MetricTile(
        icon: Icons.directions_walk_rounded,
        color: UTheme.steps,
        label: 'PASSOS',
        value: _fmt(metrics.steps!),
      ));
    }

    // Calorias HR-based (Keytel) — disponível para qualquer device com perfil
    if (metrics.kcalSessao != null && metrics.kcalSessao! > 0) {
      tiles.add(_MetricTile(
        icon: Icons.local_fire_department_rounded,
        color: UTheme.calories,
        label: 'CALORIAS',
        value: _fmtKcal(metrics.kcalSessao!),
        sub: 'na sessão (HR)',
      ));
    } else if (metrics.isNus && metrics.calories != null) {
      // Fallback: estimativa do dispositivo (H59 — pedômetro, diário)
      tiles.add(_MetricTile(
        icon: Icons.local_fire_department_rounded,
        color: UTheme.calories,
        label: 'CALORIAS',
        value: '${metrics.calories!.toStringAsFixed(0)} kcal',
        sub: 'estimativa diária',
      ));
    }

    if (!metrics.isNus && metrics.hrv != null) {
      tiles.add(_MetricTile(
        icon: Icons.monitor_heart_outlined,
        color: UTheme.hrv,
        label: 'HRV (RMSSD)',
        value: '${metrics.hrv} ms',
        sub: _hrvLabel(metrics.hrv!),
      ));
    }

    if (tiles.isEmpty) return const SizedBox.shrink();

    return GridView.count(
      crossAxisCount: 3,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: tiles,
    );
  }

  Widget _buildActions(DeviceMetrics metrics, WidgetRef ref) {
    final vm = ref.read(hubViewModelProvider.notifier);

    return Builder(builder: (context) {
      return Column(
        children: [
          if (metrics.isDegraded) ...[
            _ActionButton(
              icon: Icons.refresh_rounded,
              label: 'Resetar Circuit Breaker',
              color: UTheme.connecting,
              onTap: () => vm.resetDevice(metrics.mac),
            ),
            const SizedBox(height: 10),
          ],
          _ActionButton(
            icon: Icons.bluetooth_disabled_rounded,
            label: 'Desconectar pulseira',
            color: UTheme.degraded,
            onTap: () {
              vm.removeDevice(metrics.mac);
              Navigator.pop(context);
            },
          ),
        ],
      );
    });
  }

  static Color _stateColor(DeviceState state) => switch (state) {
        DeviceState.streaming  => UTheme.live,
        DeviceState.connecting => UTheme.connecting,
        DeviceState.degraded   => UTheme.degraded,
        _                      => UTheme.offline,
      };

  static String _hrvLabel(int rmssd) {
    if (rmssd < 20) return 'Baixo — alta fadiga';
    if (rmssd < 40) return 'Moderado';
    if (rmssd < 80) return 'Bom';
    return 'Excelente';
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

  static String _fmtKcal(double kcal) =>
      kcal >= 100
          ? '${kcal.toStringAsFixed(0)} kcal'
          : '${kcal.toStringAsFixed(1)} kcal';
}

// ── BPM Chart ─────────────────────────────────────────────────────────────────

class _BpmChartPainter extends CustomPainter {
  final List<int> history;
  const _BpmChartPainter({required this.history});

  @override
  void paint(Canvas canvas, Size size) {
    if (history.length < 2) return;

    final minBpm = history.reduce((a, b) => a < b ? a : b).toDouble();
    final maxBpm = history.reduce((a, b) => a > b ? a : b).toDouble();
    final range  = (maxBpm - minBpm).clamp(10.0, double.infinity);
    final n      = history.length;
    final xStep  = size.width / (n - 1);

    Offset pt(int i) {
      final y = size.height -
          ((history[i] - minBpm) / range) * size.height * 0.82 -
          size.height * 0.09;
      return Offset(i * xStep, y.clamp(0.0, size.height));
    }

    // Grid lines
    final gridPaint = Paint()
      ..color = UTheme.divider
      ..strokeWidth = 0.8;
    for (var f in [0.25, 0.5, 0.75]) {
      final y = size.height * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Fill
    final fillPath = Path()..moveTo(0, size.height);
    for (var i = 0; i < n; i++) {
      fillPath.lineTo(pt(i).dx, pt(i).dy);
    }
    fillPath.lineTo((n - 1) * xStep, size.height);
    fillPath.close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            UTheme.heart.withOpacity(0.35),
            UTheme.heart.withOpacity(0.02),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // Line
    final linePath = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < n; i++) {
      linePath.lineTo(pt(i).dx, pt(i).dy);
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = UTheme.heart
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Current point
    final last = pt(n - 1);
    canvas.drawCircle(last, 5,
        Paint()..color = UTheme.surface);
    canvas.drawCircle(last, 4,
        Paint()..color = UTheme.heart);

    // Y labels
    final ts = const TextStyle(color: UTheme.textMuted, fontSize: 9);
    void drawLabel(String text, double y) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: ts),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(4, y - 5));
    }

    drawLabel('${maxBpm.toInt()}', 0);
    drawLabel('${minBpm.toInt()}', size.height - 14);
  }

  @override
  bool shouldRepaint(_BpmChartPainter old) => old.history != history;
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _StateChip extends StatelessWidget {
  final DeviceState state;
  const _StateChip({required this.state});

  Color get color => switch (state) {
        DeviceState.streaming  => UTheme.live,
        DeviceState.connecting => UTheme.connecting,
        DeviceState.degraded   => UTheme.degraded,
        _                      => UTheme.offline,
      };

  String get label => switch (state) {
        DeviceState.streaming  => 'AO VIVO',
        DeviceState.connecting => 'CONECTANDO',
        DeviceState.degraded   => 'DEGRADADO',
        _                      => 'OFFLINE',
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6, height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final bool alert;
  final String? sub;

  const _MetricTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.alert = false,
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.05),
        borderRadius: BorderRadius.circular(UTheme.radiusCard),
        border: Border.all(
          color: alert ? UTheme.degraded : color.withOpacity(0.25),
          width: alert ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            alert ? Icons.warning_amber_rounded : icon,
            color: color,
            size: 22,
          ),
          const SizedBox(height: 6),
          FittedBox(
            child: Text(
              value,
              style: UTheme.tsMetricValue.copyWith(color: color, fontSize: 22),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: UTheme.tsSectionLabel,
            textAlign: TextAlign.center,
          ),
          if (sub != null) ...[
            const SizedBox(height: 3),
            Text(
              sub!,
              style: TextStyle(
                color: alert ? UTheme.degraded : UTheme.textMuted,
                fontSize: 9,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withOpacity(0.5)),
          backgroundColor: color.withOpacity(0.06),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UTheme.radiusButton),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}
