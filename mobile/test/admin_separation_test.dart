// test/admin_separation_test.dart
// Verifies strict separation between the Staff app (main.dart) and the
// separate Admin Dashboard (main_admin.dart):
//  - Staff app contains Teacher / VP login & screens only (no Admin switch/UI)
//  - Admin app contains Admin login & desktop-usable Admin Dashboard only
//  - Wrong-portal logins are refused by server portal check AND client defense
//  - Direct navigation, forced password change, ordinary password change, and
//    logout always return to the same entrypoint's own login screen

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/main.dart';
import 'package:school_grading_app/main_admin.dart';
import 'package:school_grading_app/models/account.dart';
import 'package:school_grading_app/models/app_notification.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/assignment.dart';
import 'package:school_grading_app/models/class_tracker.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/models/school_class.dart';
import 'package:school_grading_app/models/student.dart';
import 'package:school_grading_app/screens/admin/class_editor_screen.dart';
import 'package:school_grading_app/screens/admin/create_account_screen.dart';
import 'package:school_grading_app/screens/auth/portal_login_form.dart';
import 'package:school_grading_app/widgets/app_theme.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/services/notification_center.dart';

const _teacherUser = AppUser(
  id: 5,
  fullName: 'Teacher Maryam',
  loginId: 'maryam@school.com',
  role: 'teacher',
  classTeacherOfClassId: 3,
  classTeacherOfClassName: 'Class 9 - A',
);

const _vpUser = AppUser(
  id: 2,
  fullName: 'Vice Principal',
  loginId: 'vp@school.com',
  role: 'vp',
);

const _adminUser = AppUser(
  id: 1,
  fullName: 'System Admin',
  loginId: 'admin@school.com',
  role: 'admin',
);

const _class9A = SchoolClass(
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
);

class _FakePortalService implements DataService {
  AppUser? _user;
  bool forceMustChange = false;
  bool bypassServerPortalCheck = false;
  String? lastPortalSent;
  int logoutCount = 0;
  EditUserRequest? lastUserEdit;

  @override
  AppUser? get currentUser => _user;

  @override
  Future<AppUser> login(String loginId, String password, {String? portal}) async {
    lastPortalSent = portal;
    if (password != '123') {
      throw AppException(401, 'Invalid Login ID or password.');
    }
    final AppUser base = switch (loginId) {
      'admin@school.com' => _adminUser,
      'vp@school.com' => _vpUser,
      'maryam@school.com' => _teacherUser,
      _ => throw AppException(401, 'Invalid Login ID or password.'),
    };

    if (!bypassServerPortalCheck) {
      if (portal == 'staff' && base.isAdmin) {
        throw AppException(403, 'This is an Admin account. Please use the Admin Dashboard.');
      }
      if (portal == 'admin' && !base.isAdmin) {
        throw AppException(403, 'This dashboard is for Admins only. Please use the Staff app.');
      }
    }

    _user = AppUser(
      id: base.id,
      fullName: base.fullName,
      loginId: base.loginId,
      role: base.role,
      contactEmail: base.contactEmail,
      mustChangePassword: forceMustChange,
      classTeacherOfClassId: base.classTeacherOfClassId,
      classTeacherOfClassName: base.classTeacherOfClassName,
    );
    return _user!;
  }

  @override
  Future<void> changePassword(String currentPassword, String newPassword) async {
    if (currentPassword != '123') {
      throw AppException(400, 'Current password is incorrect.');
    }
    _user = AppUser(
      id: _user!.id,
      fullName: _user!.fullName,
      loginId: _user!.loginId,
      role: _user!.role,
      contactEmail: _user!.contactEmail,
      mustChangePassword: false,
      classTeacherOfClassId: _user!.classTeacherOfClassId,
      classTeacherOfClassName: _user!.classTeacherOfClassName,
    );
  }

  @override
  void logout() {
    logoutCount++;
    _user = null;
  }

  @override
  Future<List<AppUser>> getUsers() async => const [_adminUser, _vpUser, _teacherUser];

  @override
  Future<List<PasswordResetRequestItem>> getPasswordResetRequests() async => const [];

  @override
  Future<SchoolOverview> getOverview() async => const SchoolOverview(
        sections: 1,
        students: 1,
        teachers: 1,
        cardsReady: 1,
        pendingSubjects: 0,
        classes: [_class9A],
      );

  @override
  Future<List<SubjectInfo>> getSubjects() async => const [
        SubjectInfo(id: 2, name: 'Mathematics', maxMarks: 100, classCount: 1),
        SubjectInfo(id: 3, name: 'Physics', maxMarks: 60, classCount: 0),
      ];

  @override
  Future<AppUser> updateUser(int userId, EditUserRequest request) async {
    lastUserEdit = request;
    return _teacherUser;
  }

  @override
  Future<ClassStudents> getClassStudents(int classId) async => const ClassStudents(
        classId: 3,
        className: 'Class 9 - A',
        isPublished: false,
        students: [Student(id: 11, fullName: 'Saad', rollNo: '01', classId: 3)],
      );

  @override
  Future<ClassTracker> getClassTracker(int classId) async => ClassTracker(
        schoolClass: _class9A,
        subjects: [
          SubjectStatus(
            assignmentId: 12,
            teacherId: 5,
            subjectName: 'Mathematics',
            maxMarks: 100,
            teacherName: 'Teacher Maryam',
            enteredCount: 1,
            studentCount: 1,
            submittedAt: DateTime(2026, 12, 8),
          ),
        ],
        students: const [Student(id: 11, fullName: 'Saad', rollNo: '01', classId: 3)],
        readiness: const [
          StudentReadiness(studentId: 11, fullName: 'Saad', rollNo: '01', isReady: true, waitingOn: []),
        ],
      );

  @override
  Future<ReportCard> getReportCard(int studentId) async => ReportCard.fromJson({
        'schoolName': 'SLS Montessori School and College',
        'classId': 3,
        'studentName': 'Saad',
        'rollNo': '01',
        'className': 'Class 9 - A',
        'classTeacherName': 'Teacher Maryam',
        'lines': [
          {'subjectName': 'Mathematics', 'maxMarks': 100, 'obtained': 67, 'isSubmitted': true},
        ],
        'totalObtained': 67,
        'totalMax': 100,
        'percentage': 67.0,
        'grade': 'C',
        'isComplete': true,
        'isPublished': false,
        'canPrint': false,
        'canWriteReview': true,
        'examName': 'Final Term',
        'resultDate': null,
      });

  @override
  Future<PerformanceReview> writeReview(int studentId) async => PerformanceReview.fromJson({
        'aiReview': 'Saad achieved a steady result in Mathematics. Regular practice will help move results higher.',
        'aiReviewSource': 'fallback',
        'aiReviewUpdatedAt': '2026-12-08T12:00:00Z',
        'aiReviewVersion': PerformanceReview.currentVersion,
        'aiReviewNeedsRefresh': false,
      });

  @override
  Future<List<TeacherAssignment>> getMyAssignments() async => const [
        TeacherAssignment(
          id: 12,
          classId: 3,
          className: 'Class 9 - A',
          subjectName: 'Mathematics',
          maxMarks: 100,
          studentCount: 1,
          enteredCount: 1,
          submittedAt: null,
          isClassPublished: false,
        ),
      ];

  @override
  Future<ResultDateInfo> getResultDate() async =>
      ResultDateInfo(resultDate: null, examName: 'Final Term', today: DateTime(2026, 12, 8));

  @override
  Future<NotificationInbox> getNotifications() async => const NotificationInbox(
        unreadCount: 0,
        examName: 'Final Term',
        items: [],
      );

  String? deleteErrorMessage;

  @override
  Future<String> softDeleteUser(int userId) async {
    if (deleteErrorMessage != null) throw AppException(409, deleteErrorMessage!);
    return 'Deleted';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used by these tests');
}

void main() {
  late _FakePortalService fake;

  setUp(() {
    fake = _FakePortalService();
    dataService = fake;
  });

  tearDown(() => notificationCenter.stop());

  Future<void> setSize(WidgetTester t, double width, double height) async {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
  }

  Future<void> enterCredentials(WidgetTester t, String id, String password) async {
    await t.enterText(find.byKey(const Key('loginIdField')), id);
    await t.enterText(find.byKey(const Key('passwordField')), password);
  }

  group('Staff app (main.dart)', () {
    for (final width in [320.0, 390.0]) {
      testWidgets('renders Staff login cleanly at ${width.toInt()} px without any Admin entry', (t) async {
        await setSize(t, width, 700);
        await t.pumpWidget(const StaffApp());
        await t.pumpAndSettle();

        expect(t.takeException(), isNull);
        expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);
        expect(find.text('Login as Admin'), findsNothing);
        expect(find.text('Admin Login'), findsNothing);
        expect(find.text('Admin Dashboard'), findsNothing);
        expect(find.text('Admin Panel'), findsNothing);

        // Direct route navigation attempts (e.g. /admin) stay cleanly on StaffLoginScreen
        await t.binding.handlePushRoute('/admin');
        await t.pumpAndSettle();
        expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);
        expect(find.text('Admin Panel'), findsNothing);
      });
    }

    testWidgets('refuses wrong password, API 403 Admin login, and client-side Admin bypass', (t) async {
      await setSize(t, 390, 844);
      await t.pumpWidget(const StaffApp());
      await t.pumpAndSettle();

      await enterCredentials(t, 'maryam@school.com', 'wrong');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      expect(find.text('Invalid Login ID or password.'), findsOneWidget);
      expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);

      await enterCredentials(t, 'admin@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      expect(fake.lastPortalSent, 'staff');
      expect(find.text('This is an Admin account. Please use the Admin Dashboard.'), findsOneWidget);
      expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);

      // Even if a server omitted the portal check and returned an Admin user, StaffApp logs out cleanly
      fake.bypassServerPortalCheck = true;
      await enterCredentials(t, 'admin@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      expect(fake.currentUser, isNull);
      expect(fake.logoutCount, greaterThanOrEqualTo(1));
      expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);
      expect(find.text('Admin Panel'), findsNothing);
    });

    testWidgets('Teacher login -> Change Password -> Back -> Logout returns to StaffLoginScreen', (t) async {
      await setSize(t, 390, 844);
      await t.pumpWidget(const StaffApp());
      await t.pumpAndSettle();

      await enterCredentials(t, 'maryam@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      expect(find.text('My teaching subjects'), findsOneWidget);

      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();
      expect(find.text('Admin Panel'), findsNothing);

      await t.tap(find.text('Change Password'));
      await t.pumpAndSettle();
      expect(find.text('Change Password'), findsOneWidget);

      // Back returns to TeacherDashboard
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('My teaching subjects'), findsOneWidget);

      // Logout clears dashboard and returns to StaffLoginScreen
      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Logout'));
      await t.pumpAndSettle();
      expect(fake.currentUser, isNull);
      expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);
    });

    testWidgets('VP login and forced password change route only inside Staff app', (t) async {
      await setSize(t, 520, 844);
      await t.pumpWidget(const StaffApp());
      await t.pumpAndSettle();

      // Forced password change: Back is blocked; Logout returns to StaffLoginScreen; Save routes to VP
      fake.forceMustChange = true;
      await enterCredentials(t, 'vp@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      expect(find.text('Change Password'), findsOneWidget);

      // Attempting system back while forced must stay on Change Password
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Change Password'), findsOneWidget);

      // Forced Logout returns to StaffLoginScreen
      await t.tap(find.text('Logout'));
      await t.pumpAndSettle();
      expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);

      // Login again, save new password -> VP Dashboard -> Logout -> StaffLoginScreen
      await enterCredentials(t, 'vp@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextFormField, 'Temporary password'), '123');
      await t.enterText(find.widgetWithText(TextFormField, 'New password'), 'NewPass123');
      await t.enterText(find.widgetWithText(TextFormField, 'Confirm new password'), 'NewPass123');
      await t.tap(find.text('Save new password'));
      await t.pumpAndSettle();

      expect(find.text('Principal / VP Overview'), findsOneWidget);
      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Logout'));
      await t.pumpAndSettle();
      expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);
    });
  });

  group('Admin Dashboard (main_admin.dart)', () {
    testWidgets('uses neutral primary navy branding without red danger accent', (t) async {
      await setSize(t, 1366, 768);
      await t.pumpWidget(const AdminApp());
      await t.pumpAndSettle();

      final form = t.widget<PortalLoginForm>(find.byType(PortalLoginForm));
      expect(form.accentColor, AppColors.primary);
      expect(form.accentColor, isNot(AppColors.danger));

      final button = t.widget<ElevatedButton>(find.byKey(const Key('loginSubmitButton')));
      final bg = button.style?.backgroundColor?.resolve({});
      expect(bg, AppColors.primary);
      expect(bg, isNot(AppColors.danger));
    });

    testWidgets('desktop Admin sidebar uses neutral styling without red badge or loginId clutter', (t) async {
      await setSize(t, 1366, 768);
      await t.pumpWidget(const AdminApp());
      await t.pumpAndSettle();

      await enterCredentials(t, 'admin@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();

      expect(find.text('Admin Dashboard'), findsOneWidget);
      final badgeText = t.widget<Text>(find.text('Admin Dashboard'));
      final badgeBox = t.widget<Container>(find.ancestor(of: find.byWidget(badgeText), matching: find.byType(Container)).first);
      final decoration = badgeBox.decoration as BoxDecoration;
      expect(decoration.color, isNot(AppColors.danger));
      expect(find.text('admin@school.com'), findsOneWidget, reason: 'Only in the Users list, not the sidebar');
    });

    for (final size in const [Size(1024, 768), Size(1366, 768), Size(390, 844)]) {
      testWidgets('renders Admin login cleanly at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        await setSize(t, size.width, size.height);
        await t.pumpWidget(const AdminApp());
        await t.pumpAndSettle();

        expect(t.takeException(), isNull);
        expect(find.text('Admin Login'), findsOneWidget);
        expect(find.text('Login to Admin Dashboard'), findsOneWidget);
        expect(find.text('Back to Staff Login'), findsNothing);
        expect(find.text('Teacher / Vice Principal Login'), findsNothing);

        for (final badRoute in ['/teacher', '/vp']) {
          await t.binding.handlePushRoute(badRoute);
          await t.pumpAndSettle();
          expect(find.text('Admin Login'), findsOneWidget);
          expect(find.text('My Subjects'), findsNothing);
          expect(find.text('Principal / VP Overview'), findsNothing);
        }
      });
    }

    testWidgets('refuses Teacher/VP by API 403 and client defense', (t) async {
      await setSize(t, 1024, 768);
      await t.pumpWidget(const AdminApp());
      await t.pumpAndSettle();

      for (final staffId in ['maryam@school.com', 'vp@school.com']) {
        await enterCredentials(t, staffId, '123');
        await t.tap(find.byKey(const Key('loginSubmitButton')));
        await t.pumpAndSettle();
        expect(fake.lastPortalSent, 'admin');
        expect(find.text('This dashboard is for Admins only. Please use the Staff app.'), findsOneWidget);
        expect(find.text('Admin Login'), findsOneWidget);
      }

      // Client defense if server unexpectedly returns non-admin
      fake.bypassServerPortalCheck = true;
      await enterCredentials(t, 'maryam@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      expect(fake.currentUser, isNull);
      expect(fake.logoutCount, greaterThanOrEqualTo(1));
      expect(find.text('Admin Login'), findsOneWidget);
    });

    for (final size in const [Size(1024, 768), Size(1366, 768)]) {
      testWidgets('desktop sidebar & all Admin functions work at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        await setSize(t, size.width, size.height);
        await t.pumpWidget(const AdminApp());
        await t.pumpAndSettle();

        // Enter key on password submits form
        await enterCredentials(t, 'admin@school.com', '123');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();

        expect(t.takeException(), isNull);
        expect(find.text('Admin Panel — Users'), findsOneWidget);
        expect(find.byKey(const Key('adminNavUsers')), findsOneWidget);
        expect(find.byKey(const Key('adminNavClasses')), findsOneWidget);
        expect(find.byKey(const Key('adminNavSubjects')), findsOneWidget);
        expect(find.byKey(const Key('adminNavStudents')), findsOneWidget);
        expect(find.text('System Admin'), findsWidgets);

        // Classes -> View Results -> Result Card -> Generate Review -> Back
        await t.tap(find.byKey(const Key('adminNavClasses')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Admin Panel — Classes'), findsOneWidget);
        await t.tap(find.byKey(const Key('viewResults3')));
        await t.pumpAndSettle();
        expect(find.text('Class Status'), findsOneWidget);
        await t.tap(find.text('View Result Card'));
        await t.pumpAndSettle();
        expect(find.text('Print / Save PDF'), findsNothing);
        await t.tap(find.byKey(const Key('writeReview')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('reviewText')), findsOneWidget);
        await t.pageBack();
        await t.pumpAndSettle();
        await t.pageBack();
        await t.pumpAndSettle();

        // Subjects & Manage Students
        await t.tap(find.byKey(const Key('adminNavSubjects')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Admin Panel — Subjects'), findsOneWidget);

        await t.tap(find.byKey(const Key('adminNavStudents')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Admin Panel — Manage Students'), findsOneWidget);
        expect(find.text('Add student'), findsOneWidget);

        // Ordinary Change Password -> Back
        await t.tap(find.byKey(const Key('adminChangePassword')));
        await t.pumpAndSettle();
        expect(find.text('Change Password'), findsOneWidget);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(find.text('Admin Panel — Manage Students'), findsOneWidget);

        // Sidebar Logout -> returns to AdminLoginScreen cleanly
        await t.tap(find.byKey(const Key('adminLogout')));
        await t.pumpAndSettle();
        expect(fake.currentUser, isNull);
        expect(find.text('Admin Login'), findsOneWidget);
      });
    }

    testWidgets('Admin forced password change blocks Back, allows Logout, and routes to AdminHomeScreen', (t) async {
      await setSize(t, 1024, 768);
      await t.pumpWidget(const AdminApp());
      await t.pumpAndSettle();

      fake.forceMustChange = true;
      await enterCredentials(t, 'admin@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      expect(find.text('Change Password'), findsOneWidget);

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Change Password'), findsOneWidget);

      await t.tap(find.text('Logout'));
      await t.pumpAndSettle();
      expect(find.text('Admin Login'), findsOneWidget);

      await enterCredentials(t, 'admin@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextFormField, 'Temporary password'), '123');
      await t.enterText(find.widgetWithText(TextFormField, 'New password'), 'AdminPass123');
      await t.enterText(find.widgetWithText(TextFormField, 'Confirm new password'), 'AdminPass123');
      await t.tap(find.text('Save new password'));
      await t.pumpAndSettle();
      expect(find.text('Admin Panel — Users'), findsOneWidget);
    });

    testWidgets('ClassEditorScreen confirms before discarding unsaved typed changes on Back', (t) async {
      await setSize(t, 1024, 768);
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ClassEditorScreen()),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();

      await t.enterText(find.widgetWithText(TextFormField, 'Class name'), 'Class 11');
      await t.pumpAndSettle();

      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);

      await t.tap(find.text('Stay'));
      await t.pumpAndSettle();
      expect(find.byType(ClassEditorScreen), findsOneWidget);
      expect(find.text('Class 11'), findsOneWidget);

      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(find.byType(ClassEditorScreen), findsNothing);
    });

    testWidgets(
      'Admin can add a teaching subject to an account without a contact email',
      (t) async {
        await setSize(t, 1024, 768);
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const CreateAccountScreen(existing: _teacherUser),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Open'));
        await t.pumpAndSettle();

        expect(find.text('Optional'), findsOneWidget);
        await t.tap(find.text('Search and pick a subject'));
        await t.pumpAndSettle();
        await t.tap(find.text('Physics'));
        await t.pumpAndSettle();
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        await t.tap(find.text('Save changes'));
        await t.pumpAndSettle();
        expect(fake.lastUserEdit, isNull);
        expect(
          find.text('Select at least one class for Physics before saving.'),
          findsNWidgets(2),
        );
        await t.ensureVisible(
          find.textContaining('2. Pick classes for Physics'),
        );
        await t.pumpAndSettle();
        await t.tap(find.textContaining('2. Pick classes for Physics'));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(CheckboxListTile, 'Class 9 - A'));
        await t.pumpAndSettle();
        await t.tap(find.text('Done (1 selected)'));
        await t.pumpAndSettle();
        await t.tap(find.text('Save changes'));
        await t.pumpAndSettle();

        expect(fake.lastUserEdit?.contactEmail, isEmpty);
        expect(
          fake.lastUserEdit?.assignments,
          contains(const SubjectClassPair(3, 3)),
        );
        expect(find.byType(CreateAccountScreen), findsNothing);
      },
    );

    testWidgets('Create account remains tappable when Users tab shows an error SnackBar', (t) async {
      await setSize(t, 1024, 768);
      fake.deleteErrorMessage = 'Server refused delete for test.';
      await t.pumpWidget(const AdminApp());
      await t.pumpAndSettle();

      await enterCredentials(t, 'admin@school.com', '123');
      await t.tap(find.byKey(const Key('loginSubmitButton')));
      await t.pumpAndSettle();

      await t.tap(find.byTooltip('More actions for Vice Principal'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete account'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();

      expect(find.text('Server refused delete for test.'), findsOneWidget);
      await t.tap(find.text('Create account'));
      await t.pumpAndSettle();
      expect(find.byType(CreateAccountScreen), findsOneWidget);
    });
  });
}
