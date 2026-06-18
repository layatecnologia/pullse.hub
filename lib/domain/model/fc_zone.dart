import 'package:flutter/material.dart';

/// Zonas de frequência cardíaca baseadas em % FCmáx.
/// Referência: escala Myzone / ACSM.
enum FcZone {
  rest,      // < 50%
  warmup,    // 50–59%
  fatBurn,   // 60–69%
  aerobic,   // 70–79%
  anaerobic, // 80–89%
  peak,      // ≥ 90%
}

extension FcZoneX on FcZone {
  /// Retorna a zona para um dado percentual de FCmáx.
  static FcZone from(int pct) {
    if (pct >= 90) return FcZone.peak;
    if (pct >= 80) return FcZone.anaerobic;
    if (pct >= 70) return FcZone.aerobic;
    if (pct >= 60) return FcZone.fatBurn;
    if (pct >= 50) return FcZone.warmup;
    return FcZone.rest;
  }

  String get label => switch (this) {
        FcZone.rest      => 'DESCANSO',
        FcZone.warmup    => 'AQUECIMENTO',
        FcZone.fatBurn   => 'QUEIMA DE GORDURA',
        FcZone.aerobic   => 'AERÓBICO',
        FcZone.anaerobic => 'ANAERÓBICO',
        FcZone.peak      => 'PICO',
      };

  /// Cor vibrante da zona — usada para o número hero e bordas.
  Color get color => switch (this) {
        FcZone.rest      => const Color(0xFF607080),
        FcZone.warmup    => const Color(0xFF29B6F6),
        FcZone.fatBurn   => const Color(0xFF66BB6A),
        FcZone.aerobic   => const Color(0xFFFFCA28),
        FcZone.anaerobic => const Color(0xFFFF7043),
        FcZone.peak      => const Color(0xFFEF5350),
      };

  /// Cor de fundo escura do card — versão muito saturada e dark da zona.
  Color get bgColor => switch (this) {
        FcZone.rest      => const Color(0xFF0D1219),
        FcZone.warmup    => const Color(0xFF091928),
        FcZone.fatBurn   => const Color(0xFF091A0C),
        FcZone.aerobic   => const Color(0xFF1A1500),
        FcZone.anaerobic => const Color(0xFF1A0C06),
        FcZone.peak      => const Color(0xFF1A0505),
      };
}
