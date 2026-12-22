import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists non-sensitive UI preferences only (theme, offline cache toggle).
abstract class SettingsStorage {
  Future<ThemeMode> loadThemeMode();
  Future<void> saveThemeMode(ThemeMode mode);
  Future<bool> loadOfflineCache();
  Future<void> saveOfflineCache(bool enabled);
}

class SharedPrefsSettingsStorage implements SettingsStorage {
  SharedPrefsSettingsStorage(this._prefs);

  final SharedPreferences _prefs;
  static const _themeKey = 'siot_theme_mode';
  static const _offlineKey = 'siot_offline_cache';

  @override
  Future<ThemeMode> loadThemeMode() async {
    switch (_prefs.getString(_themeKey)) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  @override
  Future<void> saveThemeMode(ThemeMode mode) async {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_themeKey, value);
  }

  @override
  Future<bool> loadOfflineCache() async => _prefs.getBool(_offlineKey) ?? true;

  @override
  Future<void> saveOfflineCache(bool enabled) async =>
      _prefs.setBool(_offlineKey, enabled);
}

class InMemorySettingsStorage implements SettingsStorage {
  ThemeMode themeMode = ThemeMode.system;
  bool offlineCache = true;

  @override
  Future<ThemeMode> loadThemeMode() async => themeMode;

  @override
  Future<void> saveThemeMode(ThemeMode mode) async => themeMode = mode;

  @override
  Future<bool> loadOfflineCache() async => offlineCache;

  @override
  Future<void> saveOfflineCache(bool enabled) async => offlineCache = enabled;
}
