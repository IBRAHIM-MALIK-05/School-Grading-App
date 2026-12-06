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

import 'package:flutter/material.dart';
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
  Future<ResultDateInfo> getResultDate() async => info;

  @override
  Future<ResultDateInfo> setExamName(String name) async {
    examSaves.add(name);
    if (saveExamError != null) throw saveExamError!;
    examName = name.trim(); // the API trims too
    return info;
  }

  @override
  Future<ResultDateInfo> setResultDate(DateTime? day) async {
    resultDateSaves++;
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
      expect(find.text('Exam: Pre-Board Exams'), findsOneWidget);
      expect(find.text('Result Date: Tue 15 Dec 2026'), findsOneWidget);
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
      expect(find.textContaining('Exam:'), findsNothing);
      expect(find.textContaining('Result Date:'), findsNothing);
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
}
