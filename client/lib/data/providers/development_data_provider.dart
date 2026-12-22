import '../../core/errors/failures.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/user_account.dart';
import '../../domain/repositories/repositories.dart';

/// Development data provider used for local UI/widget testing.
/// Contains NO hardcoded accounts or passwords: test/dev accounts and their
/// verification callback are injected by the caller (e.g. test harness).
class DevelopmentDataProvider implements AuthRepository {
  DevelopmentDataProvider({
    Map<String, UserAccount> accounts = const {},
    bool Function(String email, String password)? passwordVerifier,
    SessionStorageCache? cache,
  })  : _accounts = Map<String, UserAccount>.from(accounts),
        _passwordVerifier = passwordVerifier,
        _cache = cache ?? SessionStorageCache();

  final Map<String, UserAccount> _accounts;
  final bool Function(String email, String password)? _passwordVerifier;
  final SessionStorageCache _cache;

  @override
  String? get cachedToken => _cache.token;

  @override
  Future<AuthSession> login({required String email, required String password}) async {
    final normalized = email.trim().toLowerCase();
    final user = _accounts[normalized];
    final valid = user != null &&
        user.isActive &&
        (_passwordVerifier?.call(normalized, password) ?? false);
    if (!valid) throw const AuthFailure('Invalid email or password', code: 'INVALID_CREDENTIALS');

    final token = 'dev-session-${user.id}';
    await _cache.write(token, user);
    return AuthSession(
      token: token,
      expiresAt: DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch ~/ 1000,
      user: user,
    );
  }

  @override
  Future<AuthSession?> restoreSession() async {
    final user = _cache.user;
    if (user == null || _cache.token == null) return null;
    return AuthSession(token: _cache.token!, expiresAt: 0, user: user);
  }

  @override
  Future<void> logout() async => _cache.clear();

  @override
  Future<UserAccount> fetchCurrentUser() async {
    final user = _cache.user;
    if (user == null) throw const AuthFailure('Not signed in');
    return user;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    // Local dev provider does not persist credentials; delegate to the server
    // in production. A real password change must always go through the API.
    throw const OfflineFailure('Password change requires the server');
  }
}

/// Minimal in-memory session cache for the development provider (testable).
class SessionStorageCache {
  String? token;
  UserAccount? user;

  Future<void> write(String token, UserAccount user) async {
    this.token = token;
    this.user = user;
  }

  Future<void> clear() async {
    token = null;
    user = null;
  }
}
