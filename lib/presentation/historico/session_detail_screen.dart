import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/domain/model/leitura_item.dart';
import 'package:unlimit_hub_flutter/domain/model/sessao_resumo.dart';
import 'package:unlimit_hub_flutter/presentation/theme/app_theme.dart';

// ── Provider ──────────────────────────────────────────────────────────────────

final leiturasPorSessaoProvider =
    FutureProvider.autoDispose.family<List<LeituraItem>, int>((ref, idSessao) {
  final client = ref.watch(apiClientProvider);
  return client
      .getLeiturasPorSessao(idSessao, limit: 200)
      .then((list) => list.reversed.toList()); // DESC → ASC para o gráfico
});

// ── Screen ────────────────────────────────────────────────────────────────────

class SessionDetailScreen extends ConsumerWidget {
  final SessaoResumo sessao;
  const SessionDetailScreen({super.key, required this.sessao});

  static final _dateFmt = DateFormat('dd/MM/yy HH:mm');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leituras = ref.watch(leiturasPorSessaoProvider(sessao.id));

    return Scaffold(
      backgroundColor: UTheme.bg,
      appBar: AppBar(
        backgroundColor: UTheme.surface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: UTheme.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sessao.label,
              style: const TextStyle(
                color: UTheme.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            Text(
              sessao.dispositivoModelo,
              style: const TextStyle(color: UTheme.textMuted, fontSize: 10),
            ),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: UTheme.divider),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: UTheme.textSecondary),
            onPressed: () =>
                ref.invalidate(leiturasPorSessaoProvider(sessao.id)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Info card ──────────────────────────────────────────────────────
          _InfoCard(sessao: sessao),
          const SizedBox(height: 16),

          // ── Métricas médias ────────────────────────────────────────────────
          _MetricsCard(sessao: sessao),
          const SizedBox(height: 16),

          // ── Gráfico BPM ────────────────────────────────────────────────────
          leituras.when(
            loading: () => const SizedBox(
              height: 200,
              child: Center(
                  child: CircularProgressIndicator(color: UTheme.accent)),
            ),
            error: (e, _) => Center(
              child: Text(e.toString(),
                  style: const TextStyle(color: UTheme.degraded)),
            ),
            data: (list) {
              if (list.isEmpty) {
                return const Center(
                  child: Text('Sem leituras nesta sessão.',
                      style: TextStyle(color: UTheme.textMuted)),
                );
              }
              return Column(
                children: [
                  _ChartCard(
                    title: 'BPM',
                    color: UTheme.heart,
                    leituras: list,
                    getValue: (l) => l.bpm.toDouble(),
                    unit: 'bpm',
                  ),
                  if (list.any((l) => l.spo2Percentual != null)) ...[
                    const SizedBox(height: 16),
                    _ChartCard(
                      title: 'SpO₂',
                      color: UTheme.spo2,
                      leituras: list,
                      getValue: (l) => l.spo2Percentual?.toDouble(),
                      unit: '%',
                      minY: 85,
                      maxY: 100,
                    ),
                  ],
                  if (list.any((l) => l.rmssdMs != null)) ...[
                    const SizedBox(height: 16),
                    _ChartCard(
                      title: 'HRV (RMSSD)',
                      color: UTheme.hrv,
                      leituras: list,
                      getValue: (l) => l.rmssdMs?.toDouble(),
                      unit: 'ms',
                    ),
                  ],
                  const SizedBox(height: 16),
                  _ReadingTable(leituras: list),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// ── Info Card ─────────────────────────────────────────────────────────────────

class _InfoCard extends StatelessWidget {
  final SessaoResumo sessao;
  const _InfoCard({required this.sessao});

  static final _fmt = DateFormat('dd/MM/yy HH:mm');

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Row('Dispositivo',
              '${sessao.dispositivoModelo}  ·  ${sessao.dispositivoProtocolo}'),
          _Row('MAC', sessao.dispositivoMac),
          _Row('Início', _fmt.format(sessao.dtInicio.toLocal())),
          _Row('Duração', sessao.duracaoFormatada),
          _Row('Leituras', '${sessao.totalLeituras}'),
          _Row('Status', sessao.ativo ? 'Em andamento' : 'Encerrada',
              color: sessao.ativo ? UTheme.live : UTheme.textSecondary),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _Row(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(label,
                style: const TextStyle(color: UTheme.textMuted, fontSize: 12)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    color: color ?? UTheme.textSecondary, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

// ── Metrics Card ──────────────────────────────────────────────────────────────

class _MetricsCard extends StatelessWidget {
  final SessaoResumo sessao;
  const _MetricsCard({required this.sessao});

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _MetricCol('BPM médio',
              sessao.bpmMedio?.toStringAsFixed(0) ?? '—',
              UTheme.heart),
          if (sessao.spo2Medio != null)
            _MetricCol('SpO₂ médio',
                '${sessao.spo2Medio!.toStringAsFixed(0)}%',
                UTheme.spo2),
          if (sessao.hrvMedio != null)
            _MetricCol('HRV médio',
                '${sessao.hrvMedio!.toStringAsFixed(0)}ms',
                UTheme.hrv),
        ],
      ),
    );
  }
}

class _MetricCol extends StatelessWidget {
  final String label;
  final String value;
  final Color  color;
  const _MetricCol(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value,
            style: TextStyle(
                color: color, fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(label,
            style: const TextStyle(color: UTheme.textMuted, fontSize: 11)),
      ],
    );
  }
}

// ── Chart Card ────────────────────────────────────────────────────────────────

class _ChartCard extends StatelessWidget {
  final String title;
  final Color  color;
  final List<LeituraItem> leituras;
  final double? Function(LeituraItem) getValue;
  final String unit;
  final double? minY;
  final double? maxY;

  const _ChartCard({
    required this.title,
    required this.color,
    required this.leituras,
    required this.getValue,
    required this.unit,
    this.minY,
    this.maxY,
  });

  @override
  Widget build(BuildContext context) {
    final values = leituras
        .map(getValue)
        .where((v) => v != null)
        .cast<double>()
        .toList();

    if (values.isEmpty) return const SizedBox.shrink();

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(),
              style: UTheme.tsSectionLabel),
          const SizedBox(height: 12),
          SizedBox(
            height: 150,
            child: _LineChart(
              values:  values,
              color:   color,
              unit:    unit,
              minY:    minY,
              maxY:    maxY,
            ),
          ),
        ],
      ),
    );
  }
}

// ── CustomPainter line chart ──────────────────────────────────────────────────

class _LineChart extends StatelessWidget {
  final List<double> values;
  final Color  color;
  final String unit;
  final double? minY;
  final double? maxY;

  const _LineChart({
    required this.values,
    required this.color,
    required this.unit,
    this.minY,
    this.maxY,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _LinePainter(
        values: values,
        color:  color,
        minY:   minY,
        maxY:   maxY,
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<double> values;
  final Color  color;
  final double? minY;
  final double? maxY;

  const _LinePainter({
    required this.values,
    required this.color,
    this.minY,
    this.maxY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    final lo = minY ?? values.reduce(math.min);
    final hi = maxY ?? values.reduce(math.max);
    final range = (hi - lo).clamp(1.0, double.infinity);

    double x(int i) => i / (values.length - 1) * size.width;
    double y(double v) =>
        size.height - ((v - lo) / range * size.height).clamp(0.0, size.height);

    // Fill gradient
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end:   Alignment.bottomCenter,
        colors: [color.withOpacity(0.25), color.withOpacity(0.0)],
      ).createShader(Offset.zero & size);

    final fillPath = Path()..moveTo(x(0), size.height);
    for (var i = 0; i < values.length; i++) {
      fillPath.lineTo(x(i), y(values[i]));
    }
    fillPath.lineTo(x(values.length - 1), size.height);
    fillPath.close();
    canvas.drawPath(fillPath, fillPaint);

    // Line
    final linePaint = Paint()
      ..color       = color
      ..strokeWidth = 2
      ..style       = PaintingStyle.stroke
      ..strokeCap   = StrokeCap.round
      ..strokeJoin  = StrokeJoin.round;

    final linePath = Path()..moveTo(x(0), y(values[0]));
    for (var i = 1; i < values.length; i++) {
      linePath.lineTo(x(i), y(values[i]));
    }
    canvas.drawPath(linePath, linePaint);

    // Y-axis labels (min / max)
    const style = TextStyle(color: UTheme.textMuted, fontSize: 10);
    void drawLabel(String text, Offset offset) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, offset);
    }

    drawLabel(lo.toStringAsFixed(0), Offset(4, size.height - 14));
    drawLabel(hi.toStringAsFixed(0), const Offset(4, 2));
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.color != color;
}

// ── Reading table ─────────────────────────────────────────────────────────────

class _ReadingTable extends StatelessWidget {
  final List<LeituraItem> leituras;
  const _ReadingTable({required this.leituras});

  static final _timeFmt = DateFormat('HH:mm:ss');

  @override
  Widget build(BuildContext context) {
    final reversed = leituras.reversed.toList(); // mais recente primeiro

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('LEITURAS DETALHADAS',
              style: UTheme.tsSectionLabel),
          const SizedBox(height: 8),

          // Header
          const Row(
            children: [
              _TH('Hora',  flex: 3),
              _TH('BPM',   flex: 2),
              _TH('SpO2',  flex: 2),
              _TH('HRV',   flex: 2),
              _TH('Bat.',  flex: 2),
            ],
          ),
          const Divider(color: UTheme.divider),

          ...reversed.take(50).map((l) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    _TD(_timeFmt.format(l.timestamp.toLocal()), flex: 3),
                    _TD('${l.bpm}', flex: 2, color: UTheme.heart),
                    _TD(l.spo2Percentual != null
                        ? '${l.spo2Percentual}%' : '—', flex: 2,
                        color: UTheme.spo2),
                    _TD(l.rmssdMs != null
                        ? '${l.rmssdMs}ms' : '—', flex: 2,
                        color: UTheme.hrv),
                    _TD(l.bateriaPercentual != null
                        ? '${l.bateriaPercentual}%' : '—', flex: 2),
                  ],
                ),
              )),

          if (reversed.length > 50)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '... e mais ${reversed.length - 50} leituras',
                style: const TextStyle(color: UTheme.textMuted, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}

class _TH extends StatelessWidget {
  final String text;
  final int flex;
  const _TH(this.text, {required this.flex});

  @override
  Widget build(BuildContext context) => Expanded(
        flex: flex,
        child: Text(text,
            style: UTheme.tsSectionLabel),
      );
}

class _TD extends StatelessWidget {
  final String text;
  final int    flex;
  final Color? color;
  const _TD(this.text, {required this.flex, this.color});

  @override
  Widget build(BuildContext context) => Expanded(
        flex: flex,
        child: Text(text,
            style: TextStyle(
                color: color ?? UTheme.textSecondary, fontSize: 12)),
      );
}

// ── Shared container ──────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: UTheme.surface,
          borderRadius: BorderRadius.circular(UTheme.radiusCard),
          border: Border.all(color: UTheme.divider),
        ),
        child: child,
      );
}
