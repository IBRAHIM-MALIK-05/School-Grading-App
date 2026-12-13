// test/report_card_pdf_test.dart
// Builds the printable result card PDF (no printer needed) and saves a sample
// to docs/samples/result_card_sample.pdf so its layout can be checked.
// The exam name and Result Date come from the API (set by the Principal / VP); the sample
// uses the demo exam "Final Term" and a Result Date of Tue 15 Dec 2026.
// Deterministic synthetic fixture: the demo student Sarah, a saved Performance Review (the
// API's Automated Summary for exactly these marks) and a fixed "Printed on" date.
// Run:  flutter test test/report_card_pdf_test.dart

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/services/report_card_pdf.dart';

import 'pdf_text.dart';

void main() {
  // Same numbers as Sarah (8-B) in the demo data
  final card = ReportCard.fromJson({
    'schoolName': 'SLS Montessori School and College',
    'classId': 2,
    'studentName': 'Sarah',
    'rollNo': '01',
    'className': 'Class 8 - B',
    'classTeacherName': 'Teacher Sania',
    'lines': [
      {'subjectName': 'English', 'maxMarks': 100, 'obtained': 85},
      {'subjectName': 'Mathematics', 'maxMarks': 100, 'obtained': 92},
      {'subjectName': 'Physics', 'maxMarks': 60, 'obtained': 55},
      {'subjectName': 'Chemistry', 'maxMarks': 60, 'obtained': 48},
      {'subjectName': 'Biology', 'maxMarks': 60, 'obtained': 52},
    ],
    'totalObtained': 332,
    'totalMax': 380,
    'percentage': 87.4,
    'grade': 'A+',
    'isComplete': true,
    'isPublished': true,
    'canPrint': true,
    'examName': 'Final Term',
    'resultDate': '2026-12-15',
    'aiReview': "In Final Term, Sarah's strongest subject is Mathematics with 92 out of 100 (92.0%). "
        'Results are consistently strong, with every subject at 80.0% or above. '
        'Overall, Sarah scored 332 out of 380 (87.4%, grade A+), and steady revision will help build on this result.',
    'aiReviewSource': 'fallback',
    'aiReviewUpdatedAt': '2026-12-07T09:00:00Z',
    'aiReviewVersion': PerformanceReview.currentVersion,
    'aiReviewNeedsRefresh': false,
  });

  test('result card PDF is a valid one-page PDF', () async {
    final bytes = await buildReportCardPdf(card, PdfPageFormat.a4, printedOn: DateTime(2026, 12, 7));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(1000));

    // The printed text: exam title under the school name, Exam + Result Date rows
    final text = pdfText(bytes);
    expect(text, contains('SLS Montessori School and College'));
    expect(text, contains('FINAL TERM - RESULT CARD'));
    expect(text, contains('Exam Final Term'));
    expect(text, contains('Result Date Tue 15 Dec 2026'));
    expect(text, contains('Sarah'));
    // the saved Performance Review, labelled with who wrote it
    expect(text, contains('Performance Remarks'));
    expect(text, contains('Automated Summary - Mon 7 Dec 2026'));
    expect(text, contains("Sarah's strongest subject is Mathematics with 92 out of 100"));
    expect(text, contains('grade A+'));
    expect(text, contains('Printed on 07/12/2026'));
    expect(RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length, 1);   // one page

    final out = File('../docs/samples/result_card_sample.pdf');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(fixedMetadata(bytes));
  });
}

// The pdf package always stamps the current time (/CreationDate) and a random file /ID.
// For the committed sample both are replaced with fixed values OF THE SAME LENGTH (so every
// byte offset in the file stays valid): the same fixture then gives the same file every time.
Uint8List fixedMetadata(Uint8List bytes) {
  var raw = latin1.decode(bytes);
  raw = raw.replaceAllMapped(RegExp(r'/CreationDate\(D:\d{14}Z\)'), (_) => '/CreationDate(D:20261207090000Z)');
  raw = raw.replaceAllMapped(RegExp(r'<([0-9a-f]+)>'), (m) {
    final hex = m[1]!;
    return hex.length >= 32 && raw.contains('/ID[<$hex>') ? '<${'5a' * (hex.length ~/ 2)}>' : m[0]!;
  });
  final fixed = Uint8List.fromList(latin1.encode(raw));
  expect(fixed.length, bytes.length);
  return fixed;
}
