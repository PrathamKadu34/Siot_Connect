/// Typed models for campus services (Phases 2, 5, 6).

class ApprovalRequestModel {
  const ApprovalRequestModel({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    required this.departmentId,
    required this.status,
    this.enrollmentNumber,
    this.rejectionReason,
    this.createdAt,
  });
  final String id;
  final String fullName;
  final String email;
  final String role;
  final String departmentId;
  final String status;
  final String? enrollmentNumber;
  final String? rejectionReason;
  final String? createdAt;
  factory ApprovalRequestModel.fromJson(Map<String, dynamic> j) => ApprovalRequestModel(
        id: j['id'] as String,
        fullName: j['fullName'] as String,
        email: j['email'] as String,
        role: j['role'] as String,
        departmentId: (j['departmentId'] ?? '—') as String,
        status: j['status'] as String,
        enrollmentNumber: j['enrollmentNumber'] as String?,
        rejectionReason: j['rejectionReason'] as String?,
        createdAt: j['createdAt'] as String?,
      );
}

class NoticeModel {
  const NoticeModel({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    required this.publishedAt,
    this.departmentId,
    this.pinned = false,
    this.expiresAt,
    this.attachments = const [],
  });
  final String id;
  final String title;
  final String body;
  final String category;
  final String publishedAt;
  final String? departmentId;
  final bool pinned;
  final String? expiresAt;
  final List<Map<String, dynamic>> attachments;
  factory NoticeModel.fromJson(Map<String, dynamic> j) => NoticeModel(
        id: j['id'] as String,
        title: j['title'] as String,
        body: j['body'] as String,
        category: j['category'] as String,
        publishedAt: j['publishedAt'] as String,
        departmentId: j['departmentId'] as String?,
        pinned: (j['pinned'] ?? false) as bool,
        expiresAt: j['expiresAt'] as String?,
        attachments: ((j['attachments'] as List<dynamic>?) ?? const <dynamic>[])
            .cast<Map<String, dynamic>>(),
      );
}

class AssignmentModel {
  const AssignmentModel({
    required this.id,
    required this.title,
    required this.description,
    required this.subjectId,
    required this.classId,
    required this.dueAt,
    this.submissionEnabled = true,
    this.status,
    this.marks,
    this.feedback,
  });
  final String id;
  final String title;
  final String description;
  final String subjectId;
  final String classId;
  final String dueAt;
  final bool submissionEnabled;
  final String? status;
  final double? marks;
  final String? feedback;
  factory AssignmentModel.fromJson(Map<String, dynamic> j) => AssignmentModel(
        id: j['id'] as String,
        title: j['title'] as String,
        description: j['description'] as String,
        subjectId: j['subjectId'] as String,
        classId: j['classId'] as String,
        dueAt: j['dueAt'] as String,
        submissionEnabled: (j['submissionEnabled'] ?? true) as bool,
        status: j['status'] as String?,
        marks: (j['marks'] as num?)?.toDouble(),
        feedback: j['feedback'] as String?,
      );
}

class StudyMaterialModel {
  const StudyMaterialModel({
    required this.id,
    required this.title,
    required this.type,
    required this.urlOrPath,
    this.departmentId,
    this.subjectId,
    this.semesterId,
    this.licenseNote,
    this.bookmarked = false,
  });
  final String id;
  final String title;
  final String type;
  final String urlOrPath;
  final String? departmentId;
  final String? subjectId;
  final String? semesterId;
  final String? licenseNote;
  final bool bookmarked;
  factory StudyMaterialModel.fromJson(Map<String, dynamic> j) => StudyMaterialModel(
        id: j['id'] as String,
        title: j['title'] as String,
        type: j['type'] as String,
        urlOrPath: j['urlOrPath'] as String,
        departmentId: j['departmentId'] as String?,
        subjectId: j['subjectId'] as String?,
        semesterId: j['semesterId'] as String?,
        licenseNote: j['licenseNote'] as String?,
        bookmarked: (j['bookmarked'] ?? false) as bool,
      );
}

class CampusLocationModel {
  const CampusLocationModel({
    required this.id,
    required this.building,
    required this.roomNumber,
    required this.facilityType,
    required this.floor,
    this.departmentId,
    this.description = '',
    this.approvalStatus = 'approved',
  });
  final String id;
  final String building;
  final String roomNumber;
  final String facilityType;
  final int floor;
  final String? departmentId;
  final String description;
  final String approvalStatus;
  factory CampusLocationModel.fromJson(Map<String, dynamic> j) => CampusLocationModel(
        id: j['id'] as String,
        building: j['building'] as String,
        roomNumber: j['roomNumber'] as String,
        facilityType: j['facilityType'] as String,
        floor: (j['floor'] as num?)?.toInt() ?? 0,
        departmentId: j['departmentId'] as String?,
        description: (j['description'] ?? '') as String,
        approvalStatus: (j['approvalStatus'] ?? 'approved') as String,
      );
}

class ComplaintModel {
  const ComplaintModel({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    required this.status,
    required this.createdAt,
    this.departmentId,
    this.location,
    this.resolutionNote,
    this.isAnonymous = false,
  });
  final String id;
  final String title;
  final String description;
  final String category;
  final String status;
  final String createdAt;
  final String? departmentId;
  final String? location;
  final String? resolutionNote;
  final bool isAnonymous;
  factory ComplaintModel.fromJson(Map<String, dynamic> j) => ComplaintModel(
        id: j['id'] as String,
        title: j['title'] as String,
        description: j['description'] as String,
        category: j['category'] as String,
        status: j['status'] as String,
        createdAt: j['createdAt'] as String,
        departmentId: j['departmentId'] as String?,
        location: j['location'] as String?,
        resolutionNote: j['resolutionNote'] as String?,
        isAnonymous: (j['isAnonymous'] ?? false) as bool,
      );
}

class AppNotificationModel {
  const AppNotificationModel({
    required this.id,
    required this.title,
    required this.body,
    required this.eventType,
    required this.createdAt,
    this.readAt,
  });
  final String id;
  final String title;
  final String body;
  final String eventType;
  final String createdAt;
  final String? readAt;
  bool get isRead => readAt != null;
  factory AppNotificationModel.fromJson(Map<String, dynamic> j) => AppNotificationModel(
        id: j['id'] as String,
        title: j['title'] as String,
        body: j['body'] as String,
        eventType: j['eventType'] as String,
        createdAt: j['createdAt'] as String,
        readAt: j['readAt'] as String?,
      );
}

class CertificateModel {
  const CertificateModel({
    required this.id,
    required this.title,
    required this.issuingAuthority,
    required this.issuedAt,
    required this.verificationCode,
    this.studentName,
    this.documentName,
  });
  final String id;
  final String title;
  final String issuingAuthority;
  final String issuedAt;
  final String verificationCode;
  final String? studentName;
  final String? documentName;
  factory CertificateModel.fromJson(Map<String, dynamic> j) => CertificateModel(
        id: j['id'] as String,
        title: j['title'] as String,
        issuingAuthority: j['issuingAuthority'] as String,
        issuedAt: j['issuedAt'] as String,
        verificationCode: j['verificationCode'] as String,
        studentName: j['studentName'] as String?,
        documentName: j['documentName'] as String?,
      );
}
