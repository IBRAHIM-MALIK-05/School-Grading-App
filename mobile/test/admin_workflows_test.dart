// test/admin_workflows_test.dart
// Focused regression tests for Admin dashboard UI flows (fake DataService):
//  - Teacher subject assignment (stale Class Teacher reconciliation, picker cancel,
//    inline Step 2 guidance, narrow-viewport safety, null picker selection)
//  - Teacher duties display & actionable delete blocker -> Go to Classes tab
//  - Subject delete availability matching API deleteBlocker rule
//  - Admin student deletion wording (permanent mark removal) & published lock
//  - Cross-tab refresh when switching Admin sections

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/models/account.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/archived_result.dart';
import 'package:school_grading_app/models/school_class.dart';
import 'package:school_grading_app/models/student.dart';
import 'package:school_grading_app/screens/admin/admin_home_screen.dart';
import 'package:school_grading_app/screens/admin/class_editor_screen.dart';
import 'package:school_grading_app/screens/admin/create_account_screen.dart';
import 'package:school_grading_app/screens/admin/previous_results_screen.dart';
import 'package:school_grading_app/screens/shared/manage_students_screen.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/services/notification_center.dart';
import 'package:school_grading_app/widgets/search_picker.dart';

class _FakeAdminService implements DataService {
  AppUser? me = const AppUser(
    id: 1,
    fullName: 'System Admin',
    loginId: 'admin@school.com',
    role: 'admin',
  );

  List<AppUser> users = [
    const AppUser(id: 1, fullName: 'System Admin', loginId: 'admin@school.com', role: 'admin'),
    const AppUser(
      id: 5,
      fullName: 'Teacher Maryam',
      loginId: 'maryam@school.com',
      role: 'teacher',
      classTeacherOfClassId: 3,
      classTeacherOfClassName: 'Class 9 - A',
      teachingDuties: [
        TeacherDuty(classId: 3, className: 'Class 9 - A', subjectId: 2, subjectName: 'Mathematics'),
      ],
    ),
    const AppUser(
      id: 7,
      fullName: 'Teacher Idle',
      loginId: 'idle@school.com',
      role: 'teacher',
    ),
  ];

  List<SchoolClass> classes = const [
    SchoolClass(
      id: 3,
      gradeName: 'Class 9',
      section: 'A',
      classTeacherId: 5,
      classTeacherName: 'Teacher Maryam',
      studentCount: 1,
      isPublished: false,
      subjects: [
        ClassSubject(
          assignmentId: 12,
          subjectId: 2,
          subjectName: 'Mathematics',
          maxMarks: 100,
          teacherId: 5,
          teacherName: 'Teacher Maryam',
          isSubmitted: true,
        ),
      ],
    ),
  ];

  List<SubjectInfo> subjects = const [
    SubjectInfo(
      id: 2,
      name: 'Mathematics',
      maxMarks: 100,
      classCount: 1,
      deleteBlocker: 'Mathematics is taught in 1 class(es). Remove it from those classes first.',
    ),
    SubjectInfo(
      id: 3,
      name: 'Physics',
      maxMarks: 60,
      classCount: 0,
      deleteBlocker: null,
    ),
    SubjectInfo(
      id: 4,
      name: 'History',
      maxMarks: 50,
      classCount: 0,
      deleteBlocker: 'History is still used by a deleted class (kept so it can be restored), so it cannot be deleted.',
    ),
  ];

  bool classPublished = false;
  EditUserRequest? lastUserEdit;
  ClassTeachersRequest? lastClassEdit;
  (int studentId, String fullName, String rollNo)? lastStudentEdit;
  Object? updateStudentError;
  List<Student> classStudents = [
    const Student(id: 11, fullName: 'Saad', rollNo: '01', classId: 3),
    const Student(id: 12, fullName: 'Zara', rollNo: '02', classId: 3),
  ];
  int registerCalls = 0;
  int getUsersCount = 0;
  int getOverviewCount = 0;
  int getSubjectsCount = 0;
  int? deletedUserId;
  int? deletedSubjectId;
  int? deletedStudentId;
  int? deletedClassId;
  int deleteUserCalls = 0;
  int deleteClassCalls = 0;
  int deleteSubjectCalls = 0;
  int resetPasswordCalls = 0;
  int? lastResetUserId;
  bool? lastResetVerified;
  Completer<String>? pendingDeleteUser;
  Completer<String>? pendingDeleteClass;
  Completer<String>? pendingDeleteSubject;
  Object? deleteUserError;
  Object? deleteClassError;
  Object? deleteSubjectError;

  @override
  AppUser? get currentUser => me;

  @override
  Future<List<AppUser>> getUsers() async {
    getUsersCount++;
    return users;
  }

  @override
  Future<List<PasswordResetRequestItem>> getPasswordResetRequests() async => const [];

  @override
  Future<SchoolOverview> getOverview() async {
    getOverviewCount++;
    return SchoolOverview(
      sections: classes.length,
      students: 1,
      teachers: 2,
      cardsReady: 0,
      pendingSubjects: 0,
      classes: classes,
    );
  }

  @override
  Future<Credentials> register(NewAccountRequest request) async {
    registerCalls++;
    return Credentials(
      fullName: request.fullName,
      loginId: 'new@school.com',
      temporaryPassword: 'temp-password',
      contactEmail: request.contactEmail,
    );
  }

  @override
  Future<List<SubjectInfo>> getSubjects() async {
    getSubjectsCount++;
    return subjects;
  }

  @override
  Future<AppUser> updateUser(int userId, EditUserRequest request) async {
    lastUserEdit = request;
    return users.firstWhere((u) => u.id == userId);
  }

  @override
  Future<SchoolClass> editClass(
      int classId, String gradeName, String section, ClassTeachersRequest teachers) async {
    lastClassEdit = teachers;
    final idx = classes.indexWhere((c) => c.id == classId);
    final old = classes[idx];
    final ct = teachers.classTeacherId == null
        ? null
        : users.where((u) => u.id == teachers.classTeacherId).firstOrNull;
    final newSubjects = <ClassSubject>[];
    for (final entry in teachers.subjectTeachers.entries) {
      if (entry.value == null) continue;
      final subj = subjects.firstWhere((s) => s.id == entry.key);
      final t = users.firstWhere((u) => u.id == entry.value);
      newSubjects.add(ClassSubject(
        assignmentId: 99,
        subjectId: subj.id,
        subjectName: subj.name,
        maxMarks: teachers.subjectMaxMarks[entry.key] ?? subj.maxMarks,
        teacherId: t.id,
        teacherName: t.fullName,
        isSubmitted: true,
      ));
    }
    final updated = SchoolClass(
      id: old.id,
      gradeName: gradeName,
      section: section,
      classTeacherId: teachers.classTeacherId,
      classTeacherName: ct?.fullName,
      studentCount: old.studentCount,
      isPublished: old.isPublished,
      subjects: newSubjects,
    );
    classes = [
      for (int i = 0; i < classes.length; i++) i == idx ? updated : classes[i],
    ];
    users = [
      for (final u in users)
        if (!u.isTeacher)
          u
        else
          AppUser(
            id: u.id,
            fullName: u.fullName,
            loginId: u.loginId,
            role: u.role,
            contactEmail: u.contactEmail,
            mustChangePassword: u.mustChangePassword,
            classTeacherOfClassId:
                classes.where((c) => c.classTeacherId == u.id).firstOrNull?.id,
            classTeacherOfClassName:
                classes.where((c) => c.classTeacherId == u.id).firstOrNull?.name,
            teachingDuties: [
              for (final c in classes)
                for (final s in c.subjects)
                  if (s.teacherId == u.id)
                    TeacherDuty(
                      classId: c.id,
                      className: c.name,
                      subjectId: s.subjectId,
                      subjectName: s.subjectName,
                    ),
            ],
          ),
    ];
    return updated;
  }

  @override
  Future<String> softDeleteUser(int userId) async {
    deleteUserCalls++;
    if (pendingDeleteUser != null) return pendingDeleteUser!.future;
    if (deleteUserError != null) throw deleteUserError!;
    deletedUserId = userId;
    users = users.where((u) => u.id != userId).toList();
    return 'Deleted.';
  }

  @override
  Future<String> deleteSubject(int subjectId) async {
    deleteSubjectCalls++;
    if (pendingDeleteSubject != null) return pendingDeleteSubject!.future;
    if (deleteSubjectError != null) throw deleteSubjectError!;
    deletedSubjectId = subjectId;
    subjects = subjects.where((s) => s.id != subjectId).toList();
    return 'Physics was deleted.';
  }

  @override
  Future<String> softDeleteClass(int classId) async {
    deleteClassCalls++;
    if (pendingDeleteClass != null) return pendingDeleteClass!.future;
    if (deleteClassError != null) throw deleteClassError!;
    deletedClassId = classId;
    classes = classes.where((c) => c.id != classId).toList();
    return 'Class deleted.';
  }

  @override
  Future<ClassStudents> getClassStudents(int classId) async => ClassStudents(
        classId: 3,
        className: 'Class 9 - A',
        isPublished: classPublished,
        students: classStudents,
      );

  @override
  Future<Credentials> resetPassword(int userId, {bool verifiedIdentity = false}) async {
    resetPasswordCalls++;
    lastResetUserId = userId;
    lastResetVerified = verifiedIdentity;
    return const Credentials(
      fullName: 'Teacher Maryam',
      loginId: 'maryam@school.com',
      temporaryPassword: 'Temp#Password99',
    );
  }

  @override
  Future<Student> updateStudent(int studentId, String fullName, String rollNo) async {
    lastStudentEdit = (studentId, fullName, rollNo);
    if (updateStudentError != null) throw updateStudentError!;
    final normalized = int.tryParse(rollNo)?.toString().padLeft(2, '0') ?? rollNo;
    final updated = Student(id: studentId, fullName: fullName, rollNo: normalized, classId: 3);
    classStudents = [
      for (final s in classStudents) s.id == studentId ? updated : s,
    ];
    return updated;
  }

  @override
  Future<String> deleteStudent(int studentId) async {
    deletedStudentId = studentId;
    classStudents = classStudents.where((s) => s.id != studentId).toList();
    return 'Saad was deleted from Class 9 - A by the Admin (removed from all subjects).';
  }

  List<ArchivedResultDetail> archived = [
    ArchivedResultDetail(
      id: 1,
      examName: 'Assessment 1',
      archivedAt: DateTime(2026, 10, 15, 9, 0),
      archivedYear: 2026,
      archivedMonth: 10,
      className: 'Class 9 - A',
      studentName: 'Saad',
      rollNo: '01',
      classTeacherName: 'Teacher Maryam',
      totalObtained: 258,
      totalMax: 380,
      percentage: 67.9,
      grade: 'B',
      remarks: 'Saad excelled in Biology with solid work in English.',
      marks: const [
        ArchivedResultMark(subjectName: 'English', maxMarks: 100, obtained: 70),
        ArchivedResultMark(subjectName: 'Biology', maxMarks: 60, obtained: 46),
      ],
    ),
  ];
  (int, String?)? lastArchiveRequest;

  @override
  Future<ArchivedResultsResponse> getArchivedResults({
    int? year,
    int? month,
    String? examName,
    String? className,
    String? search,
  }) async {
    final filtered = archived.where((r) {
      final y = r.archivedYear > 0 ? r.archivedYear : (r.archivedAt?.year ?? 0);
      final m = r.archivedMonth > 0 ? r.archivedMonth : (r.archivedAt?.month ?? 0);
      if (year != null && y != year) return false;
      if (month != null && m != month) return false;
      if (examName != null && examName.isNotEmpty && r.examName != examName) return false;
      if (className != null && className.isNotEmpty && r.className != className) return false;
      if (search != null && search.trim().isNotEmpty) {
        final q = search.trim().toLowerCase();
        if (!r.studentName.toLowerCase().contains(q) &&
            !r.rollNo.toLowerCase().contains(q) &&
            !r.className.toLowerCase().contains(q) &&
            !r.examName.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
    return ArchivedResultsResponse(
      years: archived
          .map((r) => r.archivedYear > 0 ? r.archivedYear : (r.archivedAt?.year ?? 0))
          .where((y) => y > 0)
          .toSet()
          .toList()
        ..sort((a, b) => b.compareTo(a)),
      months: archived
          .map((r) => r.archivedMonth > 0 ? r.archivedMonth : (r.archivedAt?.month ?? 0))
          .where((m) => m > 0)
          .toSet()
          .toList()
        ..sort(),
      exams: archived.map((r) => r.examName).toSet().toList()..sort(),
      classes: archived.map((r) => r.className).toSet().toList()..sort(),
      results: filtered,
    );
  }

  @override
  Future<ArchivedResultDetail> getArchivedResultDetail(int id) async =>
      archived.firstWhere((r) => r.id == id);

  @override
  Future<String> archiveClassResults(int classId, {String? examName}) async {
    lastArchiveRequest = (classId, examName);
    final label = (examName == null || examName.trim().isEmpty) ? 'Final Term' : examName.trim();
    archived = [
      ...archived,
      ArchivedResultDetail(
        id: archived.length + 1,
        examName: label,
        archivedAt: DateTime(2026, 12, 13, 10, 0),
        className: 'Class 9 - A',
        studentName: 'Zara',
        rollNo: '02',
        classTeacherName: 'Teacher Maryam',
        totalObtained: 329,
        totalMax: 380,
        percentage: 86.6,
        grade: 'A+',
        remarks: 'Zara achieved strong results across all subjects.',
        marks: const [ArchivedResultMark(subjectName: 'English', maxMarks: 100, obtained: 86)],
      ),
    ];
    return 'Archived 1 result card(s) for Class 9 - A ($label).';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used by these tests');
}

void main() {
  late _FakeAdminService fake;

  setUp(() {
    fake = _FakeAdminService();
    dataService = fake;
  });

  tearDown(() => notificationCenter.stop());

  Future<void> setSize(WidgetTester t, double width, double height) async {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
  }

  testWidgets('reconciles stale Class Teacher from overview and preserves duties on picker cancel', (t) async {
    await setSize(t, 1024, 768);
    // Simulate Class 9 - A reassigned away from Maryam (id 5) in fresh overview
    fake.classes = const [
      SchoolClass(
        id: 3,
        gradeName: 'Class 9',
        section: 'A',
        classTeacherId: 99,
        classTeacherName: 'Teacher Sania',
        studentCount: 1,
        isPublished: false,
        subjects: [
          ClassSubject(
            assignmentId: 12,
            subjectId: 2,
            subjectName: 'Mathematics',
            maxMarks: 100,
            teacherId: 5,
            teacherName: 'Teacher Maryam',
            isSubmitted: true,
          ),
        ],
      ),
    ];

    final staleTeacher = fake.users[1]; // still carries classTeacherOfClassId: 3
    await t.pumpWidget(MaterialApp(home: CreateAccountScreen(existing: staleTeacher)));
    await t.pumpAndSettle();

    expect(find.text('Not a Class Teacher'), findsOneWidget);
    expect(find.text('Mathematics • Class 9 - A'), findsOneWidget);

    // Pick Physics -> Step 2 opens automatically, then cancel — Mathematics duty must stay untouched
    await t.ensureVisible(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Physics'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    expect(find.text('Select at least one class for Physics before saving.'), findsOneWidget);

    // Clear pending Physics selection so Save proceeds with existing Mathematics duty
    await t.tap(find.text('Clear'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();

    expect(fake.lastUserEdit, isNotNull);
    expect(fake.lastUserEdit!.classTeacherOfClassId, isNull);
    expect(fake.lastUserEdit!.assignments, const [SubjectClassPair(2, 3)]);
  });

  testWidgets('Edit Teacher Sania picking English with 0 classes or cancelled Step 2 blocks Save cleanly', (t) async {
    await setSize(t, 1280, 800);
    fake.subjects = const [
      SubjectInfo(id: 1, name: 'English', maxMarks: 100, classCount: 1),
      SubjectInfo(id: 4, name: 'Chemistry', maxMarks: 60, classCount: 1),
      SubjectInfo(id: 5, name: 'Biology', maxMarks: 60, classCount: 1),
    ];
    fake.classes = const [
      SchoolClass(
        id: 2,
        gradeName: 'Class 8',
        section: 'B',
        classTeacherId: 3,
        classTeacherName: 'Teacher Sania',
        studentCount: 5,
        isPublished: false,
        subjects: [
          ClassSubject(
            assignmentId: 21,
            subjectId: 4,
            subjectName: 'Chemistry',
            maxMarks: 60,
            teacherId: 3,
            teacherName: 'Teacher Sania',
            isSubmitted: false,
          ),
          ClassSubject(
            assignmentId: 22,
            subjectId: 5,
            subjectName: 'Biology',
            maxMarks: 60,
            teacherId: 3,
            teacherName: 'Teacher Sania',
            isSubmitted: false,
          ),
        ],
      ),
    ];
    const sania = AppUser(
      id: 3,
      fullName: 'Teacher Sania',
      loginId: 'sania@school.com',
      role: 'teacher',
      classTeacherOfClassId: 2,
      classTeacherOfClassName: 'Class 8 - B',
      teachingDuties: [
        TeacherDuty(classId: 2, className: 'Class 8 - B', subjectId: 4, subjectName: 'Chemistry'),
        TeacherDuty(classId: 2, className: 'Class 8 - B', subjectId: 5, subjectName: 'Biology'),
      ],
    );
    fake.users = [fake.users[0], sania];

    await t.pumpWidget(const MaterialApp(home: CreateAccountScreen(existing: sania)));
    await t.pumpAndSettle();

    // Pick English -> Step 2 opens automatically -> confirm Done (0 selected)
    await t.ensureVisible(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('English'));
    await t.pumpAndSettle();
    expect(find.text('Step 2 - Classes for English'), findsOneWidget);

    await t.tap(find.text('Done (0 selected)'));
    await t.pumpAndSettle();

    expect(find.text('Select at least one class for English before saving.'), findsOneWidget);
    expect(find.text('Chemistry • Class 8 - B'), findsOneWidget);
    expect(find.text('Biology • Class 8 - B'), findsOneWidget);
    expect(find.textContaining('English •'), findsNothing);

    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();

    expect(fake.lastUserEdit, isNull);
    expect(find.text('Select at least one class for English before saving.'), findsNWidgets(2));
    expect(find.text('Chemistry • Class 8 - B'), findsOneWidget);
    expect(find.text('Biology • Class 8 - B'), findsOneWidget);

    // Selecting Class 8 - B then saving succeeds and includes English
    await t.tap(find.textContaining('2. Pick classes for English'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckboxListTile, 'Class 8 - B'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done (1 selected)'));
    await t.pumpAndSettle();
    expect(find.text('English • Class 8 - B'), findsOneWidget);

    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();
    expect(fake.lastUserEdit, isNotNull);
    expect(fake.lastUserEdit!.assignments, const [
      SubjectClassPair(5, 2),
      SubjectClassPair(4, 2),
      SubjectClassPair(1, 2),
    ]);
  });

  testWidgets('guided assignment shows New in class and unsaved changes indicator when adding a duty', (t) async {
    await setSize(t, 1366, 768);
    await t.pumpWidget(MaterialApp(home: CreateAccountScreen(existing: fake.users[1])));
    await t.pumpAndSettle();

    expect(find.text('Duties after saving (1):'), findsOneWidget);
    expect(find.text('Mathematics • Class 9 - A'), findsOneWidget);
    expect(find.textContaining('Unsaved changes'), findsNothing);

    await t.ensureVisible(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Physics'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckboxListTile, 'Class 9 - A'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done (1 selected)'));
    await t.pumpAndSettle();

    expect(find.text('Duties after saving (2):'), findsOneWidget);
    expect(find.text('Physics • Class 9 - A'), findsOneWidget);
    expect(find.text('New in class'), findsOneWidget);
    expect(find.textContaining('Unsaved changes'), findsOneWidget);

    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();
    expect(fake.lastUserEdit!.assignments, const [
      SubjectClassPair(2, 3),
      SubjectClassPair(3, 3),
    ]);
  });

  testWidgets('narrow/short viewport Save with scrolled-off Step 2 does not crash or overflow', (t) async {
    await setSize(t, 360, 480);
    await t.pumpWidget(MaterialApp(home: CreateAccountScreen(existing: fake.users[1])));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await t.scrollUntilVisible(
      find.text('Search and pick a subject'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Physics'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    // Scroll back to top so Step 2 leaves ListView cacheExtent
    await t.drag(find.byType(ListView), const Offset(0, 800));
    await t.pumpAndSettle();

    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
    expect(fake.lastUserEdit, isNull);
    expect(find.text('Select at least one class for Physics before saving.'), findsOneWidget);
  });

  testWidgets('showSearchPicker highlights null selection ("Not a Class Teacher")', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showSearchPicker<int?>(
                context,
                title: 'Class Teacher of',
                selected: null,
                items: const [
                  PickerItem(value: null, title: 'Not a Class Teacher'),
                  PickerItem(value: 3, title: 'Class 9 - A'),
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('UsersTab shows scannable duties, reassigns directly from delete blocker, and completes soft delete', (t) async {
    await setSize(t, 1280, 800);
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();

    // Grouped duty summary pill shown on card
    expect(find.text('Mathematics: Class 9 - A'), findsOneWidget);

    // Teacher with duties -> actionable blocker dialog with direct Reassign button
    await t.tap(find.byTooltip('More actions for Teacher Maryam'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete account'));
    await t.pumpAndSettle();
    expect(find.text('Cannot delete Teacher Maryam yet'), findsOneWidget);
    expect(find.text('Class 9 - A'), findsOneWidget);
    expect(find.text('Class Teacher, Mathematics'), findsOneWidget);
    expect(fake.deletedUserId, isNull);

    // Tap Reassign directly -> opens ClassEditorScreen for Class 9 - A
    await t.tap(find.byKey(const Key('reassignClass_3')));
    await t.pumpAndSettle();
    expect(find.byType(ClassEditorScreen), findsOneWidget);

    // Reassign Class Teacher -> No Class Teacher yet, Mathematics -> Teacher Idle
    await t.tap(find.text('Teacher Maryam').first);
    await t.pumpAndSettle();
    await t.tap(find.text('No Class Teacher yet'));
    await t.pumpAndSettle();

    await t.ensureVisible(find.text('Teacher Maryam'));
    await t.pumpAndSettle();
    await t.tap(find.text('Teacher Maryam'));
    await t.pumpAndSettle();
    await t.tap(find.text('Teacher Idle'));
    await t.pumpAndSettle();

    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();
    expect(find.byType(ClassEditorScreen), findsNothing);

    // All duties cleared -> automatically offers unmistakable soft-delete confirmation
    expect(find.text('Soft delete Teacher Maryam?'), findsOneWidget);
    expect(find.textContaining('Historical marks they entered are retained'), findsOneWidget);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(fake.deletedUserId, 5);
    expect(find.text('Teacher Maryam'), findsNothing);
  });

  testWidgets('SubjectsTab shows inline blockers for active, deleted-class, and marked subjects and deletes unused', (t) async {
    await setSize(t, 1280, 800);
    fake.subjects = const [
      SubjectInfo(
        id: 2,
        name: 'Mathematics',
        maxMarks: 100,
        classCount: 1,
        deleteBlocker: 'Mathematics is taught in 1 class(es). Remove it from those classes first.',
      ),
      SubjectInfo(
        id: 3,
        name: 'Physics',
        maxMarks: 60,
        classCount: 0,
        deleteBlocker: null,
      ),
      SubjectInfo(
        id: 4,
        name: 'History',
        maxMarks: 50,
        classCount: 0,
        deleteBlocker: 'History is still used by a deleted class (kept so it can be restored), so it cannot be deleted.',
      ),
      SubjectInfo(
        id: 5,
        name: 'English',
        maxMarks: 100,
        classCount: 0,
        deleteBlocker: 'English already has marks, so it cannot be deleted.',
      ),
    ];
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('adminNavSubjects')));
    await t.pumpAndSettle();

    // Blocked subjects show no Delete button and display exact reason inline
    expect(find.byTooltip('Delete Mathematics'), findsNothing);
    expect(find.byTooltip('Delete History'), findsNothing);
    expect(find.byTooltip('Delete English'), findsNothing);
    expect(find.textContaining('Mathematics is taught in 1 class(es)'), findsOneWidget);
    expect(find.textContaining('History is still used by a deleted class'), findsOneWidget);
    expect(find.textContaining('English already has marks'), findsOneWidget);
    expect(find.text('Open Classes tab'), findsOneWidget);

    // Physics has deleteBlocker == null -> permanent delete confirmation & refresh
    await t.tap(find.byTooltip('Delete Physics'));
    await t.pumpAndSettle();
    expect(find.text('Permanently delete Physics?'), findsOneWidget);
    expect(find.textContaining('permanently deleted (cannot be undone)'), findsOneWidget);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(fake.deletedSubjectId, 3);
    expect(find.text('Physics'), findsNothing);
  });

  testWidgets('narrow 390x844 layout renders Users (many duties) and Subjects without overflow', (t) async {
    await setSize(t, 390, 844);
    fake.users = [
      fake.users[0],
      AppUser(
        id: 3,
        fullName: 'Teacher Sania',
        loginId: 'sania@school.com',
        role: 'teacher',
        classTeacherOfClassId: 2,
        classTeacherOfClassName: 'Class 8 - B',
        teachingDuties: [
          for (final cname in ['Class 8 - A', 'Class 8 - B', 'Class 9 - A', 'Class 9 - B', 'Class 9 - C'])
            TeacherDuty(classId: 1, className: cname, subjectId: 4, subjectName: 'Chemistry'),
          for (final cname in ['Class 8 - A', 'Class 8 - B', 'Class 9 - A', 'Class 9 - B', 'Class 9 - C'])
            TeacherDuty(classId: 2, className: cname, subjectId: 5, subjectName: 'Biology'),
        ],
      ),
    ];
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();

    expect(find.text('Chemistry: 5 classes'), findsOneWidget);
    expect(find.text('Biology: 5 classes'), findsOneWidget);

    await t.tap(find.text('Subjects'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.textContaining('History is still used by a deleted class'), findsOneWidget);
  });

  testWidgets('deleting a class refreshes Users and Manage Students on revisit', (t) async {
    await setSize(t, 1280, 800);
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('adminNavStudents')));
    await t.pumpAndSettle();
    expect(find.text('2 students in Class 9 - A'), findsOneWidget);

    await t.tap(find.byKey(const Key('adminNavClasses')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete Class 9 - A'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(fake.deletedClassId, 3);

    final usersBefore = fake.getUsersCount;
    await t.tap(find.byKey(const Key('adminNavUsers')));
    await t.pumpAndSettle();
    expect(fake.getUsersCount, greaterThan(usersBefore));

    await t.tap(find.byKey(const Key('adminNavStudents')));
    await t.pumpAndSettle();
    expect(find.text('2 students in Class 9 - A'), findsNothing);
    expect(find.textContaining('Only a Class Teacher or Admin'), findsOneWidget);
  });

  testWidgets('Admin ManageStudentsScreen shows Admin actor + permanent marks warning and respects publish lock', (t) async {
    await setSize(t, 1024, 768);
    await t.pumpWidget(const MaterialApp(home: ManageStudentsScreen()));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Delete student').first);
    await t.pumpAndSettle();
    expect(find.text('Permanently delete Saad?'), findsOneWidget);
    expect(find.textContaining('permanently removed (NOT retained)'), findsOneWidget);
    expect(find.textContaining('removed by the Admin'), findsOneWidget);
    expect(find.textContaining('removed by the Class Teacher'), findsNothing);
    await t.tap(find.text('Delete from all subjects'));
    await t.pumpAndSettle();
    expect(fake.deletedStudentId, 11);

    // Published class locks edit and delete and explains Class Teacher must unpublish
    fake.classPublished = true;
    await t.pumpWidget(const MaterialApp(home: ManageStudentsScreen(key: ValueKey('published'))));
    await t.pumpAndSettle();
    expect(find.textContaining('Class Teacher must unpublish results'), findsOneWidget);
    expect(find.byTooltip('Locked while results are published'), findsNWidgets(2));
  });

  testWidgets('ManageStudentsScreen edits student in place, refreshes list, and shows duplicate roll error', (t) async {
    await setSize(t, 1024, 768);
    await t.pumpWidget(const MaterialApp(home: ManageStudentsScreen()));
    await t.pumpAndSettle();

    expect(find.text('Saad'), findsOneWidget);
    expect(find.text('Roll No. 01'), findsOneWidget);

    await t.tap(find.byTooltip('Edit student').first);
    await t.pumpAndSettle();
    expect(find.text('Edit Saad'), findsOneWidget);

    // Duplicate roll number error displays clearly without modifying list
    fake.updateStudentError = AppException(409, 'Roll number 02 already exists in Class 9 - A.');
    await t.enterText(find.widgetWithText(TextFormField, 'Roll number'), '2');
    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();
    expect(find.text('Roll number 02 already exists in Class 9 - A.'), findsOneWidget);

    // Valid edit succeeds and refreshes list
    fake.updateStudentError = null;
    await t.tap(find.byTooltip('Edit student').first);
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'Student name'), 'Saad Khan');
    await t.enterText(find.widgetWithText(TextFormField, 'Roll number'), '7');
    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();

    expect(fake.lastStudentEdit, (11, 'Saad Khan', '7'));
    expect(find.text('Saad Khan'), findsOneWidget);
    expect(find.text('Roll No. 07'), findsOneWidget);
  });

  testWidgets('ClassEditorScreen configures class-specific max marks showing catalog default and class value', (t) async {
    await setSize(t, 1280, 800);
    fake.subjects = const [
      SubjectInfo(id: 1, name: 'English', maxMarks: 100, classCount: 1),
      SubjectInfo(id: 2, name: 'Mathematics', maxMarks: 100, classCount: 1),
    ];
    const class2A = SchoolClass(
      id: 9,
      gradeName: 'Class 2',
      section: 'A',
      classTeacherId: 5,
      classTeacherName: 'Teacher Maryam',
      studentCount: 1,
      isPublished: false,
      subjects: [
        ClassSubject(
          assignmentId: 40,
          subjectId: 1,
          subjectName: 'English',
          maxMarks: 50,
          teacherId: 5,
          teacherName: 'Teacher Maryam',
          isSubmitted: false,
        ),
      ],
    );
    fake.classes = const [class2A];

    await t.pumpWidget(const MaterialApp(home: ClassEditorScreen(existing: class2A)));
    await t.pumpAndSettle();

    // Existing class shows class-specific value (50) and catalog default helper (100)
    expect(find.text('English  (out of 50)'), findsOneWidget);
    expect(find.text('Default: 100'), findsOneWidget);

    // Edit per-class max marks to 75 and save
    await t.enterText(find.byKey(const Key('classSubjectMaxMarks_1')), '75');
    await t.pumpAndSettle();
    expect(find.text('English  (out of 75)'), findsOneWidget);

    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();

    expect(fake.lastClassEdit, isNotNull);
    expect(fake.lastClassEdit!.subjectMaxMarks[1], 75);
  });

  testWidgets('CreateAccountScreen warns on role change and supports Stay, Discard, and narrow layout', (t) async {
    await setSize(t, 390, 844);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CreateAccountScreen()),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // Switch role Teacher -> Principal / VP
    await t.tap(find.text('Principal / VP'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.textContaining('Unsaved changes'), findsOneWidget);

    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);

    // Stay preserves Principal / VP role
    await t.tap(find.text('Stay'));
    await t.pumpAndSettle();
    expect(find.byType(CreateAccountScreen), findsOneWidget);
    expect(find.text('Subjects to teach (optional)'), findsNothing);

    // Discard leaves without creating account
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    expect(find.byType(CreateAccountScreen), findsNothing);
    expect(fake.registerCalls, 0);
  });

  testWidgets('CreateAccountScreen warns on pending Step 1 subject pick, preserves on Stay, and saves cleanly', (t) async {
    await setSize(t, 1024, 768);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => CreateAccountScreen(existing: fake.users[1])),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();

    await t.ensureVisible(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Physics'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    expect(find.textContaining('Unsaved changes'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);

    // Stay keeps the pending Step 1 Physics selection
    await t.tap(find.text('Stay'));
    await t.pumpAndSettle();
    expect(find.text('Physics (out of 60)'), findsOneWidget);
    expect(find.textContaining('2. Pick classes for Physics'), findsOneWidget);

    // Complete Step 2 + Save -> succeeds without any discard warning
    await t.ensureVisible(find.textContaining('2. Pick classes for Physics'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('2. Pick classes for Physics'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckboxListTile, 'Class 9 - A'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done (1 selected)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();

    expect(find.text('Leave without saving?'), findsNothing);
    expect(find.byType(CreateAccountScreen), findsNothing);
    expect(fake.lastUserEdit?.assignments, const [
      SubjectClassPair(2, 3),
      SubjectClassPair(3, 3),
    ]);
  });

  testWidgets('CreateAccountScreen Discard on pending Step 1 pick leaves without saving', (t) async {
    await setSize(t, 1024, 768);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => CreateAccountScreen(existing: fake.users[1])),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();

    await t.ensureVisible(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Search and pick a subject'));
    await t.pumpAndSettle();
    await t.tap(find.text('Physics'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    expect(find.byType(CreateAccountScreen), findsNothing);
    expect(fake.lastUserEdit, isNull);
  });

  testWidgets('UsersTab moves Reset password into More actions and requires explicit confirmation before API call', (t) async {
    await setSize(t, 1280, 800);
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();

    // Edit stays primary; no direct lock_reset icon button sits on the user row
    expect(find.byTooltip('Edit Teacher Maryam'), findsOneWidget);
    expect(find.byTooltip('Reset password of Teacher Maryam'), findsNothing);

    // Opening More actions must NOT call resetPassword
    await t.tap(find.byTooltip('More actions for Teacher Maryam'));
    await t.pumpAndSettle();
    expect(fake.resetPasswordCalls, 0);

    // Selecting Reset password opens verification dialog without calling resetPassword
    await t.tap(find.text('Reset password'));
    await t.pumpAndSettle();
    expect(fake.resetPasswordCalls, 0);
    expect(find.text('Verify identity & reset password'), findsOneWidget);
    expect(find.textContaining('old password will stop working'), findsOneWidget);

    FilledButton confirmBtn() =>
        t.widget<FilledButton>(find.byKey(const Key('confirmVerifiedReset')));
    expect(confirmBtn().onPressed, isNull);

    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(fake.resetPasswordCalls, 0);

    // Re-open, tick verification checkbox, and press final Reset password -> calls API once
    await t.tap(find.byTooltip('More actions for Teacher Maryam'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reset password'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('verifyIdentityCheckbox')));
    await t.pumpAndSettle();
    expect(confirmBtn().onPressed, isNotNull);

    await t.tap(find.byKey(const Key('confirmVerifiedReset')));
    await t.pumpAndSettle();
    expect(fake.resetPasswordCalls, 1);
    expect(fake.lastResetUserId, 5);
    expect(fake.lastResetVerified, isTrue);
  });

  testWidgets('UsersTab prevents duplicate delete dialogs/requests and restores after cancel and API failure', (t) async {
    await setSize(t, 1280, 800);
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();

    Future<void> openDeleteIdle() async {
      await t.tap(find.byTooltip('More actions for Teacher Idle'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete account'));
      await t.pumpAndSettle();
    }

    await openDeleteIdle();
    expect(find.text('Soft delete Teacher Idle?'), findsOneWidget);

    // Cancel restores Delete action
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(fake.deleteUserCalls, 0);

    // Confirm while in flight hides More actions behind spinner and prevents duplicate calls
    final completer = Completer<String>();
    fake.pendingDeleteUser = completer;
    await openDeleteIdle();
    await t.tap(find.text('Delete'));
    await t.pump();
    expect(fake.deleteUserCalls, 1);
    expect(find.byTooltip('More actions for Teacher Idle'), findsNothing);

    // Failure refreshes list and restores menu action
    final usersBeforeFail = fake.getUsersCount;
    completer.completeError(AppException(409, 'Teacher gained a duty meanwhile.'));
    await t.pumpAndSettle();
    expect(find.text('Teacher gained a duty meanwhile.'), findsOneWidget);
    expect(fake.getUsersCount, greaterThan(usersBeforeFail));

    fake.pendingDeleteUser = null;
    await openDeleteIdle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(fake.deleteUserCalls, 2);
    expect(fake.deletedUserId, 7);
  });

  testWidgets('ClassesTab prevents duplicate delete requests and restores after cancel and API failure', (t) async {
    await setSize(t, 1280, 800);
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('adminNavClasses')));
    await t.pumpAndSettle();

    final deleteClass = find.byTooltip('Delete Class 9 - A');
    await t.tap(deleteClass);
    await t.tap(deleteClass, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.text('Delete Class 9 - A?'), findsOneWidget);

    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(fake.deleteClassCalls, 0);

    final completer = Completer<String>();
    fake.pendingDeleteClass = completer;
    await t.tap(deleteClass);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pump();
    expect(fake.deleteClassCalls, 1);

    await t.tap(deleteClass, warnIfMissed: false);
    await t.pump();
    expect(fake.deleteClassCalls, 1);

    final overviewsBeforeFail = fake.getOverviewCount;
    completer.completeError(AppException(409, 'Class changed meanwhile.'));
    await t.pumpAndSettle();
    expect(find.text('Class changed meanwhile.'), findsOneWidget);
    expect(fake.getOverviewCount, greaterThan(overviewsBeforeFail));

    fake.pendingDeleteClass = null;
    await t.tap(deleteClass);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(fake.deleteClassCalls, 2);
    expect(fake.deletedClassId, 3);
  });

  testWidgets('SubjectsTab prevents duplicate delete requests and restores after cancel and API failure', (t) async {
    await setSize(t, 1280, 800);
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('adminNavSubjects')));
    await t.pumpAndSettle();

    final deletePhysics = find.byTooltip('Delete Physics');
    await t.tap(deletePhysics);
    await t.tap(deletePhysics, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.text('Permanently delete Physics?'), findsOneWidget);

    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(fake.deleteSubjectCalls, 0);

    final completer = Completer<String>();
    fake.pendingDeleteSubject = completer;
    await t.tap(deletePhysics);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pump();
    expect(fake.deleteSubjectCalls, 1);

    await t.tap(deletePhysics, warnIfMissed: false);
    await t.pump();
    expect(fake.deleteSubjectCalls, 1);

    final subjectsBeforeFail = fake.getSubjectsCount;
    completer.completeError(AppException(409, 'Physics was assigned to a class meanwhile.'));
    await t.pumpAndSettle();
    expect(find.text('Physics was assigned to a class meanwhile.'), findsOneWidget);
    expect(fake.getSubjectsCount, greaterThan(subjectsBeforeFail));

    fake.pendingDeleteSubject = null;
    await t.tap(deletePhysics);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(fake.deleteSubjectCalls, 2);
    expect(fake.deletedSubjectId, 3);
  });

  testWidgets('Admin Previous Results tab lists Assessment 1 without manual archive button and opens detail card',
      (t) async {
    await setSize(t, 1280, 800);
    await t.pumpWidget(const MaterialApp(home: AdminHomeScreen()));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('adminNavPreviousResults')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('archiveCurrentResultsButton')), findsNothing);
    expect(find.text('Archive current results'), findsNothing);
    expect(find.byKey(const Key('previousResultsExamFilter')), findsOneWidget);
    expect(find.textContaining('Assessment 1'), findsWidgets);
    expect(find.text('Saad'), findsOneWidget);
    expect(find.text('Showing 1 saved result(s)'), findsOneWidget);

    // Open Saad's saved result card detail
    await t.tap(find.text('Saad'));
    await t.pumpAndSettle();
    expect(find.text('Previous Result Card'), findsOneWidget);
    expect(find.text('ASSESSMENT 1 - RESULT CARD'), findsOneWidget);
    expect(find.text('Total: 258 / 380'), findsOneWidget);
    expect(find.text('Percentage: 67.9%'), findsOneWidget);
    expect(find.text('Saad excelled in Biology with solid work in English.'), findsOneWidget);
  });

  testWidgets('PreviousResultsTab supports year/month filtering and excludes future years and months',
      (t) async {
    await setSize(t, 1280, 800);
    fake.archived = [
      ArchivedResultDetail(
        id: 1,
        examName: 'Assessment 1',
        archivedAt: DateTime(2026, 4, 15, 9, 0),
        archivedYear: 2026,
        archivedMonth: 4,
        className: 'Class 9 - A',
        studentName: 'Saad',
        rollNo: '01',
        classTeacherName: 'Teacher Maryam',
        totalObtained: 258,
        totalMax: 380,
        percentage: 67.9,
        grade: 'B',
        remarks: 'Good effort.',
        marks: const [],
      ),
      ArchivedResultDetail(
        id: 2,
        examName: 'Mid Term',
        archivedAt: DateTime(2025, 3, 20, 9, 0),
        archivedYear: 2025,
        archivedMonth: 3,
        className: 'Class 8 - B',
        studentName: 'Zara',
        rollNo: '02',
        classTeacherName: 'Teacher Usman',
        totalObtained: 320,
        totalMax: 380,
        percentage: 84.2,
        grade: 'A',
        remarks: 'Consistent progress.',
        marks: const [],
      ),
    ];

    await t.pumpWidget(
      MaterialApp(
        home: PreviousResultsTab(
          embedded: false,
          currentDate: DateTime(2026, 6, 15),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Showing 2 saved result(s)'), findsOneWidget);

    // Year dropdown lists 2026 & 2025, never 2027 (future)
    await t.tap(find.byKey(const Key('previousResultsYearFilter')));
    await t.pumpAndSettle();
    expect(find.text('2026').hitTestable(), findsOneWidget);
    expect(find.text('2025').hitTestable(), findsOneWidget);
    expect(find.text('2027'), findsNothing);

    // Select current year (2026)
    await t.tap(find.text('2026').last);
    await t.pumpAndSettle();
    expect(find.text('Saad'), findsOneWidget);
    expect(find.text('Zara'), findsNothing);
    expect(find.text('Showing 1 saved result(s)'), findsOneWidget);

    // Month dropdown for current year (June 2026) shows June & April, excludes future months (July/December)
    await t.tap(find.byKey(const Key('previousResultsMonthFilter')));
    await t.pumpAndSettle();
    expect(find.text('June').hitTestable(), findsOneWidget);
    expect(find.text('April').hitTestable(), findsOneWidget);
    expect(find.text('July'), findsNothing);
    expect(find.text('December'), findsNothing);

    // Select April -> matches Saad; Clear filters restores both results
    await t.tap(find.text('April').last);
    await t.pumpAndSettle();
    expect(find.text('Saad'), findsOneWidget);
    expect(find.byKey(const Key('previousResultsClearFilters')), findsOneWidget);

    await t.tap(find.byKey(const Key('previousResultsClearFilters')));
    await t.pumpAndSettle();
    expect(find.text('Showing 2 saved result(s)'), findsOneWidget);
    expect(find.text('Saad'), findsOneWidget);
    expect(find.text('Zara'), findsOneWidget);

    // Exam dropdown is explicitly visible beside Class and filters by exam name
    await t.tap(find.byKey(const Key('previousResultsExamFilter')));
    await t.pumpAndSettle();
    expect(find.text('Assessment 1').hitTestable(), findsOneWidget);
    expect(find.text('Mid Term').hitTestable(), findsOneWidget);

    await t.tap(find.text('Mid Term').last);
    await t.pumpAndSettle();
    expect(find.text('Showing 1 saved result(s)'), findsOneWidget);
    expect(find.text('Zara'), findsOneWidget);
    expect(find.text('Saad'), findsNothing);

    await t.tap(find.byKey(const Key('previousResultsClearFilters')));
    await t.pumpAndSettle();
    expect(find.text('Showing 2 saved result(s)'), findsOneWidget);
    expect(find.text('Saad'), findsOneWidget);
    expect(find.text('Zara'), findsOneWidget);

    // Every filter label renders explicitly above its dropdown box (no InputDecoration labelText inside the box)
    for (final entry in const [
      ('Year', Key('previousResultsYearFilter')),
      ('Month', Key('previousResultsMonthFilter')),
      ('Exam', Key('previousResultsExamFilter')),
      ('Class', Key('previousResultsClassFilter')),
    ]) {
      expect(find.text(entry.$1), findsOneWidget);
      final decorator = t.widget<InputDecorator>(
        find.descendant(of: find.byKey(entry.$2), matching: find.byType(InputDecorator)).first,
      );
      expect(decorator.decoration.labelText, isNull);
    }

    // Also verify narrow mobile viewport (360 px) renders PreviousResultsTab without overflow errors
    await setSize(t, 360, 780);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
