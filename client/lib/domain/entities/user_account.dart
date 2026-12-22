import 'role.dart';

/// Authenticated account view returned by GET /api/v1/auth/me (never contains a password).
class UserAccount {
  const UserAccount({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    this.departmentId,
    required this.status,
    this.tokenVersion = 1,
    this.createdAt,
  });

  final String id;
  final String email;
  final String fullName;
  final AppRole role;
  final String? departmentId;
  final String status;
  final int tokenVersion;
  final String? createdAt;

  bool get isActive => status == 'active';

  String get departmentLabel {
    if (departmentId == null) return 'Institution-wide';
    return departmentId!;
  }

  factory UserAccount.fromJson(Map<String, dynamic> json) {
    return UserAccount(
      id: json['id'] as String,
      email: json['email'] as String,
      fullName: json['full_name'] as String? ?? json['fullName'] as String? ?? '',
      role: AppRole.fromApi(json['role'] as String),
      departmentId: json['department_id'] as String? ?? json['departmentId'] as String?,
      status: json['status'] as String? ?? 'pending',
      tokenVersion: (json['token_version'] ?? json['tokenVersion'] ?? 1) as int,
      createdAt: json['created_at'] as String? ?? json['createdAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'full_name': fullName,
        'role': role.apiValue,
        'department_id': departmentId,
        'status': status,
        'token_version': tokenVersion,
        'created_at': createdAt,
      };

  UserAccount copyWith({
    String? id,
    String? email,
    String? fullName,
    AppRole? role,
    String? departmentId,
    bool clearDepartment = false,
    String? status,
    int? tokenVersion,
  }) {
    return UserAccount(
      id: id ?? this.id,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      role: role ?? this.role,
      departmentId: clearDepartment ? null : (departmentId ?? this.departmentId),
      status: status ?? this.status,
      tokenVersion: tokenVersion ?? this.tokenVersion,
      createdAt: createdAt,
    );
  }
}
