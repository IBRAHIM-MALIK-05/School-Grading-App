// lib/services/report_card_pdf.dart
// Builds a formal, printable result card as a PDF (packages: pdf + printing).
// Works on Flutter Web (opens the browser's print dialog, which can also
// "Save as PDF") as well as on Android / Windows.

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/app_notification.dart' show formatDay;
import '../models/report_card.dart';

const _navy = PdfColor.fromInt(0xFF142D4E);
const _lightGrey = PdfColor.fromInt(0xFFF2F5F9);

// Opens the print / save-as-PDF dialog for one result card.
Future<void> printReportCard(ReportCard card) {
  return Printing.layoutPdf(
    name: 'Result card - ${card.studentName} - ${card.className}.pdf',
    onLayout: (format) => buildReportCardPdf(card, format),
  );
}

// printedOn: the "Printed on" date (today when not given; the sample PDF uses a fixed day)
Future<Uint8List> buildReportCardPdf(ReportCard card, PdfPageFormat format, {DateTime? printedOn}) async {
  final doc = pw.Document(
      title: 'Result card - ${card.studentName}${card.examName == null ? '' : ' - ${card.examName}'}',
      author: card.schoolName);
  final now = printedOn ?? DateTime.now();
  final date =
      '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // ---------- School header ----------
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 14),
            color: _navy,
            child: pw.Column(children: [
              pw.Text(card.schoolName,
                  style: pw.TextStyle(
                      color: PdfColors.white, fontSize: 20, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 4),
              // The active exam set by the Principal / VP, e.g. "PRE-BOARD EXAMS - RESULT CARD"
              pw.Text(card.examTitle,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      color: PdfColors.white, fontSize: 13, fontWeight: pw.FontWeight.bold, letterSpacing: 2)),
            ]),
          ),
          pw.SizedBox(height: 6),
          pw.Text(card.isPublished ? 'Final result' : 'Provisional - results not published yet',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                  fontSize: 10,
                  color: card.isPublished ? PdfColors.green800 : PdfColors.orange800)),
          pw.SizedBox(height: 18),

          // ---------- Student details ----------
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: const {0: pw.FlexColumnWidth(1), 1: pw.FlexColumnWidth(2)},
            children: [
              _infoRow('Student Name', card.studentName),
              _infoRow('Roll No.', card.rollNo),
              _infoRow('Class', card.className),
              _infoRow('Class Teacher', card.classTeacherName ?? '-'),
              if (card.examName != null) _infoRow('Exam', card.examName!),
              if (card.resultDate != null) _infoRow('Result Date', formatDay(card.resultDate!)),
            ],
          ),
          pw.SizedBox(height: 18),

          // ---------- Marks ----------
          pw.TableHelper.fromTextArray(
            headers: const ['Subject', 'Maximum Marks', 'Marks Obtained', 'Percentage'],
            data: [
              for (final line in card.lines)
                [
                  line.subjectName,
                  '${line.maxMarks}',
                  line.obtained?.toString() ?? 'Pending',
                  line.obtained == null || line.maxMarks == 0
                      ? '-'
                      : '${(line.obtained! * 100 / line.maxMarks).toStringAsFixed(1)}%',
                ],
            ],
            headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: _navy),
            oddRowDecoration: const pw.BoxDecoration(color: _lightGrey),
            cellAlignment: pw.Alignment.center,
            cellAlignments: {0: pw.Alignment.centerLeft},
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          ),
          pw.SizedBox(height: 14),

          // ---------- Totals ----------
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: _navy, width: 1)),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _total('Total', '${card.totalObtained} / ${card.totalMax}'),
                _total('Percentage',
                    card.percentage == null ? '-' : '${card.percentage!.toStringAsFixed(1)}%'),
                _total('Grade', card.grade ?? '-'),
              ],
            ),
          ),
          if (!card.isComplete)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 8),
              child: pw.Text(
                  card.waitingMessage,
                  style: const pw.TextStyle(color: PdfColors.orange800, fontSize: 10)),
            ),
          pw.SizedBox(height: 14),

          // ---------- Performance Remarks (the saved Performance Review) ----------
          _remarks(card.review),

          pw.Spacer(),

          // ---------- Signatures ----------
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start, // both lines at the same height
            children: [
              _signature('Class Teacher', card.classTeacherName),
              _signature('Principal', null),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Text('Printed on $date',
              textAlign: pw.TextAlign.right,
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        ],
      ),
    ),
  );
  return doc.save();
}

// The saved review, who wrote it, and when; a clean line when there is none yet.
// Outdated or unknown-format reviews are never printed onto an official PDF.
pw.Widget _remarks(PerformanceReview? review) {
  final printable = (review != null && review.isCurrentFormat) ? review : null;
  final source = printable == null
      ? null
      : printable.sourceLabel + (printable.updatedAt == null ? '' : ' - ${formatDay(printable.updatedAt!)}');
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400, width: 0.5)),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Performance Remarks', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _navy)),
            if (source != null) pw.Text(source, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
          ],
        ),
        pw.SizedBox(height: 4),
        printable == null
            ? pw.Text('No performance remarks have been written for this result card yet.',
                style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic, color: PdfColors.grey700))
            : pw.Text(pdfSafeText(printable.text), style: const pw.TextStyle(fontSize: 9, lineSpacing: 1.5)),
      ],
    ),
  );
}

// The built-in PDF font (Helvetica) has no curly quotes, dashes or other special characters:
// use plain ones, and "?" for anything else it cannot draw.
String pdfSafeText(String text) {
  final plain = text
      .replaceAll(RegExp('[\u2018\u2019\u201B]'), "'")
      .replaceAll(RegExp('[\u201C\u201D]'), '"')
      .replaceAll(RegExp('[\u2013\u2014]'), '-')
      .replaceAll('\u2026', '...');
  return String.fromCharCodes(plain.runes.map((c) => c <= 0xFF ? c : 0x3F));
}

pw.TableRow _infoRow(String label, String value) => pw.TableRow(children: [
      pw.Container(
        color: _lightGrey,
        padding: const pw.EdgeInsets.all(6),
        child: pw.Text(label, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      ),
      pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(value)),
    ]);

pw.Widget _total(String label, String value) => pw.Column(children: [
      pw.Text(label, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
      pw.SizedBox(height: 2),
      pw.Text(value, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
    ]);

pw.Widget _signature(String role, String? name) => pw.SizedBox(
      width: 180,
      child: pw.Column(children: [
        pw.SizedBox(height: 30),
        pw.Container(height: 0.8, color: PdfColors.black),
        pw.SizedBox(height: 4),
        pw.Text(role, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        if (name != null) pw.Text(name, style: const pw.TextStyle(fontSize: 9)),
      ]),
    );
