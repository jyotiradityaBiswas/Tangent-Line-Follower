import 'package:flutter/material.dart';

/// Tangent visual identity: premium dark matte, tactile / skeuomorphic.
class AppColors {
  AppColors._();

  // Core surfaces (matte, no glossy gradients)
  static const bg = Color(0xFF0E1013);
  static const surface = Color(0xFF14171C);
  static const surfaceRaised = Color(0xFF1A1E24);
  static const surfaceRaised2 = Color(0xFF20252C);
  static const panel = Color(0xFF181B20);
  static const panelRecessed = Color(0xFF0B0D10);
  static const bezel = Color(0xFF2A2F37);
  static const bezelDark = Color(0xFF050607);

  // Text / engrave
  static const text = Color(0xFFD7DCE2);
  static const textMuted = Color(0xFF8A9099);
  static const textDim = Color(0xFF5E6570);
  static const engraveLight = Color(0x22FFFFFF);
  static const engraveDark = Color(0xAA000000);

  // Accents (used sparingly; physical/industrial, not neon)
  static const accent = Color(0xFFD66A2D); // warm industrial orange
  static const accentDim = Color(0xFF8A4A28);
  static const good = Color(0xFF7FAF6A); // muted green
  static const warn = Color(0xFFD2A24A);
  static const danger = Color(0xFFC45A4A);

  // Seven-segment LED
  static const segOn = Color(0xFFE46A2C);
  static const segOff = Color(0xFF2A1A14);
  static const segGlow = Color(0x55E46A2C);
  static const segPanel = Color(0xFF100D0B);
}

class AppTheme {
  AppTheme._();

  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: AppColors.bg,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.accent,
        secondary: AppColors.accent,
        surface: AppColors.surface,
        onSurface: AppColors.text,
        error: AppColors.danger,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.text,
        displayColor: AppColors.text,
        fontFamily: 'Roboto',
      ),
      dividerColor: AppColors.bezel,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      iconTheme: const IconThemeData(color: AppColors.textMuted),
    );
  }
}

/// Common tactile decoration helpers.
class Tactile {
  Tactile._();

  /// Raised matte plate (like a machined panel).
  static BoxDecoration raised({
    double radius = 10,
    Color color = AppColors.surfaceRaised,
    bool subtle = false,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppColors.bezelDark, width: 1),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(subtle ? 0.45 : 0.65),
          offset: const Offset(3, 4),
          blurRadius: subtle ? 6 : 10,
          spreadRadius: 0,
        ),
        BoxShadow(
          color: Colors.white.withOpacity(subtle ? 0.035 : 0.05),
          offset: const Offset(-2, -2),
          blurRadius: subtle ? 4 : 6,
          spreadRadius: 0,
        ),
      ],
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(color, Colors.white, 0.035)!,
          color,
          Color.lerp(color, Colors.black, 0.12)!,
        ],
        stops: const [0.0, 0.45, 1.0],
      ),
    );
  }

  /// Recessed well / bezel (for displays and readouts).
  static BoxDecoration recessed({
    double radius = 8,
    Color color = AppColors.panelRecessed,
    Color? borderColor,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? const Color(0xFF2F2520), width: 1.2),
      boxShadow: const [
        // Inner shadow simulation via outer dark ring + top highlight
        BoxShadow(
          color: Color(0xCC000000),
          offset: Offset(2, 3),
          blurRadius: 6,
        ),
        BoxShadow(
          color: Color(0x18FFFFFF),
          offset: Offset(-1, -1),
          blurRadius: 2,
        ),
      ],
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF060708),
          Color(0xFF100D0B),
          Color(0xFF0A0908),
        ],
      ),
    );
  }

  /// Engraved/stenciled label style.
  static const TextStyle engravedLabel = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.6,
    color: AppColors.textMuted,
    shadows: [
      Shadow(color: Colors.black, offset: Offset(0, 1), blurRadius: 1),
      Shadow(color: Color(0x22FFFFFF), offset: Offset(0, -0.5), blurRadius: 0),
    ],
  );

  static const TextStyle panelTitle = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w800,
    letterSpacing: 2.0,
    color: AppColors.textMuted,
  );
}
