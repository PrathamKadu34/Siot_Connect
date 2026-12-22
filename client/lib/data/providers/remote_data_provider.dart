import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/session_storage.dart';
import '../../domain/entities/app_settings.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/department.dart';
import '../../domain/entities/user_account.dart';
import '../../domain/repositories/repositories.dart';

/// Production-ready REST implementation. Sessions are stored in secure storage;
/// passwords are never cached locally.
class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository({required this.api, required this.storage});

  final ApiClient api;
  final SessionStorage storage;

  @override
  String? get cachedToken => _token;

  String? _token;

  @override
  Future<AuthSession> login({required String email, required String password}) async {
    final data = await api.post('/api/v1/auth/login', {
      'email': email.trim().toLowerCase(),
      'password': password,
    });
    final session = AuthSession.fromJson(data);
    _token = session.token;
    await storage.writeToken(session.token);
    await storage.writeCachedUser(session.user.toJson());
    return session;
  }

  @override
  Future<AuthSession?> restoreSession() async {
    final token = await storage.readToken();
    if (token == null || token.isEmpty) return null;
    _token = token;
    try {
      final data = await api.get('/api/v1/auth/me');
      final user = UserAccount.fromJson(data['user'] as Map<String, dynamic>);
      await storage.writeCachedUser(user.toJson());
      return AuthSession(token: token, expiresAt: 0, user: user);
    } on OfflineFailure {
      // Offline: allow read-only cached profile; server action still rejects offline.
      final cached = await storage.readCachedUser();
      if (cached == null) rethrow;
      return AuthSession(
        token: token,
        expiresAt: 0,
        user: UserAccount.fromJson(cached),
      );
    } on AuthFailure {
      await clearLocal();
      return null;
    }
  }

  @override
  Future<void> logout() async {
    try {
      if (_token != null) {
        await api.post('/api/v1/auth/logout', <String, dynamic>{});
      }
    } on OfflineFailure {
      // Always clear local session even when offline.
    } finally {
      await clearLocal();
    }
  }

  @override
  Future<UserAccount> fetchCurrentUser() async {
    final data = await api.get('/api/v1/auth/me');
    final user = UserAccount.fromJson(data['user'] as Map<String, dynamic>);
    await storage.writeCachedUser(user.toJson());
    return user;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await api.post('/api/v1/auth/password/change', {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
    });
    await clearLocal();
  }

  Future<void> clearLocal() async {
    _token = null;
    await storage.clear();
  }
}

class RemoteSettingsRepository implements SettingsRepository {
  RemoteSettingsRepository(this._storage);

  final SettingsStorage _storage;

  @override
  Future<AppSettings> load() async {
    return AppSettings(
      themeMode: await _storage.loadThemeMode(),
      offlineCacheEnabled: await _storage.loadOfflineCache(),
    );
  }

  @override
  Future<void> save(AppSettings settings) async {
    await _storage.saveThemeMode(settings.themeMode);
    await _storage.saveOfflineCache(settings.offlineCacheEnabled);
  }
}

class RemoteMetaRepository implements MetaRepository {
  RemoteMetaRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Department>> departments() async {
    final data = await _api.get('/api/v1/meta');
    final list = (data['departments'] as List<dynamic>? ?? const <dynamic>[])
        .cast<Map<String, dynamic>>();
    return list.map(Department.fromJson).toList(growable: false);
  }
}
