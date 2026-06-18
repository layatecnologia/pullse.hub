import 'package:flutter/material.dart';

/// Design system do Unlimit Hub.
/// Paleta fitness-premium: dark navy + electric blue + métricas vibrantes.
abstract class UTheme {
  // ── Background ─────────────────────────────────────────────────────────────
  static const bg         = Color(0xFF07070F);
  static const surface    = Color(0xFF0E0E1C);
  static const surfaceHi  = Color(0xFF141428);
  static const divider    = Color(0xFF1E1E36);

  // ── Brand ──────────────────────────────────────────────────────────────────
  static const accent     = Color(0xFF2979FF);
  static const accentDim  = Color(0xFF1A3A6E);

  // ── Device state ──────────────────────────────────────────────────────────
  static const live       = Color(0xFF00E676);
  static const connecting = Color(0xFFFF9100);
  static const degraded   = Color(0xFFFF1744);
  static const offline    = Color(0xFF424242);

  // ── Metric colors ─────────────────────────────────────────────────────────
  static const heart      = Color(0xFFFF1744);
  static const spo2       = Color(0xFF00B0FF);
  static const hrv        = Color(0xFFD500F9);
  static const steps      = Color(0xFFFF6D00);
  static const calories   = Color(0xFFFF3D00);
  static const battery    = Color(0xFF00E676);
  static const batteryLow = Color(0xFFFF1744);

  // ── Text ──────────────────────────────────────────────────────────────────
  static const textPrimary   = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFF9E9EC8);
  static const textMuted     = Color(0xFF4A4A6A);

  // ── State helpers ─────────────────────────────────────────────────────────
  static Color stateColor(String state) => switch (state) {
        'streaming'  => live,
        'connecting' => connecting,
        'degraded'   => degraded,
        _            => offline,
      };

  // ── Gradients ─────────────────────────────────────────────────────────────
  static const headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0D1B4B), Color(0xFF070713)],
  );

  static LinearGradient cardGradient(Color stateCol) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      stateCol.withOpacity(0.06),
      const Color(0xFF0E0E1C),
    ],
  );

  // ── Shapes ────────────────────────────────────────────────────────────────
  static const radiusCard   = 14.0;
  static const radiusChip   = 8.0;
  static const radiusButton = 10.0;

  // ── Text styles ───────────────────────────────────────────────────────────
  static const tsAppTitle = TextStyle(
    color: textPrimary,
    fontSize: 20,
    fontWeight: FontWeight.w800,
    letterSpacing: 1.5,
  );

  static const tsSectionLabel = TextStyle(
    color: textMuted,
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 2.0,
  );

  static const tsBpmHero = TextStyle(
    color: textPrimary,
    fontSize: 52,
    fontWeight: FontWeight.w900,
    height: 1.0,
  );

  static const tsMetricValue = TextStyle(
    color: textPrimary,
    fontSize: 28,
    fontWeight: FontWeight.w800,
    height: 1.0,
  );

  static const tsMetricLabel = TextStyle(
    color: textSecondary,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
  );

  // ── ThemeData ─────────────────────────────────────────────────────────────
  static ThemeData get theme => ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: bg,
    colorScheme: const ColorScheme.dark(
      primary: accent,
      surface: surface,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      iconTheme: IconThemeData(color: textPrimary),
      titleTextStyle: TextStyle(
        color: textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusButton),
        ),
        padding: const EdgeInsets.symmetric(vertical: 14),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          letterSpacing: 0.5,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surfaceHi,
      hintStyle: const TextStyle(color: textMuted, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusButton),
        borderSide: const BorderSide(color: divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusButton),
        borderSide: const BorderSide(color: divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusButton),
        borderSide: const BorderSide(color: accent, width: 1.5),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    dividerColor: divider,
    dividerTheme: const DividerThemeData(color: divider, thickness: 1),
  );
}
