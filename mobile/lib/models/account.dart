// lib/models/account.dart
// Used by the Admin when creating accounts and resetting passwords.

import 'json_helpers.dart';

// What the Admin fills in on the "Create Account" form.
class NewAccountRequest {
  final String fullName;
  final String role; // 'teacher' or 'vp'
  final String contactEmail; // staff contact email
  final int? classTeacherOfClassId; // optional: make them Class Teacher
  final List<SubjectClassPair> assignments; // e.g. Mathematics -> Class 8 - A

  const NewAccountRequest({
    required this.fullName,
    required this.role,
    required this.contactEmail,
    this.classTeacherOfClassId,
    this.assignments = const [],
  });

  // The JSON body sent to POST /api/auth/register (AddUserDto)
  Map<String, dynamic> toJson() => {
        'fullName': fullName,
        'role': role,
        'contactEmail': contactEmail,
        'classTeacherOfClassId': classTeacherOfClassId,
        'assignments': [for (final a in assignments) a.toJson()],
      };
}

// One subject in one class that a teacher teaches, e.g. Mathematics -> Class 8 - A.
class SubjectClassPair {
  final int subjectId;
  final int classId;

  const SubjectClassPair(this.subjectId, this.classId);

  Map<String, dynamic> toJson() => {'subjectId': subjectId, 'classId': classId};

  @override
  bool operator ==(Object other) =>
      other is SubjectClassPair && other.subjectId == subjectId && other.classId == classId;

  @override
  int get hashCode => Object.hash(subjectId, classId);
}

// What the Admin sends to edit a Teacher / VP (PUT /api/users/{id}). The Login ID never changes.
class EditUserRequest {
  final String fullName;
  final String contactEmail;
  final int? classTeacherOfClassId; // null = not a Class Teacher
  final List<SubjectClassPair> assignments; // the COMPLETE list after saving

  const EditUserRequest({
    required this.fullName,
    required this.contactEmail,
    this.classTeacherOfClassId,
    this.assignments = const [],
  });

  Map<String, dynamic> toJson() => {
        'fullName': fullName,
        'contactEmail': contactEmail,
        'classTeacherOfClassId': classTeacherOfClassId,
        'assignments': [for (final a in assignments) a.toJson()],
      };
}

// What the server gives back: shown ONCE to the Admin to share.
class Credentials {
  final String fullName;
  final String loginId;
  final String temporaryPassword;
  final String? contactEmail;

  const Credentials({
    required this.fullName,
    required this.loginId,
    required this.temporaryPassword,
    this.contactEmail,
  });

  // From the API's CredentialsDto
  factory Credentials.fromJson(Map<String, dynamic> json) => Credentials(
        fullName: json['fullName'],
        loginId: json['loginId'],
        temporaryPassword: json['temporaryPassword'],
        contactEmail: json['contactEmail'],
      );
}

// Pending password reset request shown to the Admin (GET /api/auth/password-reset-requests).
class PasswordResetRequestItem {
  final int id;
  final int userId;
  final String fullName;
  final String loginId;
  final String role; // 'teacher' or 'vp'
  final String? classTeacherOfClassName;
  final String? contactEmail;
  final DateTime requestedAt;
  final String status;

  const PasswordResetRequestItem({
    required this.id,
    required this.userId,
    required this.fullName,
    required this.loginId,
    required this.role,
    this.classTeacherOfClassName,
    this.contactEmail,
    required this.requestedAt,
    this.status = 'pending',
  });

  String get roleLabel {
    if (role == 'vp') return 'Principal / VP';
    if (classTeacherOfClassName != null) {
      return 'Class Teacher • $classTeacherOfClassName';
    }
    return 'Teacher';
  }

  factory PasswordResetRequestItem.fromJson(Map<String, dynamic> json) =>
      PasswordResetRequestItem(
        id: json['id'] as int,
        userId: json['userId'] as int,
        fullName: json['fullName'] as String,
        loginId: json['loginId'] as String,
        role: json['role'] as String,
        classTeacherOfClassName: json['classTeacherOfClassName'] as String?,
        contactEmail: json['contactEmail'] as String?,
        requestedAt: dateFromJson(json['requestedAt']) ?? DateTime.now(),
        status: (json['status'] as String?) ?? 'pending',
      );
}
