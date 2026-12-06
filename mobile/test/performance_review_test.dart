// test/performance_review_test.dart
// The Performance Review on the result card, with a FAKE data service (no API, no AI service):
//  - model: the saved review, its source and time from the API; an older API = no review
//  - the box: empty, "AI Review" and "Automated Summary" states; the button only for the people
//    allowed to write it (canWriteReview)
//  - Generate / Regenerate: loading state, the new review, and every error (400, 403, 409 + retry,
//    no connection + retry) keeps the review that was already shown
//  - 320 px and 390 px phones
//  - the printable PDF: "Performance Remarks" with the saved review, or a clean empty state
// Run:  flutter test test/performance_review_test.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/screens/shared/report_card_view.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/services/report_card_pdf.dart';
import 'package:school_grading_app/widgets/app_theme.dart';

import 'pdf_text.dart';

const aiText = "Saad's strongest subject is Biology with 49 out of 60. "
    'Mathematics needs the most attention at 67 out of 100. '
    'Overall Saad scored 275 out of 380, which is 72.4% and grade A, a solid base to build on.';
const fallbackText = "In Final Term, Saad's strongest subject is Biology with 49 out of 60 (81.7%). "
    'Mathematics needs the most attention, at 67 out of 100 (67.0%). '
    'Overall, Saad scored 275 out of 380 (72.4%, grade A), and steady revision will help build on this result.';

Map<String, dynamic> cardJson({String? review, String? source, bool canWrite = true}) => {
      'schoolName': 'SLS Montessori School and College',
      'classId': 3,
      'studentName': 'Saad',
      'rollNo': '01',
      'className': 'Class 9 - A',
      'classTeacherName': 'Teacher Maryam',
      'lines': [
        {'subjectName': 'English', 'maxMarks': 100, 'obtained': 74},
        {'subjectName': 'Mathematics', 'maxMarks': 100, 'obtained': 67},
        {'subjectName': 'Physics', 'maxMarks': 60, 'obtained': 41},
        {'subjectName': 'Chemistry', 'maxMarks': 60, 'obtained': 44},
        {'subjectName': 'Biology', 'maxMarks': 60, 'obtained': 49},
      ],
      'totalObtained': 275,
      'totalMax': 380,
      'percentage': 72.4,
      'grade': 'A',
      'isComplete': true,
      'isPublished': false,
      'canPrint': true,
      'canWriteReview': canWrite,
      'examName': 'Final Term',
      'resultDate': '2026-12-15',
      'aiReview': review,
      'aiReviewSource': source,
      'aiReviewUpdatedAt': review == null ? null : '2026-12-07T09:15:00Z',
    };

// ---------------------------------------------------------------- fake data service
class FakeReviews implements DataService {
  Map<String, dynamic> card = cardJson();
  int writes = 0;
  // what the next POST .../ai-review does: answers, throws, or waits for the test
  Future<PerformanceReview> Function() next = () async => PerformanceReview.fromJson({
        'aiReview': aiText,
        'aiReviewSource': 'ai',
        'aiReviewUpdatedAt': '2026-12-07T10:30:00Z',
      });

  @override
  Future<ReportCard> getReportCard(int studentId) async => ReportCard.fromJson(card);

  @override
  Future<PerformanceReview> writeReview(int studentId) {
    writes++;
    return next();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used by these tests');
}

late FakeReviews fake;

Future<void> showCard(WidgetTester t, {double width = 390}) async {
  t.view.physicalSize = Size(width, 1400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const ReportCardView(studentId: 11)));
  await t.pumpAndSettle();
}

Future<void> tapWrite(WidgetTester t) async {
  await t.ensureVisible(find.byKey(const Key('writeReview')));
  await t.tap(find.byKey(const Key('writeReview')));
}

String badge(WidgetTester t) =>
    t.widget<Text>(find.descendant(of: find.byKey(const Key('reviewSource')), matching: find.byType(Text))).data!;

bool writeButtonEnabled(WidgetTester t) =>
    t.widget<ButtonStyleButton>(find.byKey(const Key('writeReview'))).onPressed != null;

void main() {
  setUp(() {
    fake = FakeReviews();
    dataService = fake;
  });

  // ---------------------------------------------------------------- model
  group('model', () {
    test('a saved review, its source and time come from the result card', () {
      final card = ReportCard.fromJson(cardJson(review: aiText, source: 'ai'));
      expect(card.review!.text, aiText);
      expect(card.review!.isAi, isTrue);
      expect(card.review!.sourceLabel, 'AI Review');
      expect(card.review!.updatedAt, DateTime.utc(2026, 12, 7, 9, 15).toLocal());
      expect(card.canWriteReview, isTrue);

      final summary = ReportCard.fromJson(cardJson(review: fallbackText, source: 'fallback'));
      expect(summary.review!.sourceLabel, 'Automated Summary');
    });

    test('no review saved, or an older API without the fields: no review, no button', () {
      expect(ReportCard.fromJson(cardJson()).review, isNull);
      final old = cardJson()..remove('aiReview')..remove('aiReviewSource')..remove('aiReviewUpdatedAt')..remove('canWriteReview');
      final card = ReportCard.fromJson(old);
      expect(card.review, isNull);
      expect(card.canWriteReview, isFalse);
    });
  });

  // ---------------------------------------------------------------- the three states
  group('states', () {
    testWidgets('empty: no review yet + Generate Review', (t) async {
      await showCard(t);
      expect(find.textContaining('remarks will be added in a future version'), findsNothing);
      expect(find.text('Performance Review'), findsOneWidget);
      expect(find.text('No performance review yet. Generate one from the marks entered so far.'), findsOneWidget);
      expect(find.text('Generate Review'), findsOneWidget);
      expect(find.byKey(const Key('reviewSource')), findsNothing);
    });

    testWidgets('empty and not allowed to write: no button', (t) async {
      fake.card = cardJson(canWrite: false);
      await showCard(t);
      expect(find.text('No performance review yet.'), findsOneWidget);
      expect(find.byKey(const Key('writeReview')), findsNothing);
    });

    testWidgets('AI review: text, "AI Review" badge, time, Regenerate Review', (t) async {
      fake.card = cardJson(review: aiText, source: 'ai');
      await showCard(t);
      expect(find.text(aiText), findsOneWidget);
      expect(badge(t), 'AI Review');
      expect(find.textContaining('Updated Mon 7 Dec 2026'), findsOneWidget);
      expect(find.text('Regenerate Review'), findsOneWidget);
    });

    testWidgets('fallback review: "Automated Summary" badge (never called AI)', (t) async {
      fake.card = cardJson(review: fallbackText, source: 'fallback');
      await showCard(t);
      expect(find.text(fallbackText), findsOneWidget);
      expect(badge(t), 'Automated Summary');
      expect(find.text('AI Review'), findsNothing);
    });

    testWidgets('a saved review is shown read-only to someone who cannot write it', (t) async {
      fake.card = cardJson(review: fallbackText, source: 'fallback', canWrite: false);
      await showCard(t);
      expect(find.text(fallbackText), findsOneWidget);
      expect(find.byKey(const Key('writeReview')), findsNothing);
    });
  });

  // ---------------------------------------------------------------- generate / regenerate
  group('generate and regenerate', () {
    testWidgets('loading state, then the new review with its badge', (t) async {
      final answer = Completer<PerformanceReview>();
      fake.next = () => answer.future;
      await showCard(t);
      await tapWrite(t);
      await t.pump();
      expect(find.text('Writing review...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(writeButtonEnabled(t), isFalse);
      await t.tap(find.byKey(const Key('writeReview')), warnIfMissed: false);   // disabled: no second request
      expect(fake.writes, 1);

      answer.complete(PerformanceReview.fromJson(
          {'aiReview': aiText, 'aiReviewSource': 'ai', 'aiReviewUpdatedAt': '2026-12-07T10:30:00Z'}));
      await t.pumpAndSettle();
      expect(find.text(aiText), findsOneWidget);
      expect(badge(t), 'AI Review');
      expect(find.text('Regenerate Review'), findsOneWidget);
      expect(find.text('Performance review saved (AI Review).'), findsOneWidget);
    });

    testWidgets('regenerate with the automated summary changes the badge', (t) async {
      fake.card = cardJson(review: aiText, source: 'ai');
      fake.next = () async => PerformanceReview.fromJson({
            'aiReview': fallbackText,
            'aiReviewSource': 'fallback',
            'aiReviewUpdatedAt': '2026-12-07T11:00:00Z',
            'fallbackReason': 'the AI service answered 503',
          });
      await showCard(t);
      await tapWrite(t);
      await t.pumpAndSettle();
      expect(find.text(fallbackText), findsOneWidget);
      expect(find.text(aiText), findsNothing);
      expect(badge(t), 'Automated Summary');
    });

    testWidgets('409 while regenerating: old review kept, clear message, Try again works', (t) async {
      fake.card = cardJson(review: fallbackText, source: 'fallback');
      fake.next = () async => throw AppException(409,
          'The marks, subjects or exam name changed while the review was being written, so it was not saved. Please try again.');
      await showCard(t);
      await tapWrite(t);
      await t.pumpAndSettle();
      expect(find.text(fallbackText), findsOneWidget);   // still shown
      expect(badge(t), 'Automated Summary');
      expect(find.textContaining('changed while the review was being written'), findsOneWidget);
      expect(find.byKey(const Key('retryReview')), findsOneWidget);

      fake.next = () async => PerformanceReview.fromJson(
          {'aiReview': aiText, 'aiReviewSource': 'ai', 'aiReviewUpdatedAt': '2026-12-07T10:30:00Z'});
      await t.ensureVisible(find.byKey(const Key('retryReview')));
      await t.tap(find.byKey(const Key('retryReview')));
      await t.pumpAndSettle();
      expect(fake.writes, 2);
      expect(find.text(aiText), findsOneWidget);
      expect(find.byKey(const Key('reviewError')), findsNothing);
    });

    testWidgets('no connection: review kept, message, Try again', (t) async {
      fake.card = cardJson(review: aiText, source: 'ai');
      fake.next = () async => throw AppException(0, 'Cannot connect to the server. Check your internet connection and try again.');
      await showCard(t);
      await tapWrite(t);
      await t.pumpAndSettle();
      expect(find.text(aiText), findsOneWidget);
      expect(find.textContaining('Cannot connect to the server.'), findsOneWidget);
      expect(find.textContaining('The review was not changed.'), findsOneWidget);
      expect(find.byKey(const Key('retryReview')), findsOneWidget);
    });

    testWidgets('400 (no marks yet) and 403 (not allowed): the API message, no Try again', (t) async {
      fake.next = () async =>
          throw AppException(400, 'No marks have been entered for Areeba yet, so there is nothing to review. Try again when marks are entered.');
      await showCard(t);
      await tapWrite(t);
      await t.pumpAndSettle();
      expect(find.textContaining('No marks have been entered for Areeba yet'), findsOneWidget);
      expect(find.byKey(const Key('retryReview')), findsNothing);
      expect(find.text('Generate Review'), findsOneWidget);

      fake.next = () async => throw AppException(403,
          'Only the Class Teacher of Class 9 - A, the Principal / VP or the Admin can write a Performance Review.');
      await tapWrite(t);
      await t.pumpAndSettle();
      expect(find.textContaining('Only the Class Teacher of Class 9 - A'), findsOneWidget);
      expect(find.byKey(const Key('retryReview')), findsNothing);
    });
  });

  // ---------------------------------------------------------------- narrow phones
  for (final width in [320.0, 390.0]) {
    testWidgets('fits a ${width.toInt()} px phone: long review, badge, error and buttons', (t) async {
      final long = List.filled(18, 'Biology stays the strongest subject with 49 out of 60.').join(' ');
      fake.card = cardJson(review: long, source: 'ai');
      fake.next = () async => throw AppException(0, 'Cannot connect to the server. Check your internet connection and try again.');
      await showCard(t, width: width);
      await tapWrite(t);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('reviewError')), findsOneWidget);
      expect(find.byKey(const Key('retryReview')), findsOneWidget);
      final box = t.getRect(find.byKey(const Key('performanceReview')));
      expect(box.right, lessThanOrEqualTo(width));
    });
  }

  // ---------------------------------------------------------------- printable PDF
  group('PDF', () {
    test('Performance Remarks: the saved review, who wrote it and when', () async {
      final card = ReportCard.fromJson(cardJson(review: aiText, source: 'ai'));
      final text = pdfText(await buildReportCardPdf(card, PdfPageFormat.a4, printedOn: DateTime(2026, 12, 7)));
      expect(text, contains('Performance Remarks'));
      expect(text, contains('AI Review - Mon 7 Dec 2026'));
      expect(text, contains('Mathematics needs the most attention'));
      expect(text, contains('Printed on 07/12/2026'));
    });

    test('Automated Summary label, and a clean line when there is no review', () async {
      final summary = ReportCard.fromJson(cardJson(review: fallbackText, source: 'fallback'));
      expect(pdfText(await buildReportCardPdf(summary, PdfPageFormat.a4)), contains('Automated Summary'));

      final none = pdfText(await buildReportCardPdf(ReportCard.fromJson(cardJson()), PdfPageFormat.a4));
      expect(none, contains('Performance Remarks'));
      expect(none, contains('No performance remarks have been written for this result card yet.'));
      expect(none, isNot(contains('AI Review')));
    });

    for (final complete in [true, false]) {
      test('the longest review (1000 characters) still fits on one page (${complete ? 'complete' : 'incomplete'} card)', () async {
        final longest = List.filled(20, 'Biology stays the strongest subject with 49 out of 60.').join(' ').substring(0, 1000);
        final json = cardJson(review: longest, source: 'ai');
        if (!complete) {
          // a pending subject + a draft: the "Incomplete: ..." line is printed as well
          json['lines'] = [
            ...(json['lines'] as List).take(3),
            {'subjectName': 'Chemistry', 'maxMarks': 60, 'obtained': 44, 'isSubmitted': false},
            {'subjectName': 'Biology', 'maxMarks': 60, 'obtained': null},
          ];
          json['isComplete'] = false;
          json['percentage'] = null;
          json['grade'] = null;
        }
        final bytes = await buildReportCardPdf(ReportCard.fromJson(json), PdfPageFormat.a4);
        final raw = String.fromCharCodes(bytes);
        expect(RegExp(r'/Type\s*/Page[^s]').allMatches(raw).length, 1);
        final text = pdfText(bytes);
        expect(text, contains(longest.substring(longest.length - 40).split(' ').last));   // the end of the review
        expect(text, contains('Printed on'));     // the footer is still drawn
        expect(text, contains('Principal'));
        if (!complete) expect(text, contains('Incomplete:'));
      });
    }

    test('characters the PDF font cannot draw are replaced, not lost', () {
      expect(pdfSafeText('Saad’s “best” – well done… \u{1F600}'), 'Saad\'s "best" - well done... ?');
    });
  });
}
