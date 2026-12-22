/// Institutional department (reference data from shared/departments.json).
class Department {
  const Department({required this.code, required this.name});

  final String code;
  final String name;

  factory Department.fromJson(Map<String, dynamic> json) {
    return Department(
      code: json['code'] as String,
      name: json['name'] as String,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Department && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => '$code — $name';

  static const List<Department> all = [
    Department(code: 'IT', name: 'Information Technology'),
    Department(code: 'CS', name: 'Computer Science'),
    Department(code: 'CE', name: 'Civil Engineering'),
    Department(code: 'ME', name: 'Mechanical Engineering'),
    Department(code: 'AE', name: 'Automobile Engineering'),
  ];
}
