// test/exam_name_changes_test.dart
// The Principal / VP renames the active exam while a teacher is working (FAKE data service):
//  - Marks Entry: Review & Submit checks the exam first; a rename while Marks Entry OR the
//    Review screen is open stops the final submit, explains it, shows the current name and
//    keeps every typed mark; a failed check submits nothing; Save Progress points it out
//  - A rename AFTER the app's checks (the submission already on its way): the API refuses it
//    with 409 "examChanged" (nothing saved); the app shows the current name, explains, keeps
//    the typed marks and needs a new review + confirm. The final submit sends the reviewed
//    exam name, Save Progress does not; the 409 answer is turned into ExamChangedException
//  - Result card: Print / Save PDF loads the card again first; a rename (or new Result Date)
//    while the card is open is shown and printed only after confirming; a failed refresh
//    prints nothing
//  - Teacher Dashboard: the active exam is shown even without a Result Date
//  - A 100-character exam name is shown in full on Marks Entry and Review (320 + 390 px)
// Run:  flutter test test/exam_name_changes_test.dart

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:school_grading_app/models/app_notification.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/assignment.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/screens/shared/report_card_view.dart';
import 'package:school_grading_app/screens/teacher/marks_entry.dart';
import 'package:school_grading_app/screens/teacher/review_marks_screen.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/services/notification_center.dart';
import 'package:school_grading_app/services/report_card_pdf.dart';
import 'package:school_grading_app/widgets/app_theme.dart';
import 'package:school_grading_app/widgets/notification_bell.dart';

import 'pdf_text.dart';

// ---------------------------------------------------------------- fake data service
class FakeServer implements DataService {
  @override
  AppUser? get currentUser =>
      const AppUser(id: 4, fullName: 'Teacher Usman', loginId: 'usman@school.com', role: 'teacher');

  // ----- marks (Physics 8-B)
  late AssignmentMarks marks; // what GET /assignments/8/marks returns now
  Object? marksLoadError; // set = that GET fails
  int marksLoads = 0;
  final saves = <(Map<int, int?>, bool)>[]; // (marks, submit) of every save the server accepted

  @override
  Future<AssignmentMarks> getAssignmentMarks(int assignmentId) async {
    marksLoads++;
    if (marksLoadError != null) throw marksLoadError!;
    return marks;
  }

  // The VP renames the exam AFTER the app's own checks, while the final submission is on its
  // way (only the API's check in the save transaction can catch this one)
  String? renameWhileSubmitting;
  final sentExamNames = <String?>[]; // examName of every save request (accepted or not)

  @override
  Future<void> saveMarks(int assignmentId, Map<int, int?> byStudent,
      {required bool submit, String? examName}) async {
    sentExamNames.add(examName);
    if (submit && renameWhileSubmitting != null) {
      renameExam(renameWhileSubmitting!);
      renameWhileSubmitting = null;
    }
    // Same rules as the API: a final submit names the reviewed exam, and it must be the active one
    if (submit && examName == null) {
      throw AppException(400, 'Nothing was saved: this version of the app cannot final submit marks.');
    }
    if (submit && examName != marks.examName) {
      throw ExamChangedException(
          'The Principal / VP changed the active exam from "$examName" to "${marks.examName}". '
          'Nothing was saved or submitted. Please review your marks and submit again.',
          marks.examName!);
    }
    saves.add((Map.of(byStudent), submit));
    marks = AssignmentMarks(
      assignment: marks.assignment.afterSave(byStudent, submit: submit),
      rows: [
        for (final r in marks.rows)
          MarkRow(studentId: r.studentId, studentName: r.studentName, rollNo: r.rollNo, obtained: byStudent[r.studentId]),
      ],
      examName: marks.examName,
    );
  }

  // The VP renames the exam (one school-wide label: every response has the new name)
  void renameExam(String name) {
    marks = AssignmentMarks(assignment: marks.assignment, rows: marks.rows, examName: name);
  }

  // ----- result card
  late ReportCard card;
  Object? cardError; // set = GET /students/{id}/report-card fails
  int cardLoads = 0;

  @override
  Future<ReportCard> getReportCard(int studentId) async {
    cardLoads++;
    if (cardError != null) throw cardError!;
    return card;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used by these tests');
}

late FakeServer server;
final printed = <ReportCard>[]; // every card sent to the print dialog

// ---------------------------------------------------------------- test data
// Exactly 100 characters, with spaces so it can wrap
final hundred = ('Winter Combined Assessment ' * 4).substring(0, 100);

AssignmentMarks physics8B(String? exam) => AssignmentMarks(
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

ReportCard saadCard({String exam = 'Final Term', String? resultDate = '2026-12-15'}) => ReportCard.fromJson({
      'schoolName': 'SLS Montessori School and College',
      'classId': 3,
      'studentName': 'Saad',
      'rollNo': '01',
      'className': 'Class 9 - A',
      'classTeacherName': 'Teacher Maryam',
      'lines': [
        {'subjectName': 'English', 'maxMarks': 100, 'obtained': 74},
        {'subjectName': 'Physics', 'maxMarks': 60, 'obtained': 41},
      ],
      'totalObtained': 115,
      'totalMax': 160,
      'percentage': 71.9,
      'grade': 'A',
      'isComplete': true,
      'isPublished': false,
      'canPrint': true,
      'examName': exam,
      'resultDate': resultDate,
    });

// A home screen with a button that opens `screen` (Marks Entry pops itself after a final submit)
Future<void> openFromHome(WidgetTester t, Widget screen, {double width = 390}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

Finder box(int i) => find.byType(TextField).at(i);
String boxText(WidgetTester t, int i) => t.widget<TextField>(box(i)).controller!.text;

Future<void> tapText(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text).last);
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

String dialogText(WidgetTester t) => t
    .widgetList<Text>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Text)))
    .map((w) => w.data ?? '')
    .join('\n');

void main() {
  setUp(() {
    server = FakeServer();
    dataService = server;
    printed.clear();
    ReportCardView.printer = (card) async => printed.add(card);
  });
  tearDown(() => ReportCardView.printer = printReportCard);

  // ---------------------------------------------------------------- 1) Marks Entry
  group('VP renames the exam while a teacher enters marks', () {
    testWidgets('rename while Marks Entry is open: Review & Submit stops, explains, keeps typed marks',
        (t) async {
      server.marks = physics8B('Final Term');
      await openFromHome(t, const MarksEntryScreen(assignmentId: 8));
      expect(find.text('Exam: Final Term'), findsOneWidget);
      await t.enterText(box(0), '50');
      await t.pump();

      server.renameExam('Pre-Board Exams');
      await tapText(t, 'Review & Submit Marks');

      expect(find.byType(ReviewMarksScreen), findsNothing);
      expect(find.text('The active exam has changed'), findsOneWidget);
      final why = dialogText(t);
      expect(why, contains('changed the active exam from "Final Term" to "Pre-Board Exams"'));
      expect(why, contains('Nothing was submitted and your typed marks are kept'));
      expect(server.saves, isEmpty);

      await tapText(t, 'OK');
      expect(find.text('Exam: Pre-Board Exams'), findsOneWidget);
      expect(find.text('Exam: Final Term'), findsNothing);
      expect(find.textContaining('changed the active exam from "Final Term" to "Pre-Board Exams"'), findsOneWidget);
      expect(boxText(t, 0), '50'); // typed mark kept
      expect(boxText(t, 1), '40');

      // Now the teacher reviews with the current name and submits
      await tapText(t, 'Review & Submit Marks');
      expect(find.byType(ReviewMarksScreen), findsOneWidget);
      expect(find.text('Exam: Pre-Board Exams'), findsOneWidget);
      await tapText(t, 'Confirm & Final Submit');
      expect(server.saves.length, 1);
      expect(server.saves.single.$1, {1: 50, 2: 40});
      expect(server.saves.single.$2, true);
      expect(find.byType(MarksEntryScreen), findsNothing); // submitted: back to the subjects
    });

    testWidgets('rename while Review & Submit is open: the final submit is stopped too', (t) async {
      server.marks = physics8B('Final Term');
      await openFromHome(t, const MarksEntryScreen(assignmentId: 8));
      await t.enterText(box(1), '45');
      await t.pump();

      await tapText(t, 'Review & Submit Marks');
      expect(find.byType(ReviewMarksScreen), findsOneWidget);
      expect(find.text('Exam: Final Term'), findsOneWidget);

      server.renameExam('Mock Exams'); // the VP renames it while the review is open
      await tapText(t, 'Confirm & Final Submit');

      expect(server.saves, isEmpty);
      expect(find.text('The active exam has changed'), findsOneWidget);
      expect(dialogText(t), contains('from "Final Term" to "Mock Exams"'));
      await tapText(t, 'OK');
      expect(find.byType(MarksEntryScreen), findsOneWidget);
      expect(find.text('Exam: Mock Exams'), findsOneWidget);
      expect(boxText(t, 0), '55');
      expect(boxText(t, 1), '45'); // typed mark kept
    });

    testWidgets('the exam cannot be checked: nothing is submitted, the reason is shown', (t) async {
      server.marks = physics8B('Final Term');
      await openFromHome(t, const MarksEntryScreen(assignmentId: 8));
      await t.enterText(box(0), '51');
      await t.pump();

      server.marksLoadError = AppException(0, 'Cannot connect to the server.');
      await tapText(t, 'Review & Submit Marks');
      expect(find.text('Not submitted'), findsOneWidget);
      expect(dialogText(t), contains('The active exam could not be checked: Cannot connect to the server.'));
      await tapText(t, 'OK');
      expect(server.saves, isEmpty);
      expect(find.byType(ReviewMarksScreen), findsNothing);
      expect(boxText(t, 0), '51');
      expect(find.text('Exam: Final Term'), findsOneWidget);
    });

    testWidgets('unchanged exam: Review & Submit works as before', (t) async {
      server.marks = physics8B('Final Term');
      await openFromHome(t, const MarksEntryScreen(assignmentId: 8));
      await tapText(t, 'Review & Submit Marks');
      expect(find.text('The active exam has changed'), findsNothing);
      await tapText(t, 'Confirm & Final Submit');
      expect(server.saves.length, 1);
      expect(server.saves.single.$1, {1: 55, 2: 40});
      expect(server.saves.single.$2, true);
      expect(server.sentExamNames, ['Final Term']); // the reviewed exam goes with the submit
    });

    testWidgets("rename after the app's checks: API 409, nothing saved, marks kept, review + confirm again",
        (t) async {
      server.marks = physics8B('Final Term');
      await openFromHome(t, const MarksEntryScreen(assignmentId: 8));
      await t.enterText(box(0), '50');
      await t.pump();
      await tapText(t, 'Review & Submit Marks');
      expect(find.text('Exam: Final Term'), findsOneWidget); // reviewed with this name

      server.renameWhileSubmitting = 'Pre-Board Exams'; // lands between the app's check and the write
      await tapText(t, 'Confirm & Final Submit');

      expect(server.sentExamNames, ['Final Term']);
      expect(server.saves, isEmpty); // the API saved nothing
      expect(find.text('The active exam has changed'), findsOneWidget);
      final why = dialogText(t);
      expect(why, contains('from "Final Term" to "Pre-Board Exams"'));
      expect(why, contains('Nothing was submitted and your typed marks are kept'));
      await tapText(t, 'OK');

      expect(find.byType(MarksEntryScreen), findsOneWidget); // not closed as if submitted
      expect(find.text('Exam: Pre-Board Exams'), findsOneWidget);
      expect(find.textContaining('from "Final Term" to "Pre-Board Exams"'), findsOneWidget);
      expect(boxText(t, 0), '50');
      expect(boxText(t, 1), '40');
      expect(find.textContaining('Unsaved changes'), findsWidgets); // nothing confirmed as saved
      expect(find.text('Final Submitted! The Class Teacher can now see your marks.'), findsNothing);

      // A new review with the current name, confirmed again
      await tapText(t, 'Review & Submit Marks');
      expect(find.text('Exam: Pre-Board Exams'), findsOneWidget);
      await tapText(t, 'Confirm & Final Submit');
      expect(server.sentExamNames, ['Final Term', 'Pre-Board Exams']);
      expect(server.saves.length, 1);
      expect(server.saves.single.$1, {1: 50, 2: 40});
      expect(server.saves.single.$2, true);
      expect(find.byType(MarksEntryScreen), findsNothing);
    });

    testWidgets('Save Progress sends no exam name (only a final submit is checked)', (t) async {
      server.marks = physics8B('Final Term');
      await openFromHome(t, const MarksEntryScreen(assignmentId: 8));
      await t.enterText(box(0), '53');
      await t.pump();
      await tapText(t, 'Save Progress');
      expect(server.sentExamNames, [null]);
      expect(server.saves.single.$2, false);
    });

    test("the API's 409 examChanged answer becomes ExamChangedException", () {
      const msg = 'The Principal / VP changed the active exam from "Final Term" to "Mock Exams". '
          'Nothing was saved or submitted. Please review your marks and submit again.';
      final e = ExamChangedException.fromResponse(
          409, {'message': msg, 'code': 'examChanged', 'examName': 'Mock Exams'}, msg);
      expect(e, isA<ExamChangedException>());
      expect(e!.statusCode, 409);
      expect(e.currentExamName, 'Mock Exams');
      expect(e.message, msg);
      // other 409s stay ordinary AppExceptions (locked class, same-moment save)
      expect(ExamChangedException.fromResponse(409, {'message': 'Marks are locked.'}, 'x'), isNull);
      expect(ExamChangedException.fromResponse(400, {'code': 'examChanged', 'examName': 'A'}, 'x'), isNull);
      expect(ExamChangedException.fromResponse(409, {'code': 'examChanged'}, 'x'), isNull);
      expect(ExamChangedException.fromResponse(409, null, 'x'), isNull);
    });

    testWidgets('Save Progress after a rename: saved as a draft, and the new exam is pointed out',
        (t) async {
      server.marks = physics8B('Final Term');
      await openFromHome(t, const MarksEntryScreen(assignmentId: 8));
      await t.enterText(box(0), '52');
      await t.pump();

      server.renameExam('Test Series 2');
      await tapText(t, 'Save Progress');
      expect(server.saves.length, 1);
      expect(server.saves.single.$1, {1: 52, 2: 40});
      expect(server.saves.single.$2, false);
      expect(find.text('Progress saved. Note: the active exam is now "Test Series 2" (changed by the Principal / VP).'),
          findsOneWidget);
      expect(find.text('Exam: Test Series 2'), findsOneWidget);
      expect(find.textContaining('from "Final Term" to "Test Series 2"'), findsOneWidget);
      expect(boxText(t, 0), '52');
    });
  });

  // ---------------------------------------------------------------- 2) Result card PDF
  group('VP renames the exam while a result card is open', () {
    testWidgets('Print refreshes the card, shows what changed, prints the current card', (t) async {
      server.card = saadCard();
      await openFromHome(t, const ReportCardView(studentId: 11));
      expect(find.text('FINAL TERM - RESULT CARD'), findsOneWidget);

      server.card = saadCard(exam: 'Pre-Board Exams', resultDate: '2026-12-18');
      await tapText(t, 'Print / Save PDF');

      expect(find.text('The result card was updated'), findsOneWidget);
      final why = dialogText(t);
      expect(why, contains('Exam: "Final Term" is now "Pre-Board Exams"'));
      expect(why, contains('Result Date: Tue 15 Dec 2026 is now Fri 18 Dec 2026'));
      expect(printed, isEmpty);

      await tapText(t, 'Cancel'); // look at it first: nothing printed, the screen is current
      expect(printed, isEmpty);
      expect(find.text('PRE-BOARD EXAMS - RESULT CARD'), findsOneWidget);
      expect(find.text('Result Date'), findsOneWidget);
      expect(find.text('Fri 18 Dec 2026'), findsOneWidget);

      await tapText(t, 'Print / Save PDF'); // nothing changed since the refresh: prints at once
      expect(find.byType(AlertDialog), findsNothing);
      expect(printed.length, 1);
      expect(printed.single.examName, 'Pre-Board Exams');

      // ...and the PDF made from it says so
      final text = pdfText(await buildReportCardPdf(printed.single, PdfPageFormat.a4));
      expect(text, contains('PRE-BOARD EXAMS - RESULT CARD'));
      expect(text, contains('Result Date Fri 18 Dec 2026'));
      expect(text, isNot(contains('FINAL TERM')));
    });

    testWidgets('confirming the update prints the refreshed card', (t) async {
      server.card = saadCard();
      await openFromHome(t, const ReportCardView(studentId: 11));
      server.card = saadCard(exam: 'Mock Exams');
      await tapText(t, 'Print / Save PDF');
      await tapText(t, 'Print updated card');
      expect(printed.single.examName, 'Mock Exams');
      expect(server.cardLoads, 2);
    });

    testWidgets('nothing changed: the card is still loaded again, then printed at once', (t) async {
      server.card = saadCard();
      await openFromHome(t, const ReportCardView(studentId: 11));
      await tapText(t, 'Print / Save PDF');
      expect(find.byType(AlertDialog), findsNothing);
      expect(server.cardLoads, 2);
      expect(printed.single.examName, 'Final Term');
    });

    testWidgets('the refresh fails: nothing is printed and the reason is shown', (t) async {
      server.card = saadCard();
      await openFromHome(t, const ReportCardView(studentId: 11));
      server.cardError = AppException(0, 'Cannot connect to the server.');
      await tapText(t, 'Print / Save PDF');
      expect(find.text('Not printed'), findsOneWidget);
      expect(dialogText(t), contains('could not be refreshed: Cannot connect to the server.'));
      expect(dialogText(t), contains('Nothing was printed'));
      await tapText(t, 'OK');
      expect(printed, isEmpty);
      expect(find.text('FINAL TERM - RESULT CARD'), findsOneWidget); // the card is still there
    });

    testWidgets('no longer complete (a mark back to draft): not printed, says why', (t) async {
      server.card = saadCard();
      await openFromHome(t, const ReportCardView(studentId: 11));
      server.card = ReportCard.fromJson({
        'schoolName': 'SLS Montessori School and College', 'classId': 3, 'studentName': 'Saad',
        'rollNo': '01', 'className': 'Class 9 - A', 'classTeacherName': 'Teacher Maryam',
        'lines': [
          {'subjectName': 'English', 'maxMarks': 100, 'obtained': 74},
          {'subjectName': 'Physics', 'maxMarks': 60, 'obtained': 41, 'isSubmitted': false},
        ],
        'totalObtained': 115, 'totalMax': 160, 'isComplete': false, 'isPublished': false,
        'canPrint': true, 'examName': 'Final Term',
      });
      await tapText(t, 'Print / Save PDF');
      expect(find.text('Not printed'), findsOneWidget);
      expect(dialogText(t), contains('cannot be printed now'));
      await tapText(t, 'OK');
      expect(printed, isEmpty);
    });
  });

  // ---------------------------------------------------------------- 3) Teacher Dashboard
  group('Teacher Dashboard banner', () {
    Future<void> banner(WidgetTester t, NotificationInbox inbox, {double width = 390}) async {
      notificationCenter.inbox = inbox;
      addTearDown(() => notificationCenter.inbox = NotificationInbox.empty);
      t.view.physicalSize = Size(width, 844);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: ResultDateBanner(allSubmitted: false))));
      await t.pumpAndSettle();
    }

    testWidgets('no Result Date: the active exam is still shown', (t) async {
      await banner(t, const NotificationInbox(unreadCount: 0, examName: 'Pre-Board Exams', items: []));
      expect(find.text('Active exam: Pre-Board Exams'), findsOneWidget);
      expect(find.text('Result Date not set yet.'), findsOneWidget);
    });

    testWidgets('with a Result Date: exam and date together', (t) async {
      await banner(
          t,
          NotificationInbox(
              unreadCount: 0, resultDate: DateTime(2026, 12, 15), daysRemaining: 8, examName: 'Pre-Board Exams', items: const []));
      expect(find.text('Pre-Board Exams • Result Date: Tue 15 Dec 2026'), findsOneWidget);
    });

    testWidgets('Result Date passed: the exam with the date', (t) async {
      await banner(
          t,
          NotificationInbox(
              unreadCount: 0, resultDate: DateTime(2026, 12, 1), daysRemaining: -6, examName: 'Mock Exams', items: const []));
      expect(find.text('Active exam: Mock Exams'), findsOneWidget);
      expect(find.text('Result Date: Tue 1 Dec 2026 (passed)'), findsOneWidget);
    });

    testWidgets('older API (no exam name, no date): nothing, as before', (t) async {
      await banner(t, NotificationInbox.empty);
      expect(find.byType(Card), findsNothing);
    });

    testWidgets('a 100-character exam without a date fits 320 px', (t) async {
      await banner(t, NotificationInbox(unreadCount: 0, examName: hundred, items: const []), width: 320);
      expect(find.text('Active exam: $hundred'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------------- 4) long names
  group('a 100-character exam name is shown in full', () {
    test('the test name really has 100 characters', () => expect(hundred.length, 100));

    void expectFullText(WidgetTester t, String text) {
      expect(find.text(text), findsOneWidget);
      final widget = t.widget<Text>(find.text(text));
      expect(widget.overflow, isNot(TextOverflow.ellipsis));
      expect(widget.maxLines, isNull);
      final paragraph = t.renderObject<RenderParagraph>(find.text(text));
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.size.height, greaterThan(30), reason: 'wraps onto more than one line');
      expect(t.takeException(), isNull);
    }

    for (final width in [320.0, 390.0]) {
      testWidgets('Marks Entry ($width px)', (t) async {
        server.marks = physics8B(hundred);
        await openFromHome(t, const MarksEntryScreen(assignmentId: 8), width: width);
        expectFullText(t, 'Exam: $hundred');
        expect(find.text('Students: 2'), findsOneWidget); // the info bar still has its counts
        expect(find.text('Sarah'), findsOneWidget); // and the list is still there
      });

      testWidgets('Review & Submit ($width px)', (t) async {
        server.marks = physics8B(hundred);
        await openFromHome(t, const MarksEntryScreen(assignmentId: 8), width: width);
        await tapText(t, 'Review & Submit Marks');
        expect(find.byType(ReviewMarksScreen), findsOneWidget);
        expectFullText(t, 'Exam: $hundred');
      });
    }
  });
}
