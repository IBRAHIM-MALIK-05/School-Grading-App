// test/exam_name_test.dart
// The active exam name (one school-wide label set by the Principal / VP), with a FAKE
// data service (no API needed):
//  - models: examName from the API, blank / missing (an older API) = null
//  - VP card "Active Exam & Result Date": preset, custom (trimmed, max 100), blank,
//    saving the exam name does not touch the Result Date, a failed save says why,
//    the relabel confirmation when marks or published results already exist
//  - the exam name on the result card, the teacher's Result Date banner,
//    Marks Entry and Review & Submit (and nothing when an older API sends no name)
//  - the printable PDF: exam title + Result Date in the PDF text
// Run:  flutter test test/exam_name_test.dart

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:school_grading_app/models/app_notification.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/assignment.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/screens/shared/report_card_view.dart';
import 'package:school_grading_app/screens/teacher/marks_entry.dart';
import 'package:school_grading_app/screens/teacher/review_marks_screen.dart';
import 'package:school_grading_app/screens/vp/result_date_card.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/services/notification_center.dart';
import 'package:school_grading_app/services/report_card_pdf.dart';
import 'package:school_grading_app/widgets/app_theme.dart';
import 'package:school_grading_app/widgets/notification_bell.dart';

import 'pdf_text.dart';

// ---------------------------------------------------------------- fake data service
class FakeExamData implements DataService {
  @override
  AppUser? get currentUser =>
      const AppUser(id: 1, fullName: 'VP Sarah', loginId: 'vp@school.com', role: 'vp');

  // What the server has now
  String? examName = 'Final Term';
  DateTime? resultDate = DateTime(2026, 12, 15);
  int marksCount = 0;
  int publishedClassCount = 0;

  Object? saveExamError; // set = PUT /settings/exam-name fails
  final examSaves = <String>[]; // every name sent to PUT /settings/exam-name
  int resultDateSaves = 0;

  ResultDateInfo get info => ResultDateInfo(
        resultDate: resultDate,
        daysRemaining: resultDate?.difference(DateTime(2026, 12, 7)).inDays,
        today: DateTime(2026, 12, 7),
        updatedByName: 'VP Sarah',
        examName: examName,
        marksCount: marksCount,
        publishedClassCount: publishedClassCount,
      );

  @override
  Future<ResultDateInfo> getResultDate() async {
    if (loadError != null) throw loadError!;
    return info;
  }

  Object? loadError; // set = GET /settings/result-date fails
  Object? saveDateError; // set = PUT /settings/result-date fails (e.g. no connection)
  final expectedDates = <DateTime?>[]; // expectedResultDate of each Result Date save
  static bool sameDay(DateTime? a, DateTime? b) =>
      a == null || b == null ? a == b : a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Future<ResultDateInfo> setExamName(String name, {required String expectedExamName}) async {
    examSaves.add(name);
    expectedNames.add(expectedExamName);
    if (saveExamError != null) throw saveExamError!;
    // the API compares the name the VP saw with the current one (another tab may have renamed it)
    if (expectedExamName != examName) {
      throw ExamChangedException('The active exam was changed to "$examName" in another session.', examName ?? '');
    }
    examName = name.trim(); // the API trims too
    return info;
  }

  final expectedNames = <String>[]; // expectedExamName of each rename

  @override
  Future<ResultDateInfo> setResultDate(DateTime? day, {required DateTime? expectedResultDate}) async {
    resultDateSaves++;
    expectedDates.add(expectedResultDate);
    if (saveDateError != null) throw saveDateError!;
    // the API compares the date the VP saw with the current one (another tab may have changed it)
    if (!sameDay(expectedResultDate, resultDate)) {
      throw ResultDateChangedException('The Result Date was changed in another session. Nothing was saved.', resultDate);
    }
    resultDate = day;
    return info;
  }

  ReportCard? card;
  @override
  Future<ReportCard> getReportCard(int studentId) async => card!;

  AssignmentMarks? marks;
  @override
  Future<AssignmentMarks> getAssignmentMarks(int assignmentId) async => marks!;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used by these tests');
}

late FakeExamData fake;

Future<void> show(WidgetTester t, Widget child, {double width = 390, bool scroll = true}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(body: scroll ? SingleChildScrollView(child: child) : child),
  ));
  await t.pumpAndSettle();
}

Future<void> pickExam(WidgetTester t, String name) async {
  await t.tap(find.byKey(const Key('examDropdown')));
  await t.pumpAndSettle();
  await t.tap(find.text(name).last);
  await t.pumpAndSettle();
}

Future<void> tapSave(WidgetTester t) async {
  await t.ensureVisible(find.byKey(const Key('saveExamButton')));
  await t.tap(find.byKey(const Key('saveExamButton')));
  await t.pumpAndSettle();
}

String activeExam(WidgetTester t) => t.widget<Text>(find.byKey(const Key('activeExamName'))).data!;

Map<String, dynamic> cardJson({Object? examName = 'Pre-Board Exams', Object? resultDate = '2026-12-15'}) => {
      'schoolName': 'SLS Montessori School and College',
      'classId': 2,
      'studentName': 'Sarah',
      'rollNo': '01',
      'className': 'Class 8 - B',
      'classTeacherName': 'Teacher Sania',
      'lines': [
        {'subjectName': 'English', 'maxMarks': 100, 'obtained': 85},
      ],
      'totalObtained': 85,
      'totalMax': 100,
      'percentage': 85.0,
      'grade': 'A+',
      'isComplete': true,
      'isPublished': true,
      'canPrint': true,
      'examName': ?examName,
      'resultDate': ?resultDate,
    };

void main() {
  setUp(() {
    fake = FakeExamData();
    dataService = fake;
  });

  // ---------------------------------------------------------------- models
  group('models', () {
    test('examName comes from the API; blank or missing (older API) = null', () {
      final base = {'resultDate': '2026-12-15', 'daysRemaining': 8, 'today': '2026-12-07'};
      expect(ResultDateInfo.fromJson({...base, 'examName': 'Pre-Board Exams'}).examName, 'Pre-Board Exams');
      expect(ResultDateInfo.fromJson({...base, 'examName': '  Mock Exams '}).examName, 'Mock Exams');
      expect(ResultDateInfo.fromJson({...base, 'examName': '   '}).examName, isNull);
      expect(ResultDateInfo.fromJson(base).examName, isNull);
      expect(ResultDateInfo.fromJson(base).marksCount, 0);
      final withCounts = ResultDateInfo.fromJson({...base, 'examName': 'Final Term', 'marksCount': 47});
      expect(withCounts.renameRelabelsExisting, isTrue);
      expect(ResultDateInfo.fromJson({...base, 'publishedClassCount': 1}).renameRelabelsExisting, isTrue);
      expect(ResultDateInfo.fromJson(base).renameRelabelsExisting, isFalse);

      expect(NotificationInbox.fromJson({'unreadCount': 0, 'items': [], 'examName': 'Test Series 2'}).examName,
          'Test Series 2');
      expect(NotificationInbox.fromJson({'unreadCount': 0, 'items': []}).examName, isNull);

      final marks = {
        'assignment': {
          'id': 8, 'classId': 2, 'className': 'Class 8 - B', 'subjectName': 'Physics', 'maxMarks': 60,
          'studentCount': 0, 'enteredCount': 0, 'isClassPublished': false,
        },
        'rows': [],
      };
      expect(AssignmentMarks.fromJson({...marks, 'examName': 'Mid-Term'}).examName, 'Mid-Term');
      expect(AssignmentMarks.fromJson(marks).examName, isNull);
    });

    test('result card: exam title + Result Date from the API, plain title for an older API', () {
      final card = ReportCard.fromJson(cardJson());
      expect(card.examName, 'Pre-Board Exams');
      expect(card.examTitle, 'PRE-BOARD EXAMS - RESULT CARD');
      expect(card.resultDate, DateTime(2026, 12, 15));
      final old = ReportCard.fromJson(cardJson(examName: null, resultDate: null));
      expect(old.examName, isNull);
      expect(old.examTitle, 'RESULT CARD');
      expect(old.resultDate, isNull);
    });

    test('banner text: exam + Result Date, just the date without an exam name', () {
      expect(examAndResultDateText('Pre-Board Exams', DateTime(2026, 12, 15)),
          'Pre-Board Exams • Result Date: Tue 15 Dec 2026');
      expect(examAndResultDateText(null, DateTime(2026, 12, 15)), 'Result Date: Tue 15 Dec 2026');
    });

    test('exam name rules: trimmed, not blank, at most 100 characters', () {
      expect(examNameProblem('Pre-Board Exams'), isNull);
      expect(examNameProblem('  Winter Assessment  '), isNull);
      expect(examNameProblem(''), 'Enter the exam name.');
      expect(examNameProblem('    '), 'Enter the exam name.');
      expect(examNameProblem('x' * 100), isNull);
      expect(examNameProblem('  ${'x' * 100}  '), isNull); // 100 after trimming
      expect(examNameProblem('x' * 101), 'Use at most 100 characters.');
      expect(examPresets, [
        'First Term', 'Second Term', 'Final Term', 'Mid-Term', 'Assessment Test', 'Mock Exams',
        'Pre-Board Exams', 'Test Series 1', 'Test Series 2', 'Test Series 3', 'Test Series 4',
        'Test Series 5',
      ]);
    });
  });

  // ---------------------------------------------------------------- VP card
  group('VP card: Active Exam & Result Date', () {
    testWidgets('a preset is saved without touching the Result Date (no marks yet: no question)', (t) async {
      await show(t, const ResultDateCard());
      expect(find.text('Active Exam & Result Date'), findsOneWidget);
      expect(activeExam(t), 'Final Term');
      expect(find.text('Tue 15 Dec 2026'), findsOneWidget);
      // nothing changed yet: Save is off
      expect(t.widget<OutlinedButton>(find.byKey(const Key('saveExamButton'))).onPressed, isNull);

      await pickExam(t, 'Pre-Board Exams');
      await tapSave(t);
      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.examSaves, ['Pre-Board Exams']);
      expect(fake.resultDateSaves, 0);
      expect(activeExam(t), 'Pre-Board Exams');
      expect(find.text('Tue 15 Dec 2026'), findsOneWidget); // the Result Date is the same
      expect(find.textContaining('The Result Date did not change.'), findsOneWidget);
      expect(find.text('Saved. The active exam is now "Pre-Board Exams".'), findsOneWidget);
    });

    testWidgets('every preset and Custom... are offered', (t) async {
      await show(t, const ResultDateCard());
      await t.tap(find.byKey(const Key('examDropdown')));
      await t.pumpAndSettle();
      for (final name in [...examPresets, customExamOption]) {
        expect(find.text(name), findsWidgets, reason: name);
      }
    });

    testWidgets('custom name: the field appears, the name is trimmed, at most 100 characters', (t) async {
      await show(t, const ResultDateCard());
      expect(find.byKey(const Key('customExamField')), findsNothing);
      await pickExam(t, customExamOption);
      expect(find.byKey(const Key('customExamField')), findsOneWidget);

      // more than 100 characters cannot be typed
      await t.enterText(find.byKey(const Key('customExamField')), 'y' * 150);
      await t.pump();
      expect(t.widget<TextField>(find.byKey(const Key('customExamField'))).controller!.text.length, 100);

      await t.enterText(find.byKey(const Key('customExamField')), '  Winter Assessment  ');
      await t.pump();
      await tapSave(t);
      expect(fake.examSaves, ['Winter Assessment']);
      expect(activeExam(t), 'Winter Assessment');
      // a custom name stays in the custom field after saving
      expect(t.widget<TextField>(find.byKey(const Key('customExamField'))).controller!.text,
          'Winter Assessment');
    });

    testWidgets('blank custom name: clear message, nothing is sent', (t) async {
      await show(t, const ResultDateCard());
      await pickExam(t, customExamOption);
      await t.enterText(find.byKey(const Key('customExamField')), '    ');
      await t.pump();
      await tapSave(t);
      expect(find.text('Enter the exam name.'), findsOneWidget);
      expect(fake.examSaves, isEmpty);
      expect(activeExam(t), 'Final Term');
    });

    testWidgets('a failed save says why and keeps the old exam', (t) async {
      fake.saveExamError = AppException(403, 'Only the Principal / VP can set the exam name.');
      await show(t, const ResultDateCard());
      await pickExam(t, 'Mock Exams');
      await tapSave(t);
      expect(find.text('Not saved: Only the Principal / VP can set the exam name.'), findsOneWidget);
      expect(activeExam(t), 'Final Term');
      expect(fake.resultDateSaves, 0);
    });

    testWidgets('marks or published results exist: the VP must confirm the relabel', (t) async {
      fake.marksCount = 47;
      fake.publishedClassCount = 1;
      await show(t, const ResultDateCard());
      await pickExam(t, 'Second Term');
      await tapSave(t);
      expect(find.text('Rename the active exam?'), findsOneWidget);
      final inDialog = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Text));
      final question = t.widgetList<Text>(inDialog).map((w) => w.data ?? '').join('\n');
      expect(question, contains('Changing "Final Term" to "Second Term"'));
      expect(question, contains('relabels 47 mark(s) already entered and the published results of 1 class(es)'));
      expect(question, contains('the Result Date stays the same'));

      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(fake.examSaves, isEmpty);
      expect(activeExam(t), 'Final Term');

      await tapSave(t);
      await t.tap(find.text('Rename exam'));
      await t.pumpAndSettle();
      expect(fake.examSaves, ['Second Term']);
      expect(activeExam(t), 'Second Term');
      expect(fake.resultDateSaves, 0);
    });

    // ---- two VP sessions (e.g. two browser tabs): no silent overwrite ----
    Finder inTab(String tab, Finder f) => find.descendant(of: find.byKey(Key(tab)), matching: f);
    String examIn(WidgetTester t, String tab) =>
        t.widget<Text>(inTab(tab, find.byKey(const Key('activeExamName')))).data!;
    Future<void> pickIn(WidgetTester t, String tab, String name) async {
      await t.ensureVisible(inTab(tab, find.byKey(const Key('examDropdown'))));
      await t.tap(inTab(tab, find.byKey(const Key('examDropdown'))));
      await t.pumpAndSettle();
      await t.tap(find.text(name).last);
      await t.pumpAndSettle();
    }
    Future<void> saveIn(WidgetTester t, String tab) async {
      await t.ensureVisible(inTab(tab, find.byKey(const Key('saveExamButton'))));
      await t.tap(inTab(tab, find.byKey(const Key('saveExamButton'))));
      await t.pumpAndSettle();
    }
    String dialogText(WidgetTester t) => t
        .widgetList<Text>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Text)))
        .map((w) => w.data ?? '')
        .join('\n');
    Future<void> showTwoTabs(WidgetTester t, {double width = 390}) => show(
        t,
        const Column(children: [
          KeyedSubtree(key: Key('tabA'), child: ResultDateCard()),
          KeyedSubtree(key: Key('tabB'), child: ResultDateCard()),
        ]),
        width: width);

    testWidgets('two VP tabs: the second rename gets 409, loads the current exam and must be confirmed '
        'against it; the Result Date stays', (t) async {
      await showTwoTabs(t);
      expect(examIn(t, 'tabA'), 'Final Term');
      expect(examIn(t, 'tabB'), 'Final Term');

      // tab A renames first
      await pickIn(t, 'tabA', 'Pre-Board Exams');
      await saveIn(t, 'tabA');
      expect(examIn(t, 'tabA'), 'Pre-Board Exams');
      expect(examIn(t, 'tabB'), 'Final Term'); // tab B still shows what it loaded

      // tab B renames from the name it saw: the API refuses, nothing changes
      await pickIn(t, 'tabB', 'Mock Exams');
      await saveIn(t, 'tabB');
      expect(fake.examSaves, ['Pre-Board Exams', 'Mock Exams']);
      expect(fake.expectedNames, ['Final Term', 'Final Term']);
      expect(fake.examName, 'Pre-Board Exams'); // not overwritten
      expect(find.text('The active exam was changed'), findsOneWidget);
      final question = dialogText(t);
      expect(question, contains('changed from "Final Term" to "Pre-Board Exams" in another session'));
      expect(question, contains('Nothing was renamed yet'));
      expect(question, contains('Changing "Pre-Board Exams" to "Mock Exams"'));
      expect(question, contains('the Result Date stays the same'));
      expect(examIn(t, 'tabB'), 'Pre-Board Exams'); // tab B now shows the current exam

      // confirmed against the current name: renamed
      await t.tap(find.text('Rename "Pre-Board Exams" to "Mock Exams"'));
      await t.pumpAndSettle();
      expect(fake.expectedNames, ['Final Term', 'Final Term', 'Pre-Board Exams']);
      expect(fake.examName, 'Mock Exams');
      expect(examIn(t, 'tabB'), 'Mock Exams');
      expect(find.text('Saved. The active exam is now "Mock Exams".'), findsOneWidget);
      expect(fake.resultDateSaves, 0);
      expect(fake.resultDate, DateTime(2026, 12, 15));
    });

    testWidgets('two VP tabs: cancelling the confirmation renames nothing and says what the exam is now',
        (t) async {
      await showTwoTabs(t);
      await pickIn(t, 'tabA', 'Pre-Board Exams');
      await saveIn(t, 'tabA');
      await pickIn(t, 'tabB', 'Mock Exams');
      await saveIn(t, 'tabB');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(fake.examName, 'Pre-Board Exams');
      expect(fake.examSaves, ['Pre-Board Exams', 'Mock Exams']); // no second try
      expect(examIn(t, 'tabB'), 'Pre-Board Exams');
      expect(find.text('Not renamed. The active exam is now "Pre-Board Exams" (changed in another session).'),
          findsOneWidget);
      // the VP's choice is kept, so it can still be saved on purpose
      expect(t.widget<OutlinedButton>(inTab('tabB', find.byKey(const Key('saveExamButton')))).onPressed, isNotNull);
      expect(fake.resultDateSaves, 0);
    });

    testWidgets('the other tab already set the same exam: nothing to confirm', (t) async {
      await showTwoTabs(t);
      await pickIn(t, 'tabA', 'Pre-Board Exams');
      await saveIn(t, 'tabA');
      await pickIn(t, 'tabB', 'Pre-Board Exams');
      await saveIn(t, 'tabB');
      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.examSaves, ['Pre-Board Exams', 'Pre-Board Exams']);
      expect(examIn(t, 'tabB'), 'Pre-Board Exams');
      expect(find.text('The active exam is already "Pre-Board Exams" (it was set in another session).'),
          findsOneWidget);
    });

    testWidgets('the changed-exam confirmation fits a 320 px phone', (t) async {
      await showTwoTabs(t, width: 320);
      await pickIn(t, 'tabA', 'Pre-Board Exams');
      await saveIn(t, 'tabA');
      await pickIn(t, 'tabB', 'Mock Exams');
      await saveIn(t, 'tabB');
      expect(find.text('The active exam was changed'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    // ---- two VP sessions: the Result Date is never silently overwritten ----
    String dateIn(WidgetTester t, String tab) => t
        .widgetList<Text>(inTab(tab, find.byType(Text)))
        .map((w) => w.data ?? '')
        .firstWhere((x) => x == 'Not set yet' || RegExp(r'^\w{3} \d{1,2} \w{3} \d{4}$').hasMatch(x));
    Future<void> pickDateIn(WidgetTester t, String tab, int day) async {
      // the other tab's message (a SnackBar) can cover this tab's button: one window, two cards
      t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).clearSnackBars();
      await t.pumpAndSettle();
      await t.ensureVisible(inTab(tab, find.text('Set / Change Result Date')));
      await t.tap(inTab(tab, find.text('Set / Change Result Date')));
      await t.pumpAndSettle();
      await t.tap(find.descendant(of: find.byType(Dialog), matching: find.text('$day')).last);
      await t.pumpAndSettle();
      await t.tap(find.text('Set date'));
      await t.pumpAndSettle();
    }
    Future<void> clearIn(WidgetTester t, String tab) async {
      t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).clearSnackBars();
      await t.pumpAndSettle();
      await t.ensureVisible(inTab(tab, find.text('Clear')));
      await t.tap(inTab(tab, find.text('Clear')));
      await t.pumpAndSettle();
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Clear')));
      await t.pumpAndSettle();
    }

    testWidgets('two VP tabs, a date -> a different date: 409, the current date is shown, a deliberate retry '
        'saves the chosen date; the exam choice and the exam name are untouched', (t) async {
      await showTwoTabs(t);
      expect(dateIn(t, 'tabA'), 'Tue 15 Dec 2026');
      await pickDateIn(t, 'tabA', 20);
      expect(fake.resultDate, DateTime(2026, 12, 20));
      expect(dateIn(t, 'tabB'), 'Tue 15 Dec 2026'); // tab B still shows what it loaded

      await pickIn(t, 'tabB', 'Mock Exams'); // an exam the VP is still choosing (not saved)
      await pickDateIn(t, 'tabB', 22);
      expect(fake.expectedDates, [DateTime(2026, 12, 15), DateTime(2026, 12, 15)]);
      expect(fake.resultDate, DateTime(2026, 12, 20)); // not overwritten
      expect(find.text('The Result Date was changed'), findsOneWidget);
      final question = dialogText(t);
      expect(question, contains('changed from Tue 15 Dec 2026 to Sun 20 Dec 2026 in another session'));
      expect(question, contains('Nothing was saved yet'));
      expect(question, contains('Change it from Sun 20 Dec 2026 to Tue 22 Dec 2026?'));
      expect(dateIn(t, 'tabB'), 'Sun 20 Dec 2026'); // the current date is on screen behind the dialog

      await t.tap(find.text('Set Tue 22 Dec 2026'));
      await t.pumpAndSettle();
      expect(fake.expectedDates.last, DateTime(2026, 12, 20)); // retried against the current date
      expect(fake.resultDate, DateTime(2026, 12, 22));
      expect(dateIn(t, 'tabB'), 'Tue 22 Dec 2026');
      expect(find.textContaining('Result Date set to Tue 22 Dec 2026'), findsOneWidget);
      // the exam name was not saved or changed, and the VP's unsaved exam choice is still there
      expect(fake.examSaves, isEmpty);
      expect(fake.examName, 'Final Term');
      expect(t.widget<OutlinedButton>(inTab('tabB', find.byKey(const Key('saveExamButton')))).onPressed, isNotNull);
    });

    testWidgets('two VP tabs: Cancel keeps the server\'s current date and says nothing was saved', (t) async {
      await showTwoTabs(t);
      await pickDateIn(t, 'tabA', 20);
      await pickDateIn(t, 'tabB', 22);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(fake.resultDate, DateTime(2026, 12, 20));
      expect(fake.resultDateSaves, 2); // no second try
      expect(dateIn(t, 'tabB'), 'Sun 20 Dec 2026');
      expect(find.text('Not saved. The Result Date is Sun 20 Dec 2026 (changed in another session).'), findsOneWidget);
      expect(find.textContaining('Result Date set to Tue 22 Dec 2026'), findsNothing);
    });

    testWidgets('two VP tabs, not set -> a date: the other tab must confirm against the new date', (t) async {
      fake.resultDate = null;
      await showTwoTabs(t);
      expect(dateIn(t, 'tabB'), 'Not set yet');
      await pickDateIn(t, 'tabA', 20);
      await pickDateIn(t, 'tabB', 22);
      expect(fake.expectedDates, [null, null]);
      expect(dialogText(t), contains('changed from not set to Sun 20 Dec 2026'));
      await t.tap(find.text('Set Tue 22 Dec 2026'));
      await t.pumpAndSettle();
      expect(fake.resultDate, DateTime(2026, 12, 22));
      expect(fake.examName, 'Final Term');
    });

    testWidgets('two VP tabs, a date -> cleared: the other tab\'s change is refused, then confirmed', (t) async {
      await showTwoTabs(t);
      await clearIn(t, 'tabA');
      expect(fake.resultDate, isNull);
      await pickDateIn(t, 'tabB', 22);
      expect(fake.resultDate, isNull); // not overwritten
      expect(dialogText(t), contains('changed from Tue 15 Dec 2026 to not set'));
      expect(dateIn(t, 'tabB'), 'Not set yet');
      await t.tap(find.text('Set Tue 22 Dec 2026'));
      await t.pumpAndSettle();
      expect(fake.resultDate, DateTime(2026, 12, 22));
    });

    testWidgets('two VP tabs: clearing a date that another tab changed asks first', (t) async {
      await showTwoTabs(t);
      await pickDateIn(t, 'tabA', 20);
      await clearIn(t, 'tabB');
      expect(fake.resultDate, DateTime(2026, 12, 20));
      expect(dialogText(t), contains('Clear the Result Date (now Sun 20 Dec 2026)?'));
      await t.tap(find.text('Clear the Result Date'));
      await t.pumpAndSettle();
      expect(fake.resultDate, isNull);
      expect(find.textContaining('Result Date cleared.'), findsOneWidget);
    });

    testWidgets('the other tab already set the same date: nothing to confirm', (t) async {
      await showTwoTabs(t);
      await pickDateIn(t, 'tabA', 20);
      await pickDateIn(t, 'tabB', 20);
      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.resultDate, DateTime(2026, 12, 20));
      expect(find.text('The Result Date is already Sun 20 Dec 2026 (set in another session).'), findsOneWidget);
    });

    testWidgets('no connection while saving the Result Date: "not saved", never a success message', (t) async {
      await showTwoTabs(t);
      fake.saveDateError = AppException(0, 'Cannot connect to the server. Check your internet connection and try again.');
      await pickDateIn(t, 'tabA', 22);
      expect(fake.resultDate, DateTime(2026, 12, 15));
      expect(find.textContaining('Result Date set to'), findsNothing);
      expect(inTab('tabA', find.text('Not saved: Cannot connect to the server. Check your internet connection and try again.')),
          findsOneWidget);
      expect(dateIn(t, 'tabA'), 'Tue 15 Dec 2026'); // the date on screen is still the saved one
    });

    testWidgets('a 409 and then no connection while loading the current date: "not saved", no success', (t) async {
      await showTwoTabs(t);
      await pickDateIn(t, 'tabA', 20);
      fake.loadError = AppException(0, 'Cannot connect to the server. Check your internet connection and try again.');
      await pickDateIn(t, 'tabB', 22);
      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.resultDate, DateTime(2026, 12, 20));
      expect(find.textContaining('Result Date set to'), findsNothing);
      expect(inTab('tabB', find.textContaining('Not saved: Cannot connect to the server.')), findsOneWidget);
    });

    testWidgets('the changed-date confirmation fits a 320 px phone', (t) async {
      await showTwoTabs(t, width: 320);
      await pickDateIn(t, 'tabA', 20);
      await pickDateIn(t, 'tabB', 22);
      expect(find.text('The Result Date was changed'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('an older API without examName: the date part still works', (t) async {
      fake.examName = null;
      await show(t, const ResultDateCard());
      expect(find.text('Active exam: not available from the server yet.'), findsOneWidget);
      expect(find.byKey(const Key('examDropdown')), findsNothing);
      expect(find.text('Tue 15 Dec 2026'), findsOneWidget);
    });

    testWidgets('fits a 320 px phone (custom field open)', (t) async {
      fake.examName = 'A very long custom exam name for the second half of the school year 2026';
      await show(t, const ResultDateCard(), width: 320);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('customExamField')), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- where the exam name is shown
  group('the exam name on other screens', () {
    testWidgets('result card: exam title under the school name, Exam + Result Date rows', (t) async {
      fake.card = ReportCard.fromJson(cardJson());
      await show(t, const ReportCardView(studentId: 6), scroll: false);
      expect(find.text('PRE-BOARD EXAMS - RESULT CARD'), findsOneWidget);
      expect(find.text('Exam'), findsOneWidget);
      expect(find.text('Pre-Board Exams'), findsOneWidget);
      expect(find.text('Result Date'), findsOneWidget);
      expect(find.text('Tue 15 Dec 2026'), findsOneWidget);
      final school = t.getTopLeft(find.text('SLS Montessori School and College'));
      expect(t.getTopLeft(find.text('PRE-BOARD EXAMS - RESULT CARD')).dy, greaterThan(school.dy));
      // the old placeholder is gone: the Performance Review box (none saved yet) is shown instead
      expect(find.textContaining('remarks will be added in a future version'), findsNothing);
      expect(find.text('Performance Review'), findsOneWidget);
      expect(find.text('No performance review yet.'), findsOneWidget);   // this card has no canWriteReview
    });

    testWidgets('result card from an older API: no exam rows, plain title', (t) async {
      fake.card = ReportCard.fromJson(cardJson(examName: null, resultDate: null));
      await show(t, const ReportCardView(studentId: 6), scroll: false);
      expect(find.text('RESULT CARD'), findsOneWidget);
      expect(find.text('Exam'), findsNothing);
      expect(find.text('Result Date'), findsNothing);
    });

    testWidgets('teacher Result Date banner shows the exam (320 px too)', (t) async {
      notificationCenter.inbox = NotificationInbox(
          unreadCount: 0, resultDate: DateTime(2026, 12, 15), daysRemaining: 8, examName: 'Pre-Board Exams', items: const []);
      await show(t, const ResultDateBanner(allSubmitted: false), width: 320);
      expect(find.text('Pre-Board Exams • Result Date: Tue 15 Dec 2026'), findsOneWidget);
      expect(t.takeException(), isNull);

      notificationCenter.inbox = NotificationInbox(
          unreadCount: 0, resultDate: DateTime(2026, 12, 15), daysRemaining: 8, items: const []);
      await show(t, const ResultDateBanner(allSubmitted: false));
      expect(find.text('Result Date: Tue 15 Dec 2026'), findsOneWidget);
      notificationCenter.inbox = NotificationInbox.empty;
    });

    AssignmentMarks physicsMarks(String? exam) => AssignmentMarks(
          assignment: const TeacherAssignment(
            id: 8, classId: 2, className: 'Class 8 - B', subjectName: 'Physics', maxMarks: 60,
            studentCount: 2, enteredCount: 2, isClassPublished: false,
          ),
          rows: const [
            MarkRow(studentId: 1, studentName: 'Sarah', rollNo: '01', obtained: 55),
            MarkRow(studentId: 2, studentName: 'Ahmed', rollNo: '02', obtained: 40),
          ],
          examName: exam,
        );

    for (final width in [320.0, 390.0]) {
      testWidgets('Marks Entry shows the exam ($width px)', (t) async {
        fake.marks = physicsMarks('Test Series 3');
        t.view.physicalSize = Size(width, 844);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const MarksEntryScreen(assignmentId: 8)));
        await t.pumpAndSettle();
        expect(find.text('Exam: Test Series 3'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Review & Submit shows the exam ($width px)', (t) async {
        final m = physicsMarks('Test Series 3');
        await show(
            t,
            ReviewMarksScreen(
                assignment: m.assignment, rows: m.rows, marks: const {1: 55, 2: 40}, examName: m.examName),
            width: width,
            scroll: false);
        expect(find.text('Exam: Test Series 3'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('Marks Entry from an older API: no exam chip', (t) async {
      fake.marks = physicsMarks(null);
      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const MarksEntryScreen(assignmentId: 8)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('examChip')), findsNothing);
      expect(find.text('Students: 2'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- PDF
  group('printable PDF', () {
    test('exam title and Result Date are printed', () async {
      final bytes = await buildReportCardPdf(ReportCard.fromJson(cardJson()), PdfPageFormat.a4);
      final text = pdfText(bytes);
      expect(text, contains('SLS Montessori School and College'));
      expect(text, contains('PRE-BOARD EXAMS - RESULT CARD'));
      expect(text, contains('Pre-Board Exams'));
      expect(text, contains('Result Date'));
      expect(text, contains('Tue 15 Dec 2026'));
      expect(text, isNot(contains('STUDENT RESULT CARD')));
    });

    test('custom exam and no Result Date: no Result Date row', () async {
      final bytes = await buildReportCardPdf(
          ReportCard.fromJson(cardJson(examName: 'Winter Assessment', resultDate: null)), PdfPageFormat.a4);
      final text = pdfText(bytes);
      expect(text, contains('WINTER ASSESSMENT - RESULT CARD'));
      expect(text, isNot(contains('Result Date')));
    });
  });

  test("the API's 409 resultDateChanged answer becomes ResultDateChangedException (null = not set)", () {
    const msg = 'The Result Date was changed to Sun 20 Dec 2026 in another session (you saw Tue 15 Dec 2026). '
        'Nothing was saved. Check the current date and confirm your change again.';
    final e = ResultDateChangedException.fromResponse(
        409, {'message': msg, 'code': 'resultDateChanged', 'resultDate': '2026-12-20'}, msg);
    expect(e, isA<ResultDateChangedException>());
    expect(e!.statusCode, 409);
    expect(e.code, 'resultDateChanged');
    expect(e.currentDate, DateTime(2026, 12, 20));
    expect(e.message, msg);
    // cleared in the other session: the current date is null, still a conflict
    final cleared = ResultDateChangedException.fromResponse(409, {'code': 'resultDateChanged', 'resultDate': null}, 'x');
    expect(cleared, isNotNull);
    expect(cleared!.currentDate, isNull);
    // other answers stay ordinary AppExceptions
    expect(ResultDateChangedException.fromResponse(409, {'code': 'examChanged', 'examName': 'A'}, 'x'), isNull);
    expect(ResultDateChangedException.fromResponse(400, {'code': 'resultDateChanged', 'resultDate': null}, 'x'), isNull);
    expect(ResultDateChangedException.fromResponse(409, {'code': 'resultDateChanged', 'resultDate': 5}, 'x'), isNull);
    expect(ResultDateChangedException.fromResponse(409, {'code': 'resultDateChanged', 'resultDate': '20 Dec'}, 'x'), isNull);
    expect(ResultDateChangedException.fromResponse(409, null, 'x'), isNull);
  });
}
