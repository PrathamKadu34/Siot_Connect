import 'package:flutter/material.dart';

/// Clean, professional typography scale built on the platform system font
/// (no paid/licensed font downloads required, works fully offline).
abstract final class AppTypography {
  static TextTheme textTheme(Brightness brightness) {
    final base = Typography.material2021(
      brightness: brightness,
      platform: TargetPlatform.android,
    ).black;
    return base.copyWith(
      displayLarge: base.displayLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      displayMedium: base.displayMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
      headlineMedium: base.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.45),
      bodySmall: base.bodySmall?.copyWith(height: 1.4),
      color: brightness == Brightness.dark ? Colors.white : const Color(0xFF14213D),
    );
  }
}
