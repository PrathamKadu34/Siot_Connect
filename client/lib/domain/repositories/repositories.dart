import '../entities/app_settings.dart';
import '../entities/auth_session.dart';
import '../entities/department.dart';
import '../entities/user_account.dart';

/// Abstract auth contract. UI depends on this, never on a concrete data source.
abstract class AuthRepository {
  Future<AuthSession> login({required String email, required String password});
  Future<AuthSession?> restoreSession();
  Future<void> logout();
  Future<UserAccount> fetchCurrentUser();
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });
  String? get cachedToken;
}

abstract class SettingsRepository {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

abstract class MetaRepository {
  Future<List<Department>> departments();
}
