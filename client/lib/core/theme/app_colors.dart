import 'package:flutter/material.dart';

/// Brand palette: Navy Blue primary, white surfaces, professional blue accent,
/// light neutral grey background, plus accessible dark-mode equivalents.
abstract final class AppColors {
  static const Color navy = Color(0xFF0B1F3A);
  static const Color navyDark = Color(0xFF081628);
  static const Color professionalBlue = Color(0xFF1565C0);
  static const Color professionalBlueLight = Color(0xFF42A5F5);
  static const Color white = Color(0xFFFFFFFF);
  static const Color neutralBackground = Color(0xFFF4F6F9);
  static const Color neutralSurfaceDark = Color(0xFF121E2E);
  static const Color neutralBackgroundDark = Color(0xFF0A121D);
  static const Color success = Color(0xFF2E7D32);
  static const Color warning = Color(0xFFED6C02);
  static const Color error = Color(0xFFC62828);
  static const Color info = Color(0xFF0288D1);

  static ColorScheme lightScheme() => ColorScheme.fromSeed(
        seedColor: navy,
        brightness: Brightness.light,
        primary: navy,
        onPrimary: white,
        secondary: professionalBlue,
        onSecondary: white,
        surface: white,
        error: error,
      ).copyWith(
        surfaceContainerLowest: white,
        surfaceContainerLow: Color(0xFFF8FAFC),
        surfaceContainer: neutralBackground,
      );

  static ColorScheme darkScheme() => ColorScheme.fromSeed(
        seedColor: professionalBlueLight,
        brightness: Brightness.dark,
        primary: professionalBlueLight,
        onPrimary: navyDark,
        secondary: Color(0xFF90CAF9),
        onSecondary: navyDark,
        surface: neutralSurfaceDark,
        error: Color(0xFFEF9A9A),
      ).copyWith(
        surfaceContainerLowest: neutralBackgroundDark,
        surfaceContainerLow: neutralSurfaceDark,
        surfaceContainer: Color(0xFF1B2A3D),
      );
}
