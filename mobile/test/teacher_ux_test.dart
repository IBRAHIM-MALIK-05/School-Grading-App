// test/teacher_ux_test.dart
// Widget tests for the subject teacher's screens, with a FAKE data service (no API needed):
//  - Marks Entry: "Unsaved changes", Stay / Discard on Back (button, system Back / gesture,
//    the web browser's Back button), the browser's "Leave site?" warning while marks are unsaved,
//    a failed save keeps the typed marks, a confirmed save updates the badge, a reload after
//    "Save Progress" does not overwrite marks typed meanwhile, invalid marks, next-field
//    keyboard, final submit
//  - Notifications: "Open marks" (only my own subject), "My subjects", "Mark as read";
//    the card and the bell change only when the server confirms (a failed request says why),
//    and an older GET /notifications that answers late never overwrites a newer one
//    (polling, opening Notifications, Mark as read, Mark all read)
//  - Two people at once: the class is published while marks are being edited (the teacher is
//    told what was not saved, then sees the locked marks); My Class refreshes when its tab /
//    screen becomes active again and shows when it was last updated (no polling)
//  - The 5 badges at 320 px
// Run:  flutter test test/teacher_ux_test.dart

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/app_portal.dart';
import 'package:school_grading_app/models/app_notification.dart';
import 'package:school_grading_app/screens/auth/staff_login_screen.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/assignment.dart';
import 'package:school_grading_app/models/class_tracker.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/models/school_class.dart';
import 'package:school_grading_app/models/student.dart';
import 'package:school_grading_app/models/submission_state.dart';
import 'package:school_grading_app/screens/shared/class_tracker_screen.dart';
import 'package:school_grading_app/screens/teacher/marks_entry.dart';
import 'package:school_grading_app/screens/teacher/notifications_screen.dart';
import 'package:school_grading_app/screens/teacher/teacher_dashboard.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/services/leave_page_warning.dart';
import 'package:school_grading_app/services/local_alerts.dart';
import 'package:school_grading_app/services/notification_center.dart';
import 'package:school_grading_app/services/push_service.dart';
import 'package:school_grading_app/widgets/app_theme.dart';
import 'package:school_grading_app/widgets/notification_bell.dart';
import 'package:school_grading_app/widgets/status_chip.dart';

class _FakePushBridge implements PushBridge {
  bool permissionGranted = true;
  String? token = 'fake-fcm-token-123';
  int? initialNotificationId;
  int initialIdCalls = 0;
  final tokenRefreshController = StreamController<String>.broadcast();
  final foregroundController = StreamController<IncomingPushMessage>.broadcast();
  final openedController = StreamController<int?>.broadcast();

  @override
  Future<bool> requestPermission() async => permissionGranted;

  @override
  Future<String?> getToken() async => token;

  @override
  Stream<String> get onTokenRefresh => tokenRefreshController.stream;

  @override
  Stream<IncomingPushMessage> get onForegroundMessage => foregroundController.stream;

  @override
  Stream<int?> get onMessageOpenedApp => openedController.stream;

  @override
  Future<int?> getInitialNotificationId() async {
    initialIdCalls++;
    return initialNotificationId;
  }
}

// ---------------------------------------------------------------- fake data service
class FakeData implements DataService {
  AppUser? userOverride =
      const AppUser(id: 4, fullName: 'Teacher Usman', loginId: 'usman@school.com', role: 'teacher');

  @override
  AppUser? get currentUser => userOverride;

  @override
  void logout() {
    userOverride = null;
  }

  late AssignmentMarks marks; // what GET /assignments/{id}/marks returns
  Completer<AssignmentMarks>? holdNextLoad; // set = the next load waits until completed
  Object? saveError; // set = PUT /assignments/{id}/marks fails
  final saves = <(Map<int, int?>, bool)>[]; // (marks, submit) of every CONFIRMED save
  int loads = 0;

  List<TeacherAssignment> mine = [];
  List<AppNotification> items = [];
  final readIds = <int>[];

  @override
  Future<AssignmentMarks> getAssignmentMarks(int assignmentId) async {
    loads++;
    final hold = holdNextLoad;
    if (hold != null) {
      holdNextLoad = null;
      return hold.future;
    }
    return marks;
  }

  @override
  Future<void> saveMarks(int assignmentId, Map<int, int?> marksByStudentId,
      {required bool submit, String? examName}) async {
    if (saveError != null) throw saveError!;
    saves.add((Map.of(marksByStudentId), submit));
    marks = AssignmentMarks(
      assignment: marks.assignment.afterSave(marksByStudentId, submit: submit),
      rows: [
        for (final r in marks.rows)
          MarkRow(
              studentId: r.studentId,
              studentName: r.studentName,
              rollNo: r.rollNo,
              obtained: marksByStudentId[r.studentId]),
      ],
    );
  }

  @override
  Future<List<TeacherAssignment>> getMyAssignments() async => mine;

  // My Class (GET /classes/{id}/tracker)
  late ClassTracker tracker;
  Completer<ClassTracker>? holdNextTracker; // set = the next load waits until completed
  Object? trackerError; // set = the next loads fail
  int trackerLoads = 0;

  @override
  Future<ClassTracker> getClassTracker(int classId) async {
    trackerLoads++;
    final hold = holdNextTracker;
    if (hold != null) {
      holdNextTracker = null;
      return hold.future;
    }
    if (trackerError != null) throw trackerError!;
    return tracker;
  }

  @override
  Future<ReportCard> getReportCard(int studentId) async =>
      throw AppException(404, 'Not needed by these tests.');

  // Notifications. By default every GET answers at once with `items` (the server's state).
  // holdGets = true: each GET waits in heldGets until the test answers it, in any order.
  bool holdGets = false;
  final heldGets = <Completer<NotificationInbox>>[];
  int getNotificationsCalls = 0;
  Object? readError; // set = PUT /notifications/{id}/read fails
  Completer<void>? holdRead; // set = the next PUT /notifications/{id}/read waits until completed
  Object? readAllError; // set = PUT /notifications/read-all fails
  int readAllCalls = 0;

  NotificationInbox get serverInbox => inboxOf(items);

  @override
  Future<NotificationInbox> getNotifications() async {
    getNotificationsCalls++;
    if (!holdGets) return serverInbox;
    final answer = Completer<NotificationInbox>();
    heldGets.add(answer);
    return answer.future;
  }

  @override
  Future<void> markNotificationRead(int notificationId) async {
    final hold = holdRead;
    if (hold != null) {
      holdRead = null;
      await hold.future;
    }
    if (readError != null) throw readError!;
    readIds.add(notificationId);
    items = [for (final n in items) n.id == notificationId ? n.markedRead() : n];
  }

  @override
  Future<void> markAllNotificationsRead() async {
    readAllCalls++;
    if (readAllError != null) throw readAllError!;
    items = [for (final n in items) n.markedRead()];
  }

  final reminders = <(int, String?)>[];
  Object? reminderError;
  String reminderReply = 'Reminder sent to Teacher Usman for Physics.';
  List<SentReminder> sentReminders = [];
  int sentRemindersCalls = 0;
  final registeredDevices = <(int?, String)>[];
  final unregisteredDevices = <(int?, String)>[];
  Object? unregisterError;

  @override
  Future<List<SentReminder>> getSentReminders({int? classId}) async {
    sentRemindersCalls++;
    return sentReminders;
  }

  @override
  Future<void> registerDeviceToken(String token, {String platform = 'android'}) async {
    registeredDevices.add((currentUser?.id, token));
  }

  @override
  Future<void> unregisterDeviceToken(String token) async {
    if (unregisterError != null) throw unregisterError!;
    unregisteredDevices.add((currentUser?.id, token));
  }

  @override
  Future<ResultDateInfo> getResultDate() async =>
      ResultDateInfo(today: DateTime(2026, 12, 8), examName: 'Final Term');

  @override
  Future<String> sendReminder(int assignmentId, String? message) async {
    if (reminderError != null) throw reminderError!;
    reminders.add((assignmentId, message));
    return reminderReply;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used by these tests');
}

// ---------------------------------------------------------------- test data
// What GET /api/notifications returns for these notifications
NotificationInbox inboxOf(List<AppNotification> list) =>
    NotificationInbox(unreadCount: list.where((n) => !n.isRead).length, items: List.of(list));

TeacherAssignment physics8B(
        {int entered = 0, DateTime? submittedAt, bool published = false, int id = 8}) =>
    TeacherAssignment(
      id: id,
      classId: 2,
      className: 'Class 8 - B',
      subjectName: 'Physics',
      maxMarks: 60,
      studentCount: 30,
      enteredCount: entered,
      submittedAt: submittedAt,
      isClassPublished: published,
    );

// 30 students; `saved` = marks already saved for the first students
AssignmentMarks thirtyStudents(
        {List<int> saved = const [], DateTime? submittedAt, bool published = false}) =>
    AssignmentMarks(
      assignment:
          physics8B(entered: saved.length, submittedAt: submittedAt, published: published),
      rows: [
        for (var i = 1; i <= 30; i++)
          MarkRow(
            studentId: 100 + i,
            studentName: 'Student $i',
            rollNo: i.toString().padLeft(2, '0'),
            obtained: i <= saved.length ? saved[i - 1] : null,
          ),
      ],
    );

late FakeData fake;

// A home screen with a button that opens `screen` (so Back has somewhere to go)
Future<void> openFromHome(WidgetTester t, Widget screen, {Size size = const Size(390, 844)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)),
            child: const Text('HOME'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('HOME'));
  await t.pumpAndSettle();
}

Future<void> openMarks(WidgetTester t, {Size size = const Size(390, 844)}) =>
    openFromHome(t, const MarksEntryScreen(assignmentId: 8), size: size);

// On the web, the browser's Back button reaches the app as this message
// ("popRoute" on the flutter/navigation channel), the same one Android Back sends
Future<void> browserBack(WidgetTester t, {bool settle = true}) async {
  final message = const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute'));
  await t.binding.defaultBinaryMessenger
      .handlePlatformMessage(SystemChannels.navigation.name, message, (_) {});
  if (settle) await t.pumpAndSettle();
}

Finder box(int index) => find.byType(TextField).at(index);
String boxText(WidgetTester t, int index) => t.widget<TextField>(box(index)).controller!.text;
bool onHome() => find.text('HOME').evaluate().isNotEmpty;

void main() {
  setUp(() {
    fake = FakeData();
    dataService = fake;
  });
  tearDown(() {
    notificationCenter.stop();
    pushService.resetForTest();
    LocalAlerts.instance.onShowForTest = null;
    LocalAlerts.instance.permissionOverrideForTest = null;
    LocalAlerts.instance.activeIdsOverrideForTest = null;
  });

  group('Marks Entry - unsaved changes and status', () {
    testWidgets('typing a mark shows "Unsaved changes"; typing the saved mark back clears it',
        (t) async {
      fake.marks = thirtyStudents(saved: [55]);
      await openMarks(t);
      expect(find.text('Saved draft'), findsOneWidget);
      expect(find.text('Unsaved changes'), findsNothing);

      await t.enterText(box(0), '50');
      await t.pump();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(find.text('Saved draft'), findsNothing, reason: 'no "Saved" while edits are not saved');
      expect(find.textContaining('Use Save Progress or Review & Submit'), findsOneWidget);

      await t.enterText(box(0), '55');
      await t.pump();
      expect(find.text('Saved draft'), findsOneWidget);
      expect(find.text('Unsaved changes'), findsNothing);
    });

    testWidgets('a final-submitted subject shows "Unsaved changes" (not "Final submitted") after an edit',
        (t) async {
      fake.marks = thirtyStudents(saved: List.filled(30, 40), submittedAt: DateTime(2026, 12, 6));
      await openMarks(t);
      expect(find.text('Final submitted'), findsOneWidget);
      expect(find.textContaining('You can still correct marks'), findsOneWidget);

      await t.enterText(box(1), '41');
      await t.pump();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(find.text('Final submitted'), findsNothing);
      expect(find.textContaining('You can still correct marks'), findsNothing);
    });

    testWidgets('Save Progress: badge changes only after the API confirms', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      expect(find.text('Not started'), findsOneWidget);

      await t.enterText(box(0), '45');
      await t.tap(find.text('Save Progress'));
      await t.pumpAndSettle();
      expect(fake.saves.single.$2, isFalse);
      expect(fake.saves.single.$1[101], 45);
      expect(find.text('Saved draft'), findsOneWidget);
      expect(find.text('Unsaved changes'), findsNothing);
      expect(boxText(t, 0), '45');
    });

    testWidgets('a reload after Save Progress does not overwrite marks typed while it loads',
        (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      final reload = Completer<AssignmentMarks>();
      fake.holdNextLoad = reload;

      await t.enterText(box(0), '45');
      await t.tap(find.text('Save Progress'));
      await t.pump(); // save confirmed, reload now waiting
      await t.pump();
      expect(find.text('Saved draft'), findsOneWidget);

      await t.enterText(box(1), '33'); // typed DURING the reload
      await t.pump();
      expect(find.text('Unsaved changes'), findsOneWidget);

      reload.complete(fake.marks); // the server's answer: Student 2 still has no mark
      await t.pumpAndSettle();
      expect(boxText(t, 0), '45');
      expect(boxText(t, 1), '33', reason: 'the reload must not wipe the new mark');
      expect(find.text('Unsaved changes'), findsOneWidget);
    });

    testWidgets('a failed save keeps every typed mark and stays "Unsaved changes"', (t) async {
      fake.marks = thirtyStudents();
      fake.saveError = AppException(0, 'Cannot reach the server. Check your internet connection.');
      await openMarks(t);

      await t.enterText(box(0), '45');
      await t.enterText(box(1), '52');
      await t.tap(find.text('Save Progress'));
      await t.pumpAndSettle();

      expect(find.text('Cannot reach the server. Check your internet connection.'), findsOneWidget);
      expect(boxText(t, 0), '45');
      expect(boxText(t, 1), '52');
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(fake.saves, isEmpty);

      // still protected: Back asks before throwing the marks away
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
    });

    testWidgets('an invalid mark above maxMarks is blocked with a clear display message and valid marks save',
        (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      await t.enterText(box(0), '75'); // max is 60 -> blocked with explicit feedback
      await t.pumpAndSettle();
      expect(boxText(t, 0), isEmpty);
      expect(find.byKey(const Key('limitNotice_101')), findsOneWidget);
      expect(find.text('You entered 75 — max marks are 60.'), findsOneWidget);
      expect(find.text('Cannot enter more than 60 marks.'), findsOneWidget);
      expect(fake.saves, isEmpty);

      // entering a valid mark <= 60 clears the limit notice and saves
      await t.enterText(box(0), '44');
      await t.pump();
      expect(find.byKey(const Key('limitNotice_101')), findsNothing);
      expect(boxText(t, 0), '44');
      await t.tap(find.text('Save Progress'));
      await t.pumpAndSettle();
      expect(fake.saves.single.$1[101], 44);
    });

    testWidgets('Next on the keyboard moves to the next student', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      await t.tap(box(0));
      await t.enterText(box(0), '45');
      await t.testTextInput.receiveAction(TextInputAction.next);
      await t.pump();
      expect(t.widget<EditableText>(find.byType(EditableText).at(1)).focusNode.hasFocus, isTrue);
    });

    testWidgets('final submit: Review -> Confirm sends submit=true and closes the screen',
        (t) async {
      fake.marks = thirtyStudents(saved: List.filled(30, 40));
      await openMarks(t);
      await t.enterText(box(0), '58'); // one correction, then submit
      await t.pump();

      await t.tap(find.text('Review & Submit Marks'));
      await t.pumpAndSettle();
      expect(find.text('Review marks before submitting'), findsOneWidget);
      await t.tap(find.text('Confirm & Final Submit'));
      await t.pumpAndSettle();

      expect(fake.saves.single.$2, isTrue);
      expect(fake.saves.single.$1[101], 58);
      expect(find.text('Leave without saving?'), findsNothing, reason: 'saved = no question');
      expect(onHome(), isTrue);
    });
  });

  group('Marks Entry - leaving with unsaved changes', () {
    testWidgets('AppBar Back: Stay keeps the marks, Discard leaves', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      await t.enterText(box(0), '45');
      await t.pump();

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await t.tap(find.text('Stay'));
      await t.pumpAndSettle();
      expect(onHome(), isFalse);
      expect(boxText(t, 0), '45');

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(onHome(), isTrue);
      expect(fake.saves, isEmpty);
    });

    testWidgets('system Back / back gesture asks too', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      await t.enterText(box(0), '45');
      await t.pump();

      await t.binding.handlePopRoute(); // what Android Back and the back gesture send
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await t.tap(find.text('Stay'));
      await t.pumpAndSettle();
      expect(onHome(), isFalse);
      expect(boxText(t, 0), '45');
    });

    testWidgets('web browser Back: one question, Back again = Stay, Discard leaves', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      await t.enterText(box(0), '45');
      await t.pump();

      await browserBack(t);
      expect(find.text('Leave without saving?'), findsOneWidget);
      // Back again while asking closes the question only: same as Stay
      await browserBack(t);
      expect(find.text('Leave without saving?'), findsNothing);
      expect(onHome(), isFalse);
      expect(boxText(t, 0), '45');

      await browserBack(t);
      await t.tap(find.text('Stay'));
      await t.pumpAndSettle();
      expect(onHome(), isFalse);
      expect(boxText(t, 0), '45');
      expect(find.text('Unsaved changes'), findsWidgets);

      await browserBack(t);
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(onHome(), isTrue);
      expect(find.text('Leave without saving?'), findsNothing);
      expect(fake.saves, isEmpty);
    });

    testWidgets('quick browser Back presses never leave with unsaved marks', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      await t.enterText(box(0), '45');
      await t.pump();

      // Each press is its own browser event, so a frame is drawn in between
      for (var press = 1; press <= 4; press++) {
        await browserBack(t, settle: false);
        await t.pump();
        // odd presses ask, even presses close the question (= Stay); never 2 questions
        expect(find.text('Leave without saving?'), press.isOdd ? findsOneWidget : findsNothing);
      }
      await t.pumpAndSettle();
      expect(onHome(), isFalse);
      expect(boxText(t, 0), '45');
    });

    testWidgets('browser "Leave site?" warning is on only while marks are unsaved', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      expect(leavePageWarning.enabled, isFalse);

      await t.enterText(box(0), '45');
      await t.pump();
      expect(leavePageWarning.enabled, isTrue);

      // typing the saved value back = nothing unsaved
      await t.enterText(box(0), '');
      await t.pump();
      expect(leavePageWarning.enabled, isFalse);

      // a failed save keeps it on
      await t.enterText(box(0), '45');
      fake.saveError = AppException(0, 'Cannot reach the server.');
      await t.tap(find.text('Save Progress'));
      await t.pumpAndSettle();
      expect(leavePageWarning.enabled, isTrue);

      // a confirmed save turns it off
      fake.saveError = null;
      await t.tap(find.text('Save Progress'));
      await t.pumpAndSettle();
      expect(leavePageWarning.enabled, isFalse);

      // Discard (leaving the screen) turns it off too
      await t.enterText(box(1), '30');
      await t.pump();
      expect(leavePageWarning.enabled, isTrue);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(onHome(), isTrue);
      expect(leavePageWarning.enabled, isFalse);
    });

    testWidgets('no changes (or all saved): Back leaves at once', (t) async {
      fake.marks = thirtyStudents();
      await openMarks(t);
      await t.enterText(box(0), '45');
      await t.tap(find.text('Save Progress'));
      await t.pumpAndSettle();

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsNothing);
      expect(onHome(), isTrue);
    });
  });

  group('Narrow phone (320 px)', () {
    testWidgets('marks screen with "Unsaved changes" has no overflow', (t) async {
      fake.marks = thirtyStudents(saved: [55]);
      await openMarks(t, size: const Size(320, 640));
      await t.enterText(box(0), '50');
      await t.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('the 5 badges have different words AND icons and fit at 320 px', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Wrap(children: [for (final s in MarksStatus.values) StatusChip.marks(s)]),
        ),
      ));
      final chips = MarksStatus.values.map(StatusChip.marks).toList();
      expect(chips.map((c) => c.label).toSet(),
          {'Not started', 'Unsaved changes', 'Saved draft', 'Final submitted', 'Published'});
      expect(chips.map((c) => c.icon).toSet().length, 5, reason: 'not only colour');
      for (final c in chips) {
        expect(t.getSize(find.text(c.label)).width, lessThan(320 - 32));
      }
      expect(t.takeException(), isNull);
    });
  });

  group('Notifications', () {
    final reminder = AppNotification(
      id: 1,
      type: 'class_teacher_reminder',
      title: 'Marks Reminder — Class 8 - B (Physics)',
      message: 'Teacher Sania is waiting for your Physics marks.',
      isUrgent: false,
      isRead: false,
      createdAt: DateTime(2026, 12, 6, 10),
      senderName: 'Teacher Sania',
      assignmentId: 8,
    );
    final daily = AppNotification(
      id: 2,
      type: 'deadline_one_week',
      title: 'Result Date in 1 week',
      message: 'Pending: Physics (Class 8 - B).',
      isUrgent: false,
      isRead: false,
      createdAt: DateTime(2026, 12, 6, 9),
    );

    Future<void> openNotifications(WidgetTester t) async {
      await openFromHome(t, const NotificationsScreen());
      await t.pumpAndSettle();
    }

    testWidgets('Class Teacher reminder -> "Open marks" opens MY marks screen and marks it read',
        (t) async {
      fake.items = [reminder];
      fake.mine = [physics8B()];
      fake.marks = thirtyStudents();
      await openNotifications(t);

      await t.tap(find.text('Open marks'));
      await t.pumpAndSettle();
      expect(find.text('Class 8 - B • Physics'), findsOneWidget);
      expect(fake.readIds, contains(1));
    });

    testWidgets('reminder for a subject that is no longer mine: message, no marks screen',
        (t) async {
      fake.items = [reminder];
      fake.mine = [physics8B(id: 3)]; // only 8-A Physics is mine now
      fake.marks = thirtyStudents();
      await openNotifications(t);

      await t.tap(find.text('Open marks'));
      await t.pumpAndSettle();
      expect(find.textContaining('no longer assigned to you'), findsOneWidget);
      expect(find.text('Class 8 - B • Physics'), findsNothing);
      expect(fake.loads, 0, reason: 'the marks were never requested');
    });

    testWidgets('Result Date reminder -> "My subjects" goes back to the subject list', (t) async {
      fake.items = [daily];
      await openNotifications(t);
      expect(find.text('Open marks'), findsNothing);

      await t.tap(find.text('My subjects'));
      await t.pumpAndSettle();
      expect(onHome(), isTrue);
      expect(fake.readIds, contains(2));
    });

    testWidgets('"Mark as read" marks only that notification and shows "Read"', (t) async {
      fake.items = [reminder, daily];
      await openNotifications(t);
      expect(find.text('Mark as read'), findsNWidgets(2));

      await t.tap(find.text('Mark as read').first);
      await t.pumpAndSettle();
      expect(fake.readIds, [1]);
      expect(find.text('Read'), findsOneWidget);
      expect(find.text('Mark as read'), findsOneWidget);
      expect(onHome(), isFalse, reason: 'marking read does not navigate');
    });

    // ------------------------------------------------ the card and the bell follow the server
    group('server-confirmed state', () {
      final older = [daily]; // the server before the Class Teacher's reminder arrived
      final newer = [reminder, daily]; // the server after it

      // A teacher home with the bell in the AppBar; the bell opens the Notifications screen
      Future<void> homeWithBell(WidgetTester t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            appBar: AppBar(actions: const [NotificationBell()]),
            body: const Center(child: Text('HOME')),
          ),
        ));
      }

      Future<void> openBell(WidgetTester t) async {
        await t.tap(find.byType(NotificationBell));
        await t.pumpAndSettle();
      }

      // The number on the bell (0 = no badge), also while the Notifications screen covers it
      int bell(WidgetTester t) {
        final badge = t.widget<Badge>(find.descendant(
            of: find.byType(NotificationBell, skipOffstage: false),
            matching: find.byType(Badge, skipOffstage: false)));
        return badge.isLabelVisible ? int.parse((badge.label! as Text).data!) : 0;
      }

      // Answer the i-th GET that is waiting
      Future<void> answer(WidgetTester t, int i, NotificationInbox inbox) async {
        fake.heldGets[i].complete(inbox);
        await t.pumpAndSettle();
      }

      final offline = AppException(
          0, 'Cannot connect to the server. Check your internet connection and try again.');

      testWidgets('a failed "Mark as read" keeps the card and the bell unread and says why',
          (t) async {
        fake.items = newer;
        fake.readError = offline;
        await homeWithBell(t);
        await openBell(t);
        expect(bell(t), 2);

        await t.tap(find.text('Mark as read').first);
        await t.pumpAndSettle();
        expect(find.text('Mark as read'), findsNWidgets(2));
        expect(find.text('Read'), findsNothing);
        expect(find.text('Unread (2)'), findsOneWidget);
        expect(bell(t), 2);
        expect(find.textContaining('Not marked as read'), findsOneWidget);
        expect(find.textContaining('Cannot connect to the server'), findsOneWidget);

        // Connection back: the same button works
        fake.readError = null;
        await t.tap(find.text('Mark as read').first);
        await t.pumpAndSettle();
        expect(find.text('Read'), findsOneWidget);
        expect(find.text('Unread (1)'), findsOneWidget);
        expect(bell(t), 1);
      });

      testWidgets('"Mark as read" changes the card and the bell only when the server confirms',
          (t) async {
        fake.items = newer;
        await homeWithBell(t);
        await openBell(t);
        final confirm = fake.holdRead = Completer<void>();

        await t.tap(find.text('Mark as read').first);
        await t.pump();
        expect(find.text('Mark as read'), findsNWidgets(2), reason: 'the server has not answered');
        expect(bell(t), 2);

        confirm.complete();
        await t.pumpAndSettle();
        expect(find.text('Read'), findsOneWidget);
        expect(bell(t), 1);
      });

      testWidgets('a failed "Mark all read" changes nothing and says why', (t) async {
        fake.items = newer;
        fake.readAllError = offline;
        await homeWithBell(t);
        await openBell(t);

        await t.tap(find.text('Mark all read'));
        await t.pumpAndSettle();
        expect(find.text('Mark as read'), findsNWidgets(2));
        expect(bell(t), 2);
        expect(find.textContaining('Not marked as read'), findsOneWidget);
        expect(find.textContaining('Cannot connect to the server'), findsOneWidget);
      });

      testWidgets('polling: an older answer that arrives last does not overwrite the newer one',
          (t) async {
        await homeWithBell(t);
        fake.holdGets = true;
        notificationCenter.start(); // GET 0, at login
        await t.pump(NotificationCenter.pollEvery); // GET 1, 30 seconds later
        expect(fake.heldGets, hasLength(2));

        await answer(t, 1, inboxOf(newer));
        expect(bell(t), 2);
        await answer(t, 0, inboxOf(older));
        expect(bell(t), 2, reason: 'the older answer is ignored');
        expect(notificationCenter.inbox.items.map((n) => n.id), [1, 2]);
        notificationCenter.stop(); // logout: the 30-second timer ends
      });

      testWidgets('polling: a newer request that fails does not block an older valid answer',
          (t) async {
        await homeWithBell(t);
        fake.holdGets = true;
        notificationCenter.start();
        await t.pump(NotificationCenter.pollEvery);

        fake.heldGets[1].completeError(offline);
        await t.pumpAndSettle();
        await answer(t, 0, inboxOf(newer));
        expect(bell(t), 2);
        notificationCenter.stop();
      });

      testWidgets('opening Notifications while a poll is on its way: the newer answer wins',
          (t) async {
        await homeWithBell(t);
        fake.holdGets = true;
        notificationCenter.refresh(); // GET 0: a poll, still on its way
        await openBell(t); // GET 1: the screen asks again
        expect(fake.heldGets, hasLength(2));

        await answer(t, 1, inboxOf(newer));
        await answer(t, 0, inboxOf(older));
        expect(find.text('Unread (2)'), findsOneWidget);
        expect(find.text('Open marks'), findsOneWidget, reason: 'the newer reminder is still there');
        expect(bell(t), 2);
      });

      for (final olderLast in [true, false]) {
        final order = olderLast ? 'answer arrives last' : 'answer arrives first';

        testWidgets('Mark as read: a list asked for before it was confirmed cannot undo it ($order)',
            (t) async {
          fake.items = newer;
          await homeWithBell(t);
          await openBell(t);
          fake.holdGets = true;
          notificationCenter.refresh(); // GET 0: asked before the read
          final before = fake.serverInbox;

          await t.tap(find.text('Mark as read').first); // PUT confirmed, then GET 1
          await t.pumpAndSettle();
          expect(fake.heldGets, hasLength(2));
          if (olderLast) {
            await answer(t, 1, fake.serverInbox);
            await answer(t, 0, before);
          } else {
            await answer(t, 0, before);
            expect(find.text('Read'), findsOneWidget);
            expect(bell(t), 1);
            await answer(t, 1, fake.serverInbox);
          }
          expect(find.text('Read'), findsOneWidget);
          expect(find.text('Unread (1)'), findsOneWidget);
          expect(bell(t), 1);
        });

        testWidgets('Mark all read: a list asked for before it was confirmed cannot undo it ($order)',
            (t) async {
          fake.items = newer;
          await homeWithBell(t);
          await openBell(t);
          fake.holdGets = true;
          notificationCenter.refresh(); // GET 0: asked before Mark all read
          final before = fake.serverInbox;

          await t.tap(find.text('Mark all read')); // PUT confirmed, then GET 1
          await t.pumpAndSettle();
          expect(fake.heldGets, hasLength(2));
          if (olderLast) {
            await answer(t, 1, fake.serverInbox);
            await answer(t, 0, before);
          } else {
            await answer(t, 0, before);
            expect(find.text('Mark as read'), findsNothing);
            expect(bell(t), 0);
            await answer(t, 1, fake.serverInbox);
          }
          expect(find.text('Mark as read'), findsNothing);
          expect(find.text('Read'), findsNWidgets(2));
          expect(bell(t), 0);
          expect(fake.readAllCalls, 1);
        });
      }
    });
  });
  // ------------------------------------------------------------------ two people at once
  group('Marks Entry - the class is published while the teacher is editing', () {
    const locked = 'Results of Class 8 - B are published. Marks are locked.';

    for (final submit in [false, true]) {
      testWidgets(
          '${submit ? 'Final Submit' : 'Save Progress'}: says what was not saved, '
          'then shows the locked marks', (t) async {
        fake.marks = thirtyStudents(saved: List.filled(30, 40));
        await openMarks(t);
        await t.enterText(box(0), '45');
        await t.enterText(box(2), '50');
        await t.pump();
        // Meanwhile the Class Teacher publishes 8-B: the API refuses every save now
        fake.marks = thirtyStudents(saved: List.filled(30, 40), published: true);
        fake.saveError = AppException(409, locked);

        if (submit) {
          await t.tap(find.text('Review & Submit Marks'));
          await t.pumpAndSettle();
          await t.tap(find.text('Confirm & Final Submit'));
        } else {
          await t.tap(find.text('Save Progress'));
        }
        await t.pumpAndSettle();

        // 1. The explanation comes first, and what was typed is still on screen behind it
        expect(find.text('Marks not saved'), findsOneWidget);
        expect(find.textContaining('Student 1: 45'), findsOneWidget);
        expect(find.textContaining('Student 3: 50'), findsOneWidget);
        expect(boxText(t, 0), '45');
        expect(boxText(t, 2), '50');

        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
        // 2. Then the screen is the published, locked one
        expect(find.text('Save Progress'), findsNothing);
        expect(find.text('Review & Submit Marks'), findsNothing);
        expect(find.text('Unsaved changes'), findsNothing);
        expect(find.textContaining('Marks are locked'), findsOneWidget);
        expect(t.widget<TextField>(box(0)).enabled, isFalse);
        expect(boxText(t, 0), '40', reason: 'the published mark');
        expect(fake.saves, isEmpty);
        expect(leavePageWarning.enabled, isFalse);
        // 3. A banner keeps saying so and shows the list again
        expect(find.textContaining('2 changes were not saved'), findsOneWidget);
        await t.tap(find.text('Show'));
        await t.pumpAndSettle();
        expect(find.textContaining('Student 1: 45'), findsOneWidget);
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();

        // Nothing can be saved any more: Back leaves without "Leave without saving?"
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(find.text('Leave without saving?'), findsNothing);
        expect(onHome(), isTrue);
      });
    }

    testWidgets('a 409 that is NOT a publish (saved at the same moment) keeps the edits editable',
        (t) async {
      fake.marks = thirtyStudents(saved: List.filled(30, 40));
      await openMarks(t);
      await t.enterText(box(0), '45');
      await t.pump();
      fake.saveError =
          AppException(409, 'These marks were just saved from another screen. Please try again.');

      await t.tap(find.text('Save Progress'));
      await t.pumpAndSettle();
      expect(find.text('Marks not saved'), findsNothing);
      expect(find.textContaining('saved from another screen'), findsOneWidget);
      expect(boxText(t, 0), '45');
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(t.widget<TextField>(box(0)).enabled, isTrue);
      expect(find.text('Save Progress'), findsOneWidget);

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
    });
  });

  group('My Class - the status stays fresh', () {
    ClassTracker myClass({required bool physicsSubmitted}) => ClassTracker(
          schoolClass: const SchoolClass(
            id: 2,
            gradeName: 'Class 8',
            section: 'B',
            classTeacherId: 3,
            classTeacherName: 'Teacher Sania',
            studentCount: 2,
            isPublished: false,
            subjects: [],
          ),
          subjects: [
            SubjectStatus(
              assignmentId: 8,
              teacherId: 6,
              subjectName: 'Physics',
              maxMarks: 60,
              teacherName: 'Teacher Usman',
              enteredCount: 2,
              studentCount: 2,
              submittedAt: physicsSubmitted ? DateTime(2026, 12, 6, 14) : null,
            ),
          ],
          students: const [
            Student(id: 101, fullName: 'Student 1', rollNo: '01', classId: 2),
            Student(id: 102, fullName: 'Student 2', rollNo: '02', classId: 2),
          ],
          readiness: [
            for (final (id, name, roll) in [(101, 'Student 1', '01'), (102, 'Student 2', '02')])
              StudentReadiness(
                studentId: id,
                fullName: name,
                rollNo: roll,
                isReady: physicsSubmitted,
                waitingOn: physicsSubmitted
                    ? const []
                    : const [
                        WaitingOn(
                            subjectName: 'Physics',
                            teacherName: 'Teacher Usman',
                            reason: 'not submitted yet')
                      ],
              ),
          ],
        );

    Future<void> openMyClass(WidgetTester t) async {
      fake.tracker = myClass(physicsSubmitted: false);
      await openFromHome(t, const ClassTrackerScreen(classId: 2, isClassTeacher: true));
      await t.pumpAndSettle();
      expect(find.text('0 of 1 submitted'), findsOneWidget);
    }

    // The Class Teacher switches to another tab / window / app, then comes back
    Future<void> leaveAndComeBack(WidgetTester t, {bool settle = true}) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      if (settle) {
        await t.pumpAndSettle();
      } else {
        await t.pump();
      }
    }

    testWidgets('coming back to the tab refreshes it, without pressing Refresh', (t) async {
      await openMyClass(t);
      fake.tracker = myClass(physicsSubmitted: true); // Usman submits Physics meanwhile
      await leaveAndComeBack(t);
      expect(find.text('1 of 1 submitted'), findsOneWidget);
      expect(find.text('2 of 2 ready'), findsOneWidget);
      expect(fake.trackerLoads, 2);
    });

    testWidgets('shows when it was last updated', (t) async {
      await openMyClass(t);
      expect(find.textContaining('Last updated'), findsOneWidget);
    });

    testWidgets('no polling: nothing is loaded while the screen just stays open', (t) async {
      await openMyClass(t);
      await t.pump(const Duration(minutes: 10));
      expect(fake.trackerLoads, 1);
    });

    testWidgets('coming back from a result card refreshes it', (t) async {
      await openMyClass(t);
      fake.tracker = myClass(physicsSubmitted: true);
      await t.tap(find.text('View incomplete card').first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('1 of 1 submitted'), findsOneWidget);
    });

    testWidgets('a refresh that fails keeps the list and says it may be out of date', (t) async {
      await openMyClass(t);
      fake.trackerError = AppException(
          0, 'Cannot connect to the server. Check your internet connection and try again.');
      await leaveAndComeBack(t);
      expect(find.text('0 of 1 submitted'), findsOneWidget, reason: 'the last list stays');
      expect(find.textContaining('Could not update'), findsOneWidget);

      fake.trackerError = null;
      fake.tracker = myClass(physicsSubmitted: true);
      await t.tap(find.byTooltip('Refresh'));
      await t.pumpAndSettle();
      expect(find.text('1 of 1 submitted'), findsOneWidget);
      expect(find.textContaining('Could not update'), findsNothing);
    });

    testWidgets('an older load that answers last does not overwrite a newer one', (t) async {
      await openMyClass(t);
      final slow = fake.holdNextTracker = Completer<ClassTracker>();
      await leaveAndComeBack(t, settle: false); // load 2: slow
      fake.tracker = myClass(physicsSubmitted: true);
      await t.tap(find.byTooltip('Refresh')); // load 3: answers at once
      await t.pumpAndSettle();
      expect(find.text('1 of 1 submitted'), findsOneWidget);

      slow.complete(myClass(physicsSubmitted: false)); // what load 2 saw before Usman submitted
      await t.pumpAndSettle();
      expect(find.text('1 of 1 submitted'), findsOneWidget);
    });

    testWidgets('Notify Cancel with typed note sends no reminder and throws no error', (t) async {
      await openMyClass(t);
      await t.tap(find.text('Notify'));
      await t.pumpAndSettle();

      await t.enterText(find.byType(TextField), 'Draft note to cancel');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(fake.reminders, isEmpty);
    });

    testWidgets('Notify Send with no note sends one reminder with null message', (t) async {
      await openMyClass(t);
      await t.tap(find.text('Notify'));
      await t.pumpAndSettle();

      await t.tap(find.text('Send reminder'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(fake.reminders, [(8, null)]);
      expect(find.text('Reminder sent to Teacher Usman for Physics.'), findsOneWidget);
    });

    testWidgets('Notify Send with a note sends one trimmed reminder without lifecycle error', (t) async {
      await openMyClass(t);
      await t.tap(find.text('Notify'));
      await t.pumpAndSettle();

      await t.enterText(find.byType(TextField), '  Please submit by Friday.  ');
      await t.tap(find.text('Send reminder'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(fake.reminders, [(8, 'Please submit by Friday.')]);
      expect(find.text('Reminder sent to Teacher Usman for Physics.'), findsOneWidget);
    });

    testWidgets('Notify server failure shows error without throwing lifecycle error', (t) async {
      fake.reminderError = AppException(429, 'A reminder was already sent recently.');
      await openMyClass(t);
      await t.tap(find.text('Notify'));
      await t.pumpAndSettle();

      await t.enterText(find.byType(TextField), 'Follow up');
      await t.tap(find.text('Send reminder'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(fake.reminders, isEmpty);
      expect(find.text('A reminder was already sent recently.'), findsOneWidget);
    });

    testWidgets('My Class shows sender read receipt statuses for Class Teacher only', (t) async {
      fake.sentReminders = [
        SentReminder(
          notificationId: 21,
          assignmentId: 8,
          classId: 2,
          className: 'Class 8 - B',
          subjectName: 'Physics',
          recipientUserId: 6,
          recipientName: 'Teacher Usman',
          sentAt: DateTime.utc(2026, 12, 8, 9, 0),
          readAt: null,
          isRead: false,
          status: 'waiting',
        ),
      ];
      await openMyClass(t);
      expect(find.text('Waiting to be marked read'), findsOneWidget);
      expect(fake.sentRemindersCalls, 1);

      fake.sentReminders = [
        SentReminder(
          notificationId: 21,
          assignmentId: 8,
          classId: 2,
          className: 'Class 8 - B',
          subjectName: 'Physics',
          recipientUserId: 6,
          recipientName: 'Teacher Usman',
          sentAt: DateTime.utc(2026, 12, 8, 9, 0),
          readAt: DateTime.utc(2026, 12, 8, 9, 15),
          isRead: true,
          status: 'marked_read',
        ),
      ];
      await t.tap(find.byTooltip('Refresh'));
      await t.pumpAndSettle();
      expect(find.textContaining('Marked read '), findsOneWidget);

      // VP / Admin read-only view never requests sender-only receipts
      await t.pageBack();
      await t.pumpAndSettle();
      fake.sentRemindersCalls = 0;
      await openFromHome(t, const ClassTrackerScreen(classId: 2, isClassTeacher: false));
      await t.pumpAndSettle();
      expect(fake.sentRemindersCalls, 0);
      expect(find.textContaining('Marked read '), findsNothing);
    });
  });

  group('Push registration, deduplication, tap-to-open, and denied permission', () {
    testWidgets('foreground push and 30s poll deduplicate alerts and tap opens highlighted notification',
        (t) async {
      final bridge = _FakePushBridge();
      pushService.setBridgeForTest(bridge);
      final shownIds = <int>[];
      LocalAlerts.instance.onShowForTest = ({required id, required title, required body, urgent = false}) {
        shownIds.add(id);
      };

      fake.items = [
        AppNotification(
          id: 77,
          type: 'class_teacher_reminder',
          title: 'Marks Reminder — Class 8 - B (Physics)',
          message: 'Please submit Physics.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 8, 10),
          senderName: 'Teacher Sania',
          assignmentId: 8,
        ),
      ];

      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const TeacherDashboard()));
      await t.pumpAndSettle();

      // Polling on start alerted id 77 once, and registered device token
      expect(shownIds, [77]);
      expect(fake.registeredDevices, [(4, 'fake-fcm-token-123')]);

      // Foreground FCM push for the same notification id 77 must NOT show a duplicate alert
      bridge.foregroundController.add(const IncomingPushMessage(
        notificationId: 77,
        title: 'Marks Reminder — Class 8 - B (Physics)',
        body: 'Please submit Physics.',
      ));
      await t.pumpAndSettle();
      expect(shownIds, [77]);

      // Tapping the notification opens NotificationsScreen and highlights notification 77
      bridge.openedController.add(77);
      await t.pumpAndSettle();
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byKey(const Key('highlightedNotification_77')), findsOneWidget);

      // Account switch re-registers token for new teacher; logout unregisters it
      fake.userOverride = const AppUser(
          id: 3, fullName: 'Teacher Sania', loginId: 'sania@school.com', role: 'teacher');
      await pushService.syncForCurrentUser();
      expect(fake.registeredDevices.last, (3, 'fake-fcm-token-123'));

      await pushService.unregisterBeforeLogout();
      expect(fake.unregisteredDevices, [(3, 'fake-fcm-token-123')]);
    });

    testWidgets('cold-start tap while logged out opens target notification after login without duplicate alert',
        (t) async {
      final bridge = _FakePushBridge()..initialNotificationId = 88;
      pushService.setBridgeForTest(bridge);
      final shownIds = <int>[];
      LocalAlerts.instance.onShowForTest = ({required id, required title, required body, urgent = false}) {
        shownIds.add(id);
      };
      fake.userOverride = null; // logged out at tap time
      await pushService.initializeListeners();
      expect(bridge.initialIdCalls, 1);

      // Now teacher logs in and TeacherDashboard mounts
      fake.userOverride = const AppUser(
          id: 4, fullName: 'Teacher Usman', loginId: 'usman@school.com', role: 'teacher');
      fake.items = [
        AppNotification(
          id: 88,
          type: 'reminder_read_receipt',
          title: 'Marked read — Class 8 - B (Physics)',
          message: 'Teacher Usman marked your reminder read.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 8, 11),
          senderName: 'Teacher Usman',
          assignmentId: 8,
        ),
      ];

      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const TeacherDashboard()));
      await t.pumpAndSettle();
      expect(bridge.initialIdCalls, 1);
      expect(shownIds, isEmpty);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byKey(const Key('highlightedNotification_88')), findsOneWidget);

      // Token rotation re-registers the new token for the logged-in teacher
      bridge.tokenRefreshController.add('rotated-fcm-token-456');
      await t.pumpAndSettle();
      expect(fake.registeredDevices.last, (4, 'rotated-fcm-token-456'));
    });

    testWidgets('denied notification permission leaves in-app inbox functional', (t) async {
      final bridge = _FakePushBridge()..permissionGranted = false;
      pushService.setBridgeForTest(bridge);
      LocalAlerts.instance.permissionOverrideForTest = false;
      fake.items = [
        AppNotification(
          id: 91,
          type: 'class_teacher_reminder',
          title: 'Marks Reminder',
          message: 'Still visible in inbox.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 8, 12),
          senderName: 'Teacher Sania',
          assignmentId: 8,
        ),
      ];

      await openFromHome(t, const NotificationsScreen());
      await t.tap(find.text('Enable Pop-up Alerts'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(find.text('Still visible in inbox.'), findsOneWidget);
      expect(find.textContaining('alerts are blocked'), findsOneWidget);
    });

    testWidgets(
        'pausing pauses 30s polling and resuming refreshes without duplicate alert for Android FCM pushes',
        variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.android}),
        (t) async {
      final bridge = _FakePushBridge();
      pushService.setBridgeForTest(bridge);
      final shownIds = <int>[];
      LocalAlerts.instance.onShowForTest = ({required id, required title, required body, urgent = false}) {
        shownIds.add(id);
      };

      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const TeacherDashboard()));
      await t.pumpAndSettle();
      expect(fake.getNotificationsCalls, 1);
      expect(shownIds, isEmpty);

      // Background: pausing stops 30-second periodic polling so no background poll runs
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(NotificationCenter.pollEvery * 3);
      expect(fake.getNotificationsCalls, 1);
      expect(shownIds, isEmpty);

      // While backgrounded, server saves reminder 202 and FCM already displays notif_202 in shade
      fake.items = [
        AppNotification(
          id: 202,
          type: 'class_teacher_reminder',
          title: 'Marks Reminder — Class 8 - B (Mathematics)',
          message: 'Please submit Math marks.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 9, 0, 10),
          senderName: 'Teacher Sania',
          assignmentId: 7,
        ),
      ];
      LocalAlerts.instance.activeIdsOverrideForTest = () async => {202};

      // Resuming refreshes inbox badge without creating a second local alert
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(fake.getNotificationsCalls, 2);
      expect(notificationCenter.unreadCount, 1);
      expect(shownIds, isEmpty);

      // Even if user cleared the shade push before returning, resume suppresses duplicate local pop-up
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      fake.items = [
        ...fake.items,
        AppNotification(
          id: 203,
          type: 'class_teacher_reminder',
          title: 'Marks Reminder — Class 8 - B (Physics)',
          message: 'Please submit Physics marks.',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 9, 0, 11),
          senderName: 'Teacher Sania',
          assignmentId: 8,
        ),
      ];
      LocalAlerts.instance.activeIdsOverrideForTest = () async => {};

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(fake.getNotificationsCalls, 3);
      expect(notificationCenter.unreadCount, 2);
      expect(shownIds, isEmpty);

      // Periodic 30-second polling resumes once back in foreground
      await t.pump(NotificationCenter.pollEvery);
      await t.pumpAndSettle();
      expect(fake.getNotificationsCalls, 4);
    });

    testWidgets('offline logout stays usable and account switch re-registers token without showing old account details',
        (t) async {
      final bridge = _FakePushBridge();
      pushService.setBridgeForTest(bridge);
      final shownIds = <int>[];
      LocalAlerts.instance.onShowForTest = ({required id, required title, required body, urgent = false}) {
        shownIds.add(id);
      };

      fake.items = [
        AppNotification(
          id: 770,
          type: 'class_teacher_reminder',
          title: 'Marks Reminder — Class 8 - B (English)',
          message: 'Teacher Sania reminder',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 9, 0, 10),
          senderName: 'Teacher Sania',
          assignmentId: 6,
        ),
      ];

      await t.pumpWidget(
        AppPortalScope(
          portal: AppPortal.staff,
          loginBuilder: (_) => const StaffLoginScreen(),
          homeBuilder: (_) => const TeacherDashboard(),
          child: MaterialApp(theme: buildAppTheme(), home: const TeacherDashboard()),
        ),
      );
      await t.pumpAndSettle();
      expect(fake.registeredDevices, [(4, 'fake-fcm-token-123')]);
      expect(find.text('Marks Reminder — Class 8 - B (English)'), findsOneWidget);

      // Simulate offline logout: DELETE /api/notifications/devices throws, logout still completes cleanly
      fake.unregisterError = AppException(0, 'Cannot connect to the server.');
      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Logout'));
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(fake.currentUser, isNull);
      expect(fake.unregisteredDevices, isEmpty);
      expect(find.text('Teacher / Vice Principal Login'), findsOneWidget);
      expect(find.text('Marks Reminder — Class 8 - B (English)'), findsNothing);
      shownIds.clear();

      // Account switch to Teacher Ahsan while phone still held old Usman token
      fake.unregisterError = null;
      fake.userOverride = const AppUser(
          id: 7, fullName: 'Teacher Ahsan', loginId: 'ahsan@school.com', role: 'teacher');
      fake.items = const []; // Ahsan has no notifications

      // Unmount previous Navigator so goToPortalHome-style login mounts a fresh TeacherDashboard
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(
        AppPortalScope(
          portal: AppPortal.staff,
          loginBuilder: (_) => const StaffLoginScreen(),
          homeBuilder: (_) => const TeacherDashboard(),
          child: MaterialApp(theme: buildAppTheme(), home: const TeacherDashboard()),
        ),
      );
      await t.pumpAndSettle();

      expect(fake.registeredDevices.last, (7, 'fake-fcm-token-123'));

      // Stale foreground push for Usman's notification 777 is NOT in Ahsan's inbox -> no alert or leak
      bridge.foregroundController.add(const IncomingPushMessage(
        notificationId: 777,
        title: 'School Grading Staff',
        body: 'You have a new marks reminder. Open the app to view.',
      ));
      await t.pumpAndSettle();
      expect(shownIds, isEmpty);
      expect(find.text('Notifications'), findsNothing);
    });

    testWidgets('tap on a notification belonging to another account does not open or highlight it after login',
        (t) async {
      final bridge = _FakePushBridge()..initialNotificationId = 555;
      pushService.setBridgeForTest(bridge);
      final shownIds = <int>[];
      LocalAlerts.instance.onShowForTest = ({required id, required title, required body, urgent = false}) {
        shownIds.add(id);
      };
      fake.userOverride = null; // logged out at tap time
      await pushService.initializeListeners();

      // Another teacher (Ahsan) logs in; inbox has only Ahsan's notification 99 (NOT 555)
      fake.userOverride = const AppUser(
          id: 7, fullName: 'Teacher Ahsan', loginId: 'ahsan@school.com', role: 'teacher');
      fake.items = [
        AppNotification(
          id: 99,
          type: 'deadline_upcoming',
          title: 'Result Date in 5 days',
          message: 'Ahsan own reminder',
          isUrgent: false,
          isRead: false,
          createdAt: DateTime(2026, 12, 9, 0, 15),
          senderName: null,
          assignmentId: null,
        ),
      ];

      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const TeacherDashboard()));
      await t.pumpAndSettle();

      expect(find.text('My teaching subjects'), findsOneWidget);
      expect(find.text('Notifications'), findsNothing);
      expect(find.byKey(const Key('highlightedNotification_555')), findsNothing);
      expect(shownIds, [99]);
    });

    testWidgets('TeacherDashboard groups same subject with different per-class max marks under one header',
        (t) async {
      fake.userOverride = const AppUser(
          id: 7, fullName: 'Teacher Ahsan', loginId: 'ahsan@school.com', role: 'teacher');
      fake.mine = const [
        TeacherAssignment(
          id: 1,
          classId: 1,
          className: 'Class 2 - A',
          subjectName: 'English',
          maxMarks: 50,
          studentCount: 5,
          enteredCount: 5,
          submittedAt: null,
          isClassPublished: false,
        ),
        TeacherAssignment(
          id: 2,
          classId: 2,
          className: 'Class 10 - A',
          subjectName: 'English',
          maxMarks: 75,
          studentCount: 5,
          enteredCount: 3,
          submittedAt: null,
          isClassPublished: false,
        ),
      ];

      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const TeacherDashboard()));
      await t.pumpAndSettle();

      expect(find.text('English'), findsOneWidget);
      expect(find.text('Out of 50 • 5/5 students marked'), findsOneWidget);
      expect(find.text('Out of 75 • 3/5 students marked'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
