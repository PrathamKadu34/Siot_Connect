import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/errors/failures.dart';
import '../domain/entities/user_account.dart';
import '../domain/repositories/repositories.dart';

enum AuthStatus { initial, restoring, authenticated, unauthenticated, failure }

class AuthState {
  const AuthState({
    this.status = AuthStatus.initial,
    this.user,
    this.message,
    this.isOfflineRestored = false,
  });

  final AuthStatus status;
  final UserAccount? user;
  final String? message;
  final bool isOfflineRestored;

  bool get isAuthenticated =>
      status == AuthStatus.authenticated && user != null && user!.isActive;
}

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._repo) : super(const AuthState(status: AuthStatus.restoring));

  final AuthRepository _repo;

  Future<void> restore() async {
    state = const AuthState(status: AuthStatus.restoring);
    try {
      final session = await _repo.restoreSession();
      if (session == null || !session.user.isActive) {
        state = const AuthState(status: AuthStatus.unauthenticated);
      } else {
        state = AuthState(
          status: AuthStatus.authenticated,
          user: session.user,
          isOfflineRestored: session.expiresAt == 0,
        );
      }
    } on OfflineFailure {
      state = const AuthState(
        status: AuthStatus.unauthenticated,
        message: 'Offline and no cached session found.',
      );
    } on Failure catch (e) {
      state = AuthState(status: AuthStatus.failure, message: e.message);
    }
  }

  Future<bool> login({required String email, required String password}) async {
    state = const AuthState(status: AuthStatus.restoring);
    try {
      final session = await _repo.login(email: email, password: password);
      if (!session.user.isActive) {
        state = AuthState(
          status: AuthStatus.unauthenticated,
          message: 'Account pending approval or inactive. Contact your HOD/Principal.',
        );
        return false;
      }
      state = AuthState(status: AuthStatus.authenticated, user: session.user);
      return true;
    } on Failure catch (e) {
      state = AuthState(status: AuthStatus.failure, message: e.message);
      return false;
    }
  }

  Future<void> logout() async {
    await _repo.logout();
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  Future<void> refreshUser() async {
    try {
      final user = await _repo.fetchCurrentUser();
      state = AuthState(status: AuthStatus.authenticated, user: user);
    } on Failure catch (e) {
      state = AuthState(status: AuthStatus.failure, message: e.message, user: state.user);
    }
  }
}
