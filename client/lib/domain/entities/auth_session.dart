import 'user_account.dart';

class AuthSession {
  const AuthSession({required this.token, required this.expiresAt, required this.user});

  final String token;
  final int expiresAt;
  final UserAccount user;

  DateTime get expiresAtUtc =>
      DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000, isUtc: true);

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      token: json['token'] as String,
      expiresAt: (json['expires_at'] ?? json['expiresAt']) as int,
      user: UserAccount.fromJson(json['user'] as Map<String, dynamic>),
    );
  }
}
