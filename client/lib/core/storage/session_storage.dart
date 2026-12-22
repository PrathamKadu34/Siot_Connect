import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction over secure token + cached profile storage (testable, swappable).
abstract class SessionStorage {
  Future<String?> readToken();
  Future<void> writeToken(String token);
  Future<Map<String, dynamic>?> readCachedUser();
  Future<void> writeCachedUser(Map<String, dynamic> user);
  Future<void> clear();
}

class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(
          aOptions: AndroidOptions(encryptedSharedPreferences: true),
        );

  final FlutterSecureStorage _storage;
  static const _tokenKey = 'siot_access_token';
  static const _userKey = 'siot_cached_user';

  @override
  Future<String?> readToken() => _storage.read(key: _tokenKey);

  @override
  Future<void> writeToken(String token) => _storage.write(key: _tokenKey, value: token);

  @override
  Future<Map<String, dynamic>?> readCachedUser() async {
    final raw = await _storage.read(key: _userKey);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeCachedUser(Map<String, dynamic> user) =>
      _storage.write(key: _userKey, value: jsonEncode(user));

  @override
  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
  }
}

/// In-memory implementation for unit/widget tests (no platform channels).
class InMemorySessionStorage implements SessionStorage {
  String? token;
  Map<String, dynamic>? cachedUser;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeToken(String value) async => token = value;

  @override
  Future<Map<String, dynamic>?> readCachedUser() async => cachedUser;

  @override
  Future<void> writeCachedUser(Map<String, dynamic> user) async => cachedUser = user;

  @override
  Future<void> clear() async {
    token = null;
    cachedUser = null;
  }
}
