/// Four institutional roles, mirrored from shared/permissions.json.
enum AppRole {
  admin('admin', 'Principal / Admin'),
  hod('hod', 'Head of Department'),
  staff('staff', 'Faculty / Staff'),
  student('student', 'Student');

  const AppRole(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static AppRole fromApi(String? value) {
    for (final role in AppRole.values) {
      if (role.apiValue == value) return role;
    }
    throw ArgumentError('Unknown role: $value');
  }
}
