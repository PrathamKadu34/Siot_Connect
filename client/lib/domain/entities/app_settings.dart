import 'package:flutter/material.dart';

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.offlineCacheEnabled = true,
  });

  final ThemeMode themeMode;
  final bool offlineCacheEnabled;

  AppSettings copyWith({ThemeMode? themeMode, bool? offlineCacheEnabled}) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      offlineCacheEnabled: offlineCacheEnabled ?? this.offlineCacheEnabled,
    );
  }
}
