import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_strings.dart';
import '../core/connectivity/connectivity_service.dart';
import '../core/offline/offline_cache.dart';
import '../core/network/api_client.dart';
import '../core/storage/app_preferences.dart';
import '../core/storage/session_storage.dart';
import '../data/providers/development_data_provider.dart';
import '../data/providers/remote_data_provider.dart';
import '../domain/entities/app_settings.dart';
import '../domain/repositories/repositories.dart';
import 'sync_controller.dart';

final sessionStorageProvider = Provider<SessionStorage>(
  (ref) => SecureSessionStorage(),
);

final settingsStorageProvider = Provider<SettingsStorage>(
  (ref) => throw UnimplementedError('Override settingsStorageProvider in bootstrap'),
);

final apiClientProvider = Provider<ApiClient>((ref) {
  final storage = ref.read(sessionStorageProvider);
  return ApiClient(tokenProvider: storage.readToken);
});

/// Selects the data provider from a build-time dart-define.
/// Production default: RemoteAuthRepository (REST API).
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (AppStrings.dataProvider == 'dev_local') {
    return DevelopmentDataProvider();
  }
  return RemoteAuthRepository(
    api: ref.read(apiClientProvider),
    storage: ref.read(sessionStorageProvider),
  );
});

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => RemoteSettingsRepository(ref.read(settingsStorageProvider)),
);

final metaRepositoryProvider = Provider<MetaRepository>(
  (ref) => RemoteMetaRepository(ref.read(apiClientProvider)),
);

final connectivityServiceProvider = Provider<ConnectivityService>(
  (ref) => ConnectivityService(),
);

final isOnlineProvider = StreamProvider<bool>(
  (ref) => ref.read(connectivityServiceProvider).isOnline,
);

/// Notifies GoRouter whenever authentication state changes.
final authRefreshNotifierProvider = Provider<ValueNotifier<int>>(
  (ref) => ValueNotifier<int>(0),
);

final offlineCacheProvider = Provider<OfflineCache>(
  (ref) => OfflineCache(),
);

final syncControllerProvider =
    StateNotifierProvider<SyncController, SyncState>((ref) {
  return SyncController(
    api: ref.read(apiClientProvider),
    cache: ref.read(offlineCacheProvider),
    connectivity: ref.read(connectivityServiceProvider),
    settings: ref.read(settingsControllerProvider.notifier),
  );
});

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettings>((ref) {
  return SettingsController(ref.read(settingsRepositoryProvider));
});

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  return AuthController(ref.read(authRepositoryProvider));
});

/// Initializes platform storage once before the app widget tree runs.
Future<ProviderContainer> createContainer() async {
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      settingsStorageProvider.overrideWithValue(SharedPrefsSettingsStorage(prefs)),
    ],
  );
  await container.read(settingsControllerProvider.notifier).load();
  await container.read(authControllerProvider.notifier).restore();
  return container;
}
