import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/entities/app_settings.dart';
import '../domain/repositories/repositories.dart';

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._repo) : super(const AppSettings());

  final SettingsRepository _repo;

  Future<void> load() async {
    state = await _repo.load();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _repo.save(state);
  }

  Future<void> setOfflineCache(bool enabled) async {
    state = state.copyWith(offlineCacheEnabled: enabled);
    await _repo.save(state);
  }
}
