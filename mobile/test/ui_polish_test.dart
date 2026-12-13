// test/ui_polish_test.dart
// Verifies the UI/UX polish pass:
//  - Persistent Light / Dark / System ThemeController + Staff drawer/login switchers
//  - Distinct Staff login logo vs Admin gold-shield login logo
//  - Clean Notifications inbox (no Result Date strip, no "Pop-up alerts are on.", readable note callout)
//  - My Class hierarchy (summary -> Needs action / Submitted subjects -> Waiting / Ready students)
//  - Quiet Performance Review source badge (no sparkle/promotional purple branding)
//  - Full Dark Mode render pass + 320 px / 390 px / 1.35x text scale without overflows

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/main.dart';
import 'package:school_grading_app/main_admin.dart';
import 'package:school_grading_app/models/app_notification.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/assignment.dart';
import 'package:school_grading_app/models/class_tracker.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/models/school_class.dart';
import 'package:school_grading_app/models/student.dart';
import 'package:school_grading_app/screens/auth/change_password_screen.dart';
import 'package:school_grading_app/screens/auth/staff_login_screen.dart';
import 'package:school_grading_app/screens/shared/class_tracker_screen.dart';
import 'package:school_grading_app/screens/shared/manage_students_screen.dart';
import 'package:school_grading_app/screens/shared/report_card_view.dart';
import 'package:school_grading_app/screens/teacher/marks_entry.dart';
import 'package:school_grading_app/screens/teacher/notifications_screen.dart';
import 'package:school_grading_app/screens/teacher/review_marks_screen.dart';
import 'package:school_grading_app/screens/teacher/teacher_dashboard.dart';
import 'package:school_grading_app/screens/vp/vp_dashboard.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/services/local_alerts.dart';
import 'package:school_grading_app/services/notification_center.dart';
import 'package:school_grading_app/services/theme_controller.dart';
import 'package:school_grading_app/widgets/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _classTeacher = AppUser(
  id: 3,
  fullName: 'Teacher Sania',
  loginId: 'sania@school.com',
  role: 'teacher',
  classTeacherOfClassId: 2,
  classTeacherOfClassName: 'Class 8 - B',
);

const _vpUser = AppUser(
  id: 2,
  fullName: 'Vice Principal Tariq',
  loginId: 'vp@school.com',
  role: 'vp',
);

const _longClassTeacherName = 'Teacher Muhammad Abdullah Rehman Siddiqui';

class _PolishFakeData implements DataService {
  AppUser? user = _classTeacher;

  List<AppNotification> items = [
    AppNotification(
      id: 10,
      type: AppNotification.classTeacherReminder,
      title: 'Marks Reminder — Class 8 - B (Physics)',
      message: 'Teacher Sania is waiting for your Physics marks. Note: Please finalize before 2:00 PM today.',
      isUrgent: true,
      isRead: false,
      createdAt: DateTime(2026, 12, 8, 10, 30),
      senderName: 'Teacher Sania',
      assignmentId: 8,
    ),
    AppNotification(
      id: 11,
      type: 'deadline_one_week',
      title: 'Result Date in 1 week',
      message: 'Pending subjects: Physics (Class 8 - B).',
      isUrgent: false,
      isRead: true,
      createdAt: DateTime(2026, 12, 7, 9, 0),
    ),
  ];

  final List<int> markedReadIds = [];
  int markAllReadCalls = 0;
  int? serverUnreadOverride;

  @override
  AppUser? get currentUser => user;

  @override
  void logout() {
    user = null;
  }

  @override
  Future<NotificationInbox> getNotifications() async => NotificationInbox(
        unreadCount: serverUnreadOverride ?? items.where((n) => !n.isRead).length,
        resultDate: DateTime(2026, 12, 15),
        daysRemaining: 7,
        examName: 'Pre-Board Exams',
        items: items,
      );

  @override
  Future<void> markNotificationRead(int notificationId) async {
    markedReadIds.add(notificationId);
    items = [for (final n in items) n.id == notificationId ? n.markedRead() : n];
  }

  @override
  Future<void> markAllNotificationsRead() async {
    markAllReadCalls++;
    items = [for (final n in items) n.markedRead()];
  }

  @override
  Future<List<TeacherAssignment>> getMyAssignments() async => [
        TeacherAssignment(
          id: 8,
          classId: 2,
          className: 'Class 8 - B',
          subjectName: 'Physics',
          maxMarks: 60,
          studentCount: 2,
          enteredCount: 1,
          isClassPublished: false,
        ),
        TeacherAssignment(
          id: 9,
          classId: 3,
          className: 'Class 9 - A',
          subjectName: 'Chemistry',
          maxMarks: 60,
          studentCount: 2,
          enteredCount: 2,
          submittedAt: DateTime(2026, 12, 8, 11),
          isClassPublished: false,
        ),
      ];

  @override
  Future<AssignmentMarks> getAssignmentMarks(int assignmentId) async => AssignmentMarks(
        assignment: (await getMyAssignments()).first,
        rows: const [
          MarkRow(studentId: 101, studentName: 'Ali Raza', rollNo: '01', obtained: 48),
          MarkRow(studentId: 102, studentName: 'Ayesha Noor', rollNo: '02', obtained: null),
        ],
        examName: 'Pre-Board Exams',
      );

  @override
  Future<ClassTracker> getClassTracker(int classId) async => ClassTracker(
        schoolClass: const SchoolClass(
          id: 2,
          gradeName: 'Class 8',
          section: 'B',
          classTeacherId: 3,
          classTeacherName: _longClassTeacherName,
          studentCount: 2,
          isPublished: false,
          subjects: [],
        ),
        subjects: [
          SubjectStatus(
            assignmentId: 99,
            teacherId: 7,
            subjectName: 'English',
            maxMarks: 100,
            teacherName: 'Teacher Ahsan',
            enteredCount: 2,
            studentCount: 2,
            submittedAt: DateTime(2026, 12, 8, 9),
          ),
          const SubjectStatus(
            assignmentId: 8,
            teacherId: 6,
            subjectName: 'Physics',
            maxMarks: 60,
            teacherName: 'Teacher Usman',
            enteredCount: 1,
            studentCount: 2,
            submittedAt: null,
          ),
        ],
        students: const [
          Student(id: 101, fullName: 'Ali Raza', rollNo: '01', classId: 2),
          Student(id: 102, fullName: 'Ayesha Noor', rollNo: '02', classId: 2),
        ],
        readiness: const [
          StudentReadiness(studentId: 101, fullName: 'Ali Raza', rollNo: '01', isReady: true, waitingOn: []),
          StudentReadiness(
            studentId: 102,
            fullName: 'Ayesha Noor',
            rollNo: '02',
            isReady: false,
            waitingOn: [
              WaitingOn(subjectName: 'Physics', teacherName: 'Teacher Usman', reason: 'not submitted yet'),
            ],
          ),
        ],
      );

  @override
  Future<List<SentReminder>> getSentReminders({int? classId}) async => [
        SentReminder(
          notificationId: 50,
          assignmentId: 8,
          classId: 2,
          className: 'Class 8 - B',
          subjectName: 'Physics',
          recipientUserId: 6,
          recipientName: 'Teacher Usman',
          sentAt: DateTime.utc(2026, 12, 8, 9),
          readAt: null,
          isRead: false,
          status: 'waiting',
        ),
      ];

  @override
  Future<ReportCard> getReportCard(int studentId) async => ReportCard.fromJson({
        'schoolName': 'SLS Montessori School and College',
        'classId': 2,
        'studentName': 'Ali Raza',
        'rollNo': '01',
        'className': 'Class 8 - B',
        'classTeacherName': 'Teacher Sania',
        'lines': [
          {'subjectName': 'English', 'maxMarks': 100, 'obtained': 82, 'isSubmitted': true},
          {'subjectName': 'Physics', 'maxMarks': 60, 'obtained': 49, 'isSubmitted': true},
        ],
        'totalObtained': 131,
        'totalMax': 160,
        'percentage': 81.9,
        'grade': 'A+',
        'isComplete': true,
        'isPublished': false,
        'canPrint': true,
        'canWriteReview': true,
        'examName': 'Pre-Board Exams',
        'resultDate': '2026-12-15',
        'aiReview': 'Ali Raza achieved strong marks across both English and Physics.',
        'aiReviewSource': 'ai',
        'aiReviewUpdatedAt': '2026-12-08T11:00:00Z',
        'aiReviewVersion': PerformanceReview.currentVersion,
        'aiReviewNeedsRefresh': false,
      });

  @override
  Future<ResultDateInfo> getResultDate() async => ResultDateInfo(
        resultDate: DateTime(2026, 12, 15),
        daysRemaining: 7,
        today: DateTime(2026, 12, 8),
        examName: 'Pre-Board Exams',
      );

  @override
  Future<SchoolOverview> getOverview() async => const SchoolOverview(
        sections: 4,
        students: 120,
        teachers: 14,
        cardsReady: 65,
        pendingSubjects: 3,
        classes: [
          SchoolClass(
            id: 2,
            gradeName: 'Class 8',
            section: 'B',
            classTeacherId: 3,
            classTeacherName: 'Teacher Sania',
            studentCount: 30,
            isPublished: false,
            subjects: [
              ClassSubject(
                assignmentId: 8,
                subjectId: 1,
                subjectName: 'Physics',
                maxMarks: 60,
                teacherId: 6,
                teacherName: 'Teacher Usman',
                isSubmitted: false,
              ),
            ],
          ),
        ],
      );

  @override
  Future<ClassStudents> getClassStudents(int classId) async => const ClassStudents(
        classId: 2,
        className: 'Class 8 - B',
        isPublished: false,
        students: [
          Student(id: 101, fullName: 'Ali Raza', rollNo: '01', classId: 2),
          Student(id: 102, fullName: 'Ayesha Noor', rollNo: '02', classId: 2),
        ],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used in ui_polish_test');
}

void main() {
  late _PolishFakeData fake;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    themeController.resetForTest(ThemeMode.system);
    fake = _PolishFakeData();
    dataService = fake;
  });

  tearDown(() {
    notificationCenter.stop();
    LocalAlerts.instance.resetForTest();
    themeController.resetForTest(ThemeMode.system);
  });

  Future<void> pumpThemed(
    WidgetTester t,
    Widget screen, {
    ThemeMode mode = ThemeMode.light,
    Size size = const Size(390, 844),
    double textScale = 1.0,
  }) async {
    await t.pumpWidget(const SizedBox.shrink());
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        darkTheme: buildDarkAppTheme(),
        themeMode: mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: screen,
      ),
    );
    await t.pumpAndSettle();
  }

  group('ThemeController persistence', () {
    test('defaults to system and persists dark, light, and system modes', () async {
      final controller = ThemeController();
      await controller.load();
      expect(controller.value, ThemeMode.system);

      await controller.setMode(ThemeMode.dark);
      expect(controller.value, ThemeMode.dark);
      final reloadedDark = ThemeController();
      await reloadedDark.load();
      expect(reloadedDark.value, ThemeMode.dark);

      await controller.setMode(ThemeMode.light);
      final reloadedLight = ThemeController();
      await reloadedLight.load();
      expect(reloadedLight.value, ThemeMode.light);

      await controller.setMode(ThemeMode.system);
      final reloadedSystem = ThemeController();
      await reloadedSystem.load();
      expect(reloadedSystem.value, ThemeMode.system);
    });
  });

  group('Distinct login logos', () {
    testWidgets('Staff login renders Staff logo; Admin login renders distinct Admin logo', (t) async {
      await t.pumpWidget(const StaffApp());
      await t.pumpAndSettle();
      expect(find.byKey(const Key('staffBrandLogo')), findsOneWidget);
      expect(find.byKey(const Key('adminBrandLogo')), findsNothing);
      expect(find.byIcon(Icons.school), findsNothing);
      expect(find.byKey(const Key('loginThemeButton')), findsOneWidget);

      await t.pumpWidget(const AdminApp());
      await t.pumpAndSettle();
      expect(find.byKey(const Key('adminBrandLogo')), findsOneWidget);
      expect(find.byKey(const Key('staffBrandLogo')), findsNothing);
      expect(find.byKey(const Key('loginThemeButton')), findsNothing);
    });
  });

  group('Notifications inbox polish', () {
    test('splitNotificationNote separates custom Note cleanly', () {
      final withNote = splitNotificationNote(
        'Teacher Sania is waiting for your Physics marks. Note: Please upload before Friday.',
      );
      expect(withNote.body, 'Teacher Sania is waiting for your Physics marks.');
      expect(withNote.note, 'Please upload before Friday.');

      final withoutNote = splitNotificationNote('Pending subjects: Physics.');
      expect(withoutNote.body, 'Pending subjects: Physics.');
      expect(withoutNote.note, isNull);
    });

    testWidgets('removes Result Date strip & repetitive alerts-on banner while showing readable Note and actions',
        (t) async {
      LocalAlerts.instance.permissionOverrideForTest = true;
      await LocalAlerts.instance.enable();
      await pumpThemed(t, const NotificationsScreen());

      // Clutter removed
      expect(find.textContaining('Result Date:'), findsNothing);
      expect(find.text('Pop-up alerts are on.'), findsNothing);
      expect(find.text('Browser alerts are on.'), findsNothing);

      // Separated note callout + actions preserved
      expect(find.text('Note'), findsOneWidget);
      expect(find.text('Please finalize before 2:00 PM today.'), findsOneWidget);
      expect(find.text('Mark as read'), findsOneWidget);
      expect(find.text('Open marks'), findsOneWidget);
      expect(find.text('My subjects'), findsOneWidget);

      await t.tap(find.text('Mark as read'));
      await t.pumpAndSettle();
      expect(fake.markedReadIds, [10]);
      expect(find.text('Read'), findsNWidgets(2));
    });

    testWidgets('hides deadline_daily and adjusts unreadCount once while retaining 1-week, urgent & teacher reminders',
        (t) async {
      fake.items = [
        AppNotification(
          id: 10,
          type: AppNotification.classTeacherReminder,
          title: 'Marks Reminder — Class 8 - B (Physics)',
          message: 'Teacher Sania is waiting for your Physics marks.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 8, 10),
          senderName: 'Teacher Sania',
          assignmentId: 8,
        ),
        AppNotification(
          id: 11,
          type: AppNotification.deadlineDaily,
          title: 'Daily Reminder: 5 days left - Final Term',
          message: 'Daily Reminder: 5 days left to submit marks.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 8, 9),
        ),
        AppNotification(
          id: 12,
          type: AppNotification.deadlineOneWeek,
          title: 'Result Date in 1 week - Final Term',
          message: 'Result is in 1 week.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 6, 9),
        ),
        AppNotification(
          id: 13,
          type: AppNotification.deadlineUrgent,
          title: 'URGENT: Result Date in 1 day - Final Term',
          message: 'Submit your marks immediately.',
          isUrgent: true,
          isRead: false,
          createdAt: DateTime(2026, 12, 8, 11),
        ),
      ];
      fake.serverUnreadOverride = 4;

      await notificationCenter.refresh();
      expect(notificationCenter.unreadCount, 3);
      expect(notificationCenter.inbox.items.map((n) => n.id), [10, 12, 13]);

      // Repeat refresh must normalize from raw server payload without double-subtracting.
      await notificationCenter.refresh();
      expect(notificationCenter.unreadCount, 3);

      LocalAlerts.instance.permissionOverrideForTest = true;
      await LocalAlerts.instance.enable();
      await pumpThemed(t, const NotificationsScreen());

      expect(find.textContaining('Daily Reminder'), findsNothing);
      expect(find.text('Unread (3)'), findsOneWidget);
      expect(find.text('Marks Reminder — Class 8 - B (Physics)'), findsOneWidget);
      expect(find.text('Result Date in 1 week - Final Term'), findsOneWidget);
      expect(find.text('URGENT: Result Date in 1 day - Final Term'), findsOneWidget);
    });
  });

  group('My Class grouping and ordering', () {
    testWidgets('renders Summary -> Needs action -> Submitted subjects -> Waiting -> Ready students',
        (t) async {
      await pumpThemed(
        t,
        const ClassTrackerScreen(classId: 2, isClassTeacher: true),
        size: const Size(390, 1400),
      );

      final summaryY = t.getTopLeft(find.text('Class 8 - B')).dy;
      final needsActionY = t.getTopLeft(find.byKey(const Key('subjectsNeedsActionHeading'))).dy;
      final submittedY = t.getTopLeft(find.byKey(const Key('subjectsSubmittedHeading'))).dy;
      final waitingY = t.getTopLeft(find.byKey(const Key('studentsWaitingHeading'))).dy;
      final readyY = t.getTopLeft(find.byKey(const Key('studentsReadyHeading'))).dy;

      expect(summaryY, lessThan(needsActionY));
      expect(needsActionY, lessThan(submittedY));
      expect(submittedY, lessThan(waitingY));
      expect(waitingY, lessThan(readyY));

      expect(find.text('Waiting to be marked read'), findsOneWidget);
      expect(find.text('Notify'), findsOneWidget);
      expect(find.text('View incomplete card'), findsOneWidget);
      expect(find.text('View / Print Result Card'), findsOneWidget);
    });
  });

  group('Dark mode & Drawer Appearance control', () {
    testWidgets('AppDrawer theme selector switches themeController mode', (t) async {
      await pumpThemed(t, const TeacherDashboard(), mode: ThemeMode.light);
      expect(themeController.value, ThemeMode.system);

      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('themeModeSelector')), findsOneWidget);

      await t.tap(find.text('Dark'));
      await t.pumpAndSettle();
      expect(themeController.value, ThemeMode.dark);

      await t.tap(find.text('Light'));
      await t.pumpAndSettle();
      expect(themeController.value, ThemeMode.light);
    });

    testWidgets('all key Staff screens render cleanly in Dark Mode with quiet review source label', (t) async {
      final marks = await fake.getAssignmentMarks(8);
      final screens = <Widget>[
        const StaffLoginScreen(),
        const TeacherDashboard(),
        const NotificationsScreen(),
        const ClassTrackerScreen(classId: 2, isClassTeacher: true),
        const MarksEntryScreen(assignmentId: 8),
        ReviewMarksScreen(
          assignment: marks.assignment,
          rows: marks.rows,
          marks: const {101: 48, 102: null},
          examName: 'Pre-Board Exams',
        ),
        const ReportCardView(studentId: 101),
        const ManageStudentsScreen(),
        const ChangePasswordScreen(forced: true),
        const ChangePasswordScreen(forced: false),
      ];

      for (final screen in screens) {
        await pumpThemed(t, screen, mode: ThemeMode.dark);
        expect(t.takeException(), isNull, reason: 'Dark mode threw on ${screen.runtimeType}');
      }

      // ReportCardView uses quiet reviewSource without sparkle icon
      await pumpThemed(t, const ReportCardView(studentId: 101), mode: ThemeMode.dark);
      expect(find.byKey(const Key('reviewSource')), findsOneWidget);
      expect(find.text('AI Review'), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome), findsNothing);
      expect(find.byIcon(Icons.auto_awesome_outlined), findsNothing);

      // VP Dashboard in dark mode
      fake.user = _vpUser;
      await pumpThemed(t, const VpDashboard(), mode: ThemeMode.dark);
      expect(t.takeException(), isNull);
    });
  });

  group('Narrow phone (320 px / 390 px) & large text (1.35x)', () {
    for (final width in [320.0, 390.0]) {
      testWidgets('Staff screens have zero overflow at ${width.toInt()} px and 1.35x text scale', (t) async {
        final size = Size(width, 844);
        final teacherScreens = <Widget>[
          const StaffLoginScreen(),
          const TeacherDashboard(),
          const NotificationsScreen(),
          const ClassTrackerScreen(classId: 2, isClassTeacher: true),
          const MarksEntryScreen(assignmentId: 8),
        ];

        for (final screen in teacherScreens) {
          fake.user = _classTeacher;
          await pumpThemed(t, screen, size: size, textScale: 1.35);
          expect(t.takeException(), isNull, reason: '${screen.runtimeType} overflowed at ${width.toInt()} px');
        }

        // Open drawer at 320 px & 1.35x text scale to verify Appearance SegmentedButton fits cleanly
        await pumpThemed(t, const TeacherDashboard(), size: size, textScale: 1.35);
        await t.tap(find.byTooltip('Open navigation menu'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);

        fake.user = _vpUser;
        await pumpThemed(t, const VpDashboard(), size: size, textScale: 1.35);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('Notifications & VP AppBars keep full readable titles at 320 px and 1.35x text scale', (t) async {
      await pumpThemed(t, const NotificationsScreen(), size: const Size(320, 844), textScale: 1.35);
      expect(t.takeException(), isNull);
      expect(find.text('Notifications'), findsOneWidget);
      final markAllBtn = t.widget<IconButton>(find.byKey(const Key('markAllReadButton')));
      expect(markAllBtn.tooltip, 'Mark all read');
      await t.tap(find.byKey(const Key('markAllReadButton')));
      await t.pumpAndSettle();
      expect(fake.markAllReadCalls, 1);

      fake.user = _vpUser;
      await pumpThemed(t, const VpDashboard(), size: const Size(320, 844), textScale: 1.35);
      expect(t.takeException(), isNull);
      expect(find.text('VP Overview'), findsOneWidget);
      expect(find.byTooltip('Refresh'), findsOneWidget);

      await pumpThemed(t, const VpDashboard(), size: const Size(390, 844), textScale: 1.0);
      expect(find.text('Principal / VP Overview'), findsOneWidget);
    });
  });

  group('In-app Privacy Policy access', () {
    testWidgets('Staff login shows Privacy Policy and opens dialog cleanly at 320 px / 1.35x', (t) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await pumpThemed(t, const StaffLoginScreen(), mode: mode, size: const Size(320, 640), textScale: 1.35);
        expect(t.takeException(), isNull);

        final btn = find.byKey(const Key('loginPrivacyPolicyButton'));
        expect(btn, findsOneWidget);
        await t.ensureVisible(btn);
        await t.tap(btn);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);

        expect(find.byKey(const Key('privacyPolicyDialog')), findsOneWidget);
        expect(
          find.text('https://ibrahim-malik-05.github.io/School-Grading-App/privacy-policy.html'),
          findsOneWidget,
        );
        expect(find.textContaining('ibrahimmalik5605@gmail.com'), findsOneWidget);
        expect(find.textContaining('Real student records never leave'), findsOneWidget);
        expect(find.byKey(const Key('openPrivacyPolicyUrlButton')), findsOneWidget);

        await t.tap(find.text('Close'));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('privacyPolicyDialog')), findsNothing);
      }
    });

    testWidgets('Staff AppDrawer exposes Privacy Policy tile and opens dialog', (t) async {
      await pumpThemed(t, const TeacherDashboard(), size: const Size(320, 844), textScale: 1.35);
      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();

      final tile = find.byKey(const Key('drawerPrivacyPolicyTile'));
      expect(tile, findsOneWidget);
      await t.ensureVisible(tile);
      await t.tap(tile);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      expect(find.byKey(const Key('privacyPolicyDialog')), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('privacyPolicyDialog')), findsNothing);
    });
  });
}
