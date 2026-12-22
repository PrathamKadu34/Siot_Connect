import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:siot_connect/domain/entities/role.dart';
import 'package:siot_connect/domain/permissions/permission_matrix.dart';

void main() {
  test('generated Dart permission matrix matches canonical shared/permissions.json',
      () async {
    final file = File('assets/shared/permissions.json');
    final spec = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final roles = spec['roles'] as Map<String, dynamic>;

    for (final entry in roles.entries) {
      final role = AppRole.fromApi(entry.key);
      final expected = (entry.value as Map<String, dynamic>)['permissions'] as List<dynamic>;
      expect(PermissionMatrix.permissions[role], unorderedEquals(expected));
    }
  });

  test('admin-only permissions are denied to all other roles', () {
    const adminOnly = [
      'institution.settings.manage',
      'institution.audit.view',
      'institution.permissions.manage',
      'users.approve.hod',
      'users.suspend',
      'attendance.correct',
    ];
    for (final permission in adminOnly) {
      expect(PermissionMatrix.can(AppRole.admin, permission), isTrue, reason: permission);
      for (final role in [AppRole.hod, AppRole.staff, AppRole.student]) {
        expect(PermissionMatrix.can(role, permission), isFalse,
            reason: '$role must not have $permission');
      }
    }
  });

  test('student cannot generate QR or approve anyone', () {
    expect(PermissionMatrix.can(AppRole.student, 'attendance.qr.scan'), isTrue);
    expect(PermissionMatrix.can(AppRole.student, 'attendance.qr.generate'), isFalse);
    expect(PermissionMatrix.can(AppRole.student, 'users.approve.student'), isFalse);
    expect(PermissionMatrix.can(AppRole.student, 'complaints.submit'), isTrue);
  });

  test('scope levels match the isolation model', () {
    expect(PermissionMatrix.scopeOf(AppRole.admin), 'global');
    expect(PermissionMatrix.scopeOf(AppRole.hod), 'department');
    expect(PermissionMatrix.scopeOf(AppRole.staff), 'assigned');
    expect(PermissionMatrix.scopeOf(AppRole.student), 'self');
  });
}
