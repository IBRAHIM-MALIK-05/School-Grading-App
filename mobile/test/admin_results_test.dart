// test/admin_results_test.dart
// The Admin can reach the result cards: Admin Panel > Classes > "View Results" opens the class's
// status (the same screen as the Principal / VP), and from there a student's result card, where
// the Admin may Generate / Regenerate the Performance Review (the API allows it) but not print.
// Someone the API refuses (a subject teacher who is not the Class Teacher: 403) sees the API's
// message and no review button. FAKE data service, 320 px and 390 px.
//
// The Classes card layout: at 320 px and 390 px, with short and long class names, 0 and a large
// number of students, and text scale 1.0 / 1.5 / 2.0, nothing overflows (any overflow fails the
// test) or is cut off, and View Results, Edit and Delete can each still be tapped and do their job.
// Run:  flutter test test/admin_results_test.dart

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/class_tracker.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/models/school_class.dart';
import 'package:school_grading_app/models/student.dart';
import 'package:school_grading_app/screens/admin/class_editor_screen.dart';
import 'package:school_grading_app/screens/admin/manage_classes_screen.dart';
import 'package:school_grading_app/screens/shared/report_card_view.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/widgets/app_theme.dart';

const class9A = SchoolClass(
  id: 3,
  gradeName: 'Class 9',
  section: 'A',
  classTeacherId: 5,
  classTeacherName: 'Teacher Maryam',
  studentCount: 1,
  isPublished: false,
  subjects: [
    ClassSubject(assignmentId: 12, subjectId: 2, subjectName: 'Mathematics', maxMarks: 100,
        teacherId: 5, teacherName: 'Teacher Maryam', isSubmitted: true),
  ],
);

const reviewText = "In Final Term, Saad's strongest subject is Mathematics with 67 out of 100 (67.0%). "
    'More subjects need marks before strengths and weaker areas can be compared. '
    'Overall, Saad scored 67 out of 100 (67.0%, grade C), and steady revision will help build on this result.';

Map<String, dynamic> cardJson({required bool canWrite, required bool canPrint}) => {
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
      'canPrint': canPrint,
      'canWriteReview': canWrite,
      'examName': 'Final Term',
      'resultDate': null,
      'aiReview': null,
      'aiReviewSource': null,
      'aiReviewUpdatedAt': null,
    };

class FakeAdmin implements DataService {
  List<SchoolClass> classes = const [class9A]; // what GET /overview lists
  Object? cardError; // the API refuses the card (e.g. 403 for a subject teacher)
  bool asAdmin = true;
  int trackerLoads = 0;
  int writes = 0;
  final cardRequests = <int>[];

  @override
  Future<SchoolOverview> getOverview() async => SchoolOverview(
      sections: classes.length, students: 1, teachers: 1, cardsReady: 0, pendingSubjects: 0, classes: classes);

  // the class editor (Edit) loads these
  @override
  Future<List<SubjectInfo>> getSubjects() async => const [];
  @override
  Future<List<AppUser>> getUsers() async => const [];

  @override
  Future<ClassTracker> getClassTracker(int classId) async {
    trackerLoads++;
    return ClassTracker(
      schoolClass: classes.firstWhere((c) => c.id == classId),
      subjects: [
        SubjectStatus(
          assignmentId: 12,
          teacherId: 5,
          subjectName: 'Mathematics',
          maxMarks: 100,
          teacherName: 'Teacher Maryam',
          enteredCount: 1,
          studentCount: 1,
          submittedAt: DateTime(2026, 12, 6, 14),
        ),
      ],
      students: const [Student(id: 11, fullName: 'Saad', rollNo: '01', classId: 3)],
      readiness: const [StudentReadiness(studentId: 11, fullName: 'Saad', rollNo: '01', isReady: true, waitingOn: [])],
    );
  }

  @override
  Future<ReportCard> getReportCard(int studentId) async {
    cardRequests.add(studentId);
    if (cardError != null) throw cardError!;
    // the Admin may write a review but not print (only the Class Teacher prints)
    return ReportCard.fromJson(cardJson(canWrite: asAdmin, canPrint: false));
  }

  @override
  Future<PerformanceReview> writeReview(int studentId) async {
    writes++;
    return PerformanceReview.fromJson(
        {'aiReview': reviewText, 'aiReviewSource': 'fallback', 'aiReviewUpdatedAt': '2026-12-07T10:30:00Z', 'aiReviewVersion': PerformanceReview.currentVersion});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used by these tests');
}

late FakeAdmin fake;

Future<void> setWidth(WidgetTester t, double width) async {
  t.view.physicalSize = Size(width, 1400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  setUp(() {
    fake = FakeAdmin();
    dataService = fake;
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('Admin: Classes > View Results > a student\'s card > Generate and Regenerate Review '
        '(${width.toInt()} px)', (t) async {
      await setWidth(t, width);
      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const Scaffold(body: ClassesTab())));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull); // the class list itself must not overflow either

      // the class card has a clear "View Results" button
      final button = find.byKey(const Key('viewResults3'));
      expect(button, findsOneWidget);
      expect(find.text('View Results'), findsOneWidget);
      expect(t.getRect(button).right, lessThanOrEqualTo(width));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(fake.trackerLoads, 1);
      expect(find.text('Class Status'), findsOneWidget); // view-only status (not "My Class")
      expect(find.text('Publish results'), findsNothing);

      // the student's result card
      await t.scrollUntilVisible(find.text('View Result Card'), 200);
      await t.tap(find.text('View Result Card'));
      await t.pumpAndSettle();
      expect(fake.cardRequests, [11]);
      expect(find.text('Result Card'), findsOneWidget);
      expect(find.text('Print / Save PDF'), findsNothing); // the Admin does not print

      // Generate, then Regenerate the review
      await t.ensureVisible(find.byKey(const Key('writeReview')));
      expect(find.text('Generate Review'), findsOneWidget);
      await t.tap(find.byKey(const Key('writeReview')));
      await t.pumpAndSettle();
      expect(find.text(reviewText), findsOneWidget);
      expect(find.text('Regenerate Review'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('writeReview')));
      await t.tap(find.byKey(const Key('writeReview')));
      await t.pumpAndSettle();
      expect(fake.writes, 2);
      expect(t.takeException(), isNull);
      expect(t.getRect(find.byKey(const Key('performanceReview'))).right, lessThanOrEqualTo(width));
    });
  }

  // ---------------------------------------------------------------- the Classes card layout
  group('Classes card layout', () {
    const longName = SchoolClass(
      id: 7,
      gradeName: 'Class 10 Advanced Placement Science',
      section: 'Blue-Gold Evening Section',
      classTeacherId: 5,
      classTeacherName: 'Teacher Muhammad Abdullah Rehman Siddiqui',
      studentCount: 1234,
      isPublished: false,
      subjects: [
        ClassSubject(assignmentId: 31, subjectId: 9, subjectName: 'Computer Science and Information Technology',
            maxMarks: 100, teacherId: 5, teacherName: 'Teacher Muhammad Abdullah Rehman Siddiqui', isSubmitted: false),
      ],
    );
    const shortEmpty = SchoolClass(
      id: 8,
      gradeName: 'KG',
      section: 'A',
      classTeacherId: null,
      classTeacherName: null,
      studentCount: 0,
      isPublished: false,
      subjects: [],
    );

    Future<void> pumpClasses(WidgetTester t, double width, double scale) async {
      await setWidth(t, width);
      await t.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const Scaffold(body: ClassesTab()),
      ));
      await t.pumpAndSettle();
    }

    // the control is fully on screen, then tapped
    Future<void> tapOnScreen(WidgetTester t, Finder f, double width) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      final r = t.getRect(f);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(width));
      await t.tap(f);
      await t.pumpAndSettle();
    }

    for (final width in [320.0, 390.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        for (final c in [class9A, longName, shortEmpty]) {
          testWidgets('${c.name} (${c.studentCount} students) at ${width.toInt()} px, text x$scale: '
              'no overflow; View Results, Edit and Delete work', (t) async {
            fake.classes = [c];
            await pumpClasses(t, width, scale);
            expect(t.takeException(), isNull);
            expect(find.textContaining('${c.studentCount} student'), findsOneWidget);
            // nothing on the card is cut off either (a Chip fades a label that does not fit: no error)
            final texts = find.descendant(of: find.byType(Card), matching: find.byType(RichText));
            expect(texts, findsWidgets);
            for (final p in t.renderObjectList<RenderParagraph>(texts)) {
              expect(p.didExceedMaxLines || p.debugHasOverflowShader, isFalse,
                  reason: 'cut off: "${p.text.toPlainText()}"');
            }

            // Delete: the confirmation for THIS class (cancelled)
            await tapOnScreen(t, find.byTooltip('Delete ${c.name}'), width);
            expect(find.text('Delete ${c.name}?'), findsOneWidget);
            await t.tap(find.text('Cancel'));
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);

            // Edit: opens the editor for THIS class
            await tapOnScreen(t, find.bySemanticsLabel('Edit ${c.name}'), width);
            expect(find.byType(ClassEditorScreen), findsOneWidget);
            expect(t.widget<ClassEditorScreen>(find.byType(ClassEditorScreen)).existing!.id, c.id);
            Navigator.of(t.element(find.byType(ClassEditorScreen))).pop();
            await t.pumpAndSettle();

            // View Results: the class's status
            await tapOnScreen(t, find.byKey(Key('viewResults${c.id}')), width);
            expect(fake.trackerLoads, 1);
            expect(find.text('Class Status'), findsOneWidget);
          });
        }
      }
    }
  });

  testWidgets('a subject teacher the API refuses (403): the message, no review and no review button', (t) async {
    await setWidth(t, 390);
    fake.cardError = AppException(403, 'Only the Class Teacher of Class 9 - A can view this.');
    await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const ReportCardView(studentId: 11)));
    await t.pumpAndSettle();
    expect(find.textContaining('Only the Class Teacher of Class 9 - A'), findsOneWidget);
    expect(find.byKey(const Key('writeReview')), findsNothing);
    expect(find.byKey(const Key('performanceReview')), findsNothing);
    expect(fake.writes, 0);
  });
}
