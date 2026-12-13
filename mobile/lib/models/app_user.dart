// lib/models/app_user.dart
// A person who can log in: Admin, Teacher or Principal/VP.

// One active teaching duty (subject in a class) returned for teachers in GET /api/users.
class TeacherDuty {
  final int classId;
  final String className;
  final int subjectId;
  final String subjectName;

  const TeacherDuty({
    required this.classId,
    required this.className,
    required this.subjectId,
    required this.subjectName,
  });

  factory TeacherDuty.fromJson(Map<String, dynamic> json) => TeacherDuty(
        classId: json['classId'],
        className: json['className'],
        subjectId: json['subjectId'],
        subjectName: json['subjectName'],
      );
}

class AppUser {
  final int id;
  final String fullName;
  final String loginId; // fixed forever, e.g. sania@school.com
  final String role; // 'admin', 'teacher' or 'vp'
  final String? contactEmail; // real Gmail used to share credentials
  final bool mustChangePassword; // true after account creation / password reset

  // Only for teachers who are also a Class Teacher
  final int? classTeacherOfClassId;
  final String? classTeacherOfClassName;

  // Active subject + class duties (populated in Admin GET /api/users)
  final List<TeacherDuty> teachingDuties;

  const AppUser({
    required this.id,
    required this.fullName,
    required this.loginId,
    required this.role,
    this.contactEmail,
    this.mustChangePassword = false,
    this.classTeacherOfClassId,
    this.classTeacherOfClassName,
    this.teachingDuties = const [],
  });

  // Builds a user from the API's JSON (UserDto)
  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'],
        fullName: json['fullName'],
        loginId: json['loginId'],
        role: json['role'],
        contactEmail: json['contactEmail'],
        mustChangePassword: json['mustChangePassword'] ?? false,
        classTeacherOfClassId: json['classTeacherOfClassId'],
        classTeacherOfClassName: json['classTeacherOfClassName'],
        teachingDuties: (json['teachingDuties'] as List?)
                ?.map((e) => TeacherDuty.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );

  bool get isAdmin => role == 'admin';
  bool get isTeacher => role == 'teacher';
  bool get isVp => role == 'vp';
  bool get isClassTeacher => classTeacherOfClassId != null;

  // Nice label for the UI
  String get roleLabel {
    if (isAdmin) return 'Admin';
    if (isVp) return 'Principal / VP';
    return isClassTeacher ? 'Teacher • Class Teacher' : 'Teacher';
  }
}
