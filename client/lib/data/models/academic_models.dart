/// Typed models for academic structure and attendance (Phase 3 & 4).

class AcademicYearModel {
  const AcademicYearModel({required this.id, required this.label, required this.isActive});
  final String id;
  final String label;
  final bool isActive;
  factory AcademicYearModel.fromJson(Map<String, dynamic> j) => AcademicYearModel(
        id: j['id'] as String,
        label: j['label'] as String,
        isActive: (j['isActive'] ?? j['is_active'] ?? false) as bool,
      );
}

class SemesterModel {
  const SemesterModel({required this.id, required this.academicYearId, required this.number});
  final String id;
  final String academicYearId;
  final int number;
  factory SemesterModel.fromJson(Map<String, dynamic> j) => SemesterModel(
        id: j['id'] as String,
        academicYearId: (j['academicYearId'] ?? j['academic_year_id']) as String,
        number: (j['number'] as num).toInt(),
      );
}

class ClassModel {
  const ClassModel({
    required this.id,
    required this.departmentId,
    required this.semesterId,
    required this.name,
  });
  final String id;
  final String departmentId;
  final String semesterId;
  final String name;
  factory ClassModel.fromJson(Map<String, dynamic> j) => ClassModel(
        id: j['id'] as String,
        departmentId: j['departmentId'] as String,
        semesterId: j['semesterId'] as String,
        name: j['name'] as String,
      );
}

class SubjectModel {
  const SubjectModel({
    required this.id,
    required this.departmentId,
    required this.semesterId,
    required this.code,
    required this.name,
  });
  final String id;
  final String departmentId;
  final String semesterId;
  final String code;
  final String name;
  factory SubjectModel.fromJson(Map<String, dynamic> j) => SubjectModel(
        id: j['id'] as String,
        departmentId: j['departmentId'] as String,
        semesterId: j['semesterId'] as String,
        code: j['code'] as String,
        name: j['name'] as String,
      );
}

class TimetableEntryModel {
  const TimetableEntryModel({
    required this.id,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.subjectName,
    this.room,
    this.staffName,
    this.departmentId,
  });
  final String id;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final String subjectName;
  final String? room;
  final String? staffName;
  final String? departmentId;
  factory TimetableEntryModel.fromJson(Map<String, dynamic> j) => TimetableEntryModel(
        id: j['id'] as String,
        dayOfWeek: (j['dayOfWeek'] as num).toInt(),
        startTime: j['startTime'] as String,
        endTime: j['endTime'] as String,
        subjectName: (j['subjectName'] ?? 'Subject') as String,
        room: j['room'] as String?,
        staffName: j['staffName'] as String?,
        departmentId: j['departmentId'] as String?,
      );
}

class AttendanceSessionModel {
  const AttendanceSessionModel({
    required this.id,
    required this.departmentId,
    required this.subjectId,
    required this.classId,
    required this.sessionDate,
    required this.startsAt,
    required this.expiresAt,
    required this.status,
    required this.validitySeconds,
    this.subjectName,
    this.className,
    this.qrToken,
    this.presentCount = 0,
    this.totalEligible = 0,
  });
  final String id;
  final String departmentId;
  final String subjectId;
  final String classId;
  final String sessionDate;
  final String startsAt;
  final String expiresAt;
  final String status;
  final int validitySeconds;
  final String? subjectName;
  final String? className;
  final String? qrToken;
  final int presentCount;
  final int totalEligible;
  factory AttendanceSessionModel.fromJson(Map<String, dynamic> j) => AttendanceSessionModel(
        id: j['id'] as String,
        departmentId: j['departmentId'] as String,
        subjectId: j['subjectId'] as String,
        classId: j['classId'] as String,
        sessionDate: j['sessionDate'] as String,
        startsAt: j['startsAt'] as String,
        expiresAt: j['expiresAt'] as String,
        status: j['status'] as String,
        validitySeconds: (j['validitySeconds'] as num?)?.toInt() ?? 60,
        subjectName: j['subjectName'] as String?,
        className: j['className'] as String?,
        qrToken: j['qrToken'] as String?,
        presentCount: (j['presentCount'] as num?)?.toInt() ?? 0,
        totalEligible: (j['totalEligible'] as num?)?.toInt() ?? 0,
      );
}

class AttendanceRecordModel {
  const AttendanceRecordModel({
    required this.id,
    required this.sessionId,
    required this.studentUserId,
    required this.status,
    required this.markedAt,
    this.studentName,
    this.subjectName,
    this.date,
    this.percentage,
  });
  final String id;
  final String sessionId;
  final String studentUserId;
  final String status;
  final String markedAt;
  final String? studentName;
  final String? subjectName;
  final String? date;
  final double? percentage;
  factory AttendanceRecordModel.fromJson(Map<String, dynamic> j) => AttendanceRecordModel(
        id: j['id'] as String,
        sessionId: j['sessionId'] as String,
        studentUserId: j['studentUserId'] as String,
        status: j['status'] as String,
        markedAt: j['markedAt'] as String,
        studentName: j['studentName'] as String?,
        subjectName: j['subjectName'] as String?,
        date: j['date'] as String?,
        percentage: (j['percentage'] as num?)?.toDouble(),
      );
}
