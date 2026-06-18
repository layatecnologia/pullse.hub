import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';
import 'package:unlimit_hub_flutter/domain/model/fc_zone.dart';
import 'package:unlimit_hub_flutter/presentation/hub/hub_viewmodel.dart';

// ── Zone → card background ────────────────────────────────────────────────────

const _kZoneBg = {
  FcZone.rest:      Color(0xFF111827),
  FcZone.warmup:    Color(0xFF29B6F6),
  FcZone.fatBurn:   Color(0xFF66BB6A),
  FcZone.aerobic:   Color(0xFFFFCA28),
  FcZone.anaerobic: Color(0xFFFF7043),
  FcZone.peak:      Color(0xFFEF5350),
};

const _kOfflineBg = Color(0xFF111827);

int _zoneNum(FcZone z) => switch (z) {
      FcZone.rest      => 0,
      FcZone.warmup    => 1,
      FcZone.fatBurn   => 2,
      FcZone.aerobic   => 3,
      FcZone.anaerobic => 4,
      FcZone.peak      => 5,
    };

// ── Legibility helpers ────────────────────────────────────────────────────────

// Yellow zone needs dark text for contrast
Color _textPrimary(FcZone z) =>
    z == FcZone.aerobic ? const Color(0xFF4A3500) : Colors.white;

Color _textSecondary(FcZone z) =>
    z == FcZone.aerobic ? const Color(0xFF7A5C00) : Colors.white60;

// ── DeviceCard ────────────────────────────────────────────────────────────────

class DeviceCard extends StatelessWidget {
  final DeviceMetrics metrics;
  final VoidCallback? onTap;
  final VoidCallback? onReconnect;

  const DeviceCard({
    super.key,
    required this.metrics,
    this.onTap,
    this.onReconnect,
  });

  DeviceMetrics get m => metrics;

  bool get _isOnline =>
      m.state == DeviceState.streaming ||
      m.state == DeviceState.connecting ||
      m.state == DeviceState.degraded;

  FcZone get _zone =>
      m.pctFcMax != null ? FcZoneX.from(m.pctFcMax!) : FcZone.rest;

  @override
  Widget build(BuildContext context) {
    final bg = _isOnline ? (_kZoneBg[_zone] ?? _kOfflineBg) : _kOfflineBg;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: _isOnline ? _buildOnline() : _buildOffline(),
      ),
    );
  }

  // ── Online ──────────────────────────────────────────────────────────────────

  Widget _buildOnline() {
    final zone = _zone;
    final pct  = m.pctFcMax;
    final kcal = m.kcalSessao;
    final bpm  = m.bpm;
    final tp   = _textPrimary(zone);
    final ts   = _textSecondary(zone);

    return LayoutBuilder(builder: (ctx, box) {
      final W           = box.maxWidth;
      final H           = box.maxHeight;
      final gaugeSize   = math.min(H * 0.58, W * 0.38);
      final gaugeLeft   = (W - gaugeSize) / 2;   // centro horizontal exato
      final gaugeTop    = (H - gaugeSize) / 2;   // centro vertical exato
      final metricsW    = gaugeLeft - 20;         // coluna esquerda até gauge
      final valueFontSz = (H * 0.16).clamp(14.0, 28.0);

      return Stack(
        children: [
          // ── Nome + badge (topo) ─────────────────────────────────────────
          Positioned(
            top: 8, left: 12, right: 12,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Center(
                  child: Text(
                    m.name.toUpperCase(),
                    style: TextStyle(
                      color: tp,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
                if (pct != null)
                  Positioned(
                    right: 0,
                    child: _ZonaBadge(n: _zoneNum(zone), zone: zone),
                  ),
              ],
            ),
          ),

          // ── Métricas (esquerda, centralizado verticalmente) ──────────────
          Positioned(
            left: 12, top: 0, bottom: 0,
            width: metricsW.clamp(60, W * 0.45),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Metric(
                  value: (kcal != null && kcal > 0)
                      ? kcal.toStringAsFixed(0)
                      : '--',
                  label: 'CALORIAS',
                  textColor: tp,
                  labelColor: ts,
                  valueFontSize: valueFontSz,
                ),
                SizedBox(height: H * 0.05),
                _Metric(
                  value: bpm != null ? '$bpm' : '--',
                  label: 'BATIMENTOS',
                  textColor: tp,
                  labelColor: ts,
                  valueFontSize: valueFontSz,
                ),
              ],
            ),
          ),

          // ── Gauge: posicionado no centro absoluto do card ────────────────
          Positioned(
            left: gaugeLeft,
            top: gaugeTop,
            width: gaugeSize,
            height: gaugeSize,
            child: _RingGauge(
              pct: pct ?? 0,
              dimmed: pct == null,
              zone: zone,
              size: gaugeSize,
            ),
          ),
        ],
      );
    });
  }

  // ── Offline ─────────────────────────────────────────────────────────────────

  Widget _buildOffline() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.signal_wifi_off_rounded,
                color: Colors.white24, size: 24),
            const SizedBox(height: 6),
            Text(
              m.name.toUpperCase(),
              style: const TextStyle(
                  color: Colors.white38,
                  fontSize: 11,
                  fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 3),
            const Text(
              'SEM SINAL',
              style: TextStyle(
                  color: Colors.white24,
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.8),
            ),
            if (onReconnect != null) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: onReconnect,
                child: const Text('RECONECTAR',
                    style: TextStyle(
                        color: Colors.white30,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        decoration: TextDecoration.underline,
                        decorationColor: Colors.white30)),
              ),
            ],
          ],
        ),
      );
}

// ── Zone badge ─────────────────────────────────────────────────────────────────

class _ZonaBadge extends StatelessWidget {
  final int    n;
  final FcZone zone;
  const _ZonaBadge({required this.n, required this.zone});

  Color get _border => zone == FcZone.aerobic
      ? const Color(0x557A5C00)
      : Colors.white30;

  Color get _bg => zone == FcZone.aerobic
      ? Colors.black.withOpacity(0.08)
      : Colors.white.withOpacity(0.12);

  Color get _text => zone == FcZone.aerobic
      ? const Color(0xFF4A3500)
      : Colors.white;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: _border),
        ),
        child: Text(
          'ZONA $n',
          style: TextStyle(
              color: _text,
              fontSize: 7,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6),
        ),
      );
}

// ── Metric block ───────────────────────────────────────────────────────────────

class _Metric extends StatelessWidget {
  final String value;
  final String label;
  final Color  textColor;
  final Color  labelColor;
  final double valueFontSize;
  const _Metric({
    required this.value,
    required this.label,
    required this.textColor,
    required this.labelColor,
    this.valueFontSize = 42,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: TextStyle(
                  color: textColor,
                  fontSize: valueFontSize,
                  fontWeight: FontWeight.w900,
                  height: 1.0)),
          Text(label,
              style: TextStyle(
                  color: labelColor,
                  fontSize: (valueFontSize * 0.28).clamp(8, 13),
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4)),
        ],
      );
}

// ── Ring gauge ─────────────────────────────────────────────────────────────────

class _RingGauge extends StatelessWidget {
  final int    pct;
  final bool   dimmed;
  final FcZone zone;
  final double size;

  const _RingGauge({
    required this.pct,
    required this.zone,
    required this.size,
    this.dimmed = false,
  });

  Color get _textColor  => _textPrimary(zone);
  Color get _mutedColor => _textSecondary(zone);

  @override
  Widget build(BuildContext context) {
    final s = size;
    return SizedBox(
      width: s,
      height: s,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(s, s),
            painter: _RingPainter(pct: pct, dimmed: dimmed, zone: zone),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dimmed ? '--%' : '$pct%',
                style: TextStyle(
                    color: dimmed ? Colors.white24 : _textColor,
                    fontSize: s * 0.26,
                    fontWeight: FontWeight.w900,
                    height: 1.0),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final int    pct;
  final bool   dimmed;
  final FcZone zone;
  const _RingPainter({required this.pct, required this.dimmed, required this.zone});

  Color get _track =>
      zone == FcZone.aerobic
          ? Colors.black.withOpacity(0.18)
          : Colors.white.withOpacity(0.35);

  Color get _arc =>
      zone == FcZone.aerobic ? Colors.white.withOpacity(0.9) : Colors.white;

  @override
  void paint(Canvas canvas, Size size) {
    final center  = Offset(size.width / 2, size.height / 2);
    final strokeW = size.width * 0.10;
    final radius  = size.width / 2 - strokeW / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = _track
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW,
    );

    if (!dimmed && pct > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * pct.clamp(0, 100) / 100,
        false,
        Paint()
          ..color = _arc
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.pct != pct || old.dimmed != dimmed || old.zone != zone;
}
