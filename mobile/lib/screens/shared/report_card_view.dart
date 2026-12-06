// lib/screens/shared/report_card_view.dart
// One student's result card, built from the marks that teachers uploaded.
// Print / Save PDF: ONLY the Class Teacher of this class (the API says so with canPrint).
// Before printing, the card is loaded again, so the exam name, Result Date and marks on the
// PDF are the current ones (the VP may have renamed the exam while the card was open). If that
// fails, nothing is printed; if something changed, the new card is shown and printed only
// after the Class Teacher confirms.
// Principal/VP and Admin can view it but not print; subject teachers get 403 from the API.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/app_notification.dart' show formatDay;
import '../../models/report_card.dart';
import '../../services/current_service.dart';
import '../../services/report_card_pdf.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/performance_review_card.dart';

class ReportCardView extends StatefulWidget {
  final int studentId;
  const ReportCardView({super.key, required this.studentId});

  // Opens the print dialog. Tests replace it (there is no printer in a test).
  @visibleForTesting
  static Future<void> Function(ReportCard card) printer = printReportCard;

  @override
  State<ReportCardView> createState() => _ReportCardViewState();
}

class _ReportCardViewState extends State<ReportCardView> {
  late Future<ReportCard> _future;
  ReportCard? _refreshed; // the card loaded again for printing (shown instead of the first one)

  @override
  void initState() {
    super.initState();
    _future = dataService.getReportCard(widget.studentId);
  }

  bool _isPrinting = false;

  void _reload() => setState(() {
        _refreshed = null;
        _future = dataService.getReportCard(widget.studentId);
      });

  // What is different on the fresh card (empty = nothing the PDF shows has changed)
  static List<String> _changes(ReportCard shown, ReportCard fresh) {
    String date(DateTime? d) => d == null ? 'not set' : formatDay(d);
    final marks = [for (final l in shown.lines) '${l.subjectName}:${l.obtained}:${l.isSubmitted}'];
    final freshMarks = [for (final l in fresh.lines) '${l.subjectName}:${l.obtained}:${l.isSubmitted}'];
    return [
      if (shown.examName != fresh.examName)
        'Exam: "${shown.examName ?? '-'}" is now "${fresh.examName ?? '-'}"',
      if (shown.resultDate != fresh.resultDate)
        'Result Date: ${date(shown.resultDate)} is now ${date(fresh.resultDate)}',
      if (!listEquals(marks, freshMarks) || shown.grade != fresh.grade) 'Marks / grade were updated',
      if (shown.isPublished != fresh.isPublished)
        fresh.isPublished ? 'Results are now published' : 'Results are no longer published',
      if (shown.review?.text != fresh.review?.text)
        fresh.review == null ? 'The Performance Review was cleared (an input changed)' : 'The Performance Review was updated',
    ];
  }

  Future<void> _print(ReportCard shown) async {
    setState(() => _isPrinting = true);
    // 1) Load the card again: the PDF must show the CURRENT exam name, Result Date and marks
    ReportCard fresh;
    try {
      fresh = await dataService.getReportCard(widget.studentId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isPrinting = false);
      await _infoDialog('Not printed',
          'The result card could not be refreshed: ${errorText(e)}\n\n'
          'Nothing was printed, so an out-of-date exam name or Result Date is not printed. '
          'Please try again.');
      return;
    }
    if (!mounted) return;
    setState(() => _refreshed = fresh); // the screen now shows the current card

    // 2) It may not be printable any more (a mark was changed back to a draft, ...)
    if (!fresh.canPrint || !fresh.isComplete) {
      setState(() => _isPrinting = false);
      await _infoDialog('Not printed',
          'The result card changed and cannot be printed now. ${fresh.waitingMessage}');
      return;
    }

    // 3) Something on it changed since it was opened: show it, print only if confirmed
    final changes = _changes(shown, fresh);
    if (changes.isNotEmpty) {
      setState(() => _isPrinting = false);
      final ok = await confirmDialog(
        context,
        title: 'The result card was updated',
        message: 'Since you opened this card:\n${changes.map((c) => '• $c').join('\n')}\n\n'
            'The card on screen now shows the current details. Print the updated card?',
        confirmText: 'Print updated card',
      );
      if (!ok || !mounted) return;
      setState(() => _isPrinting = true);
    }

    try {
      await ReportCardView.printer(fresh); // browser / system print dialog ("Save as PDF" too)
    } catch (e) {
      if (mounted) showMessage(context, 'Could not create the PDF. Please try again.', isError: true);
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  Future<void> _infoDialog(String title, String message) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
          ],
        ),
      );

  // Only for the Class Teacher, and only when every subject has a mark AND was submitted
  Widget? _printBar(ReportCard card) {
    if (!card.canPrint) return null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: (card.isComplete && !_isPrinting) ? () => _print(card) : null,
              icon: _isPrinting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.print_outlined),
              label: const Text('Print / Save PDF'),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            ),
            if (!card.isComplete)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Printing is available when every subject is submitted.',
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ReportCard>(
      future: _future,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final card = _refreshed ?? (done && !snapshot.hasError ? snapshot.data : null);
        return Scaffold(
          appBar: AppBar(title: const Text('Result Card')),
          body: card != null
              ? _buildCard(card)
              : !done
                  ? const LoadingView(message: 'Preparing result card...')
                  : ErrorView(error: snapshot.error!, onRetry: _reload),
          bottomNavigationBar: card == null ? null : _printBar(card),
        );
      },
    );
  }

  Widget _buildCard(ReportCard card) {
    const headerStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.bold);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Card(
        elevation: 4,
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Text(
                  card.schoolName,
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 8),
              // The active exam set by the Principal / VP, e.g. "PRE-BOARD EXAMS - RESULT CARD"
              Center(
                child: Container(
                  key: const Key('examTitle'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    card.examTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 1),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  card.isPublished ? 'FINAL RESULT' : 'NOT PUBLISHED YET',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: card.isPublished ? AppColors.success : AppColors.warning,
                  ),
                ),
              ),
              const Divider(height: 30, thickness: 2),
              Text('Student Name: ${card.studentName}',
                  style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 8),
              Text('Roll Number: ${card.rollNo}', style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 8),
              Text('Class: ${card.className}', style: const TextStyle(fontSize: 16)),
              if (card.classTeacherName != null) ...[
                const SizedBox(height: 8),
                Text('Class Teacher: ${card.classTeacherName}',
                    style: const TextStyle(fontSize: 16)),
              ],
              if (card.examName != null) ...[
                const SizedBox(height: 8),
                Text('Exam: ${card.examName}', style: const TextStyle(fontSize: 16)),
              ],
              if (card.resultDate != null) ...[
                const SizedBox(height: 8),
                Text('Result Date: ${formatDay(card.resultDate!)}',
                    style: const TextStyle(fontSize: 16)),
              ],
              const SizedBox(height: 24),

              // Table header
              Container(
                color: AppColors.primary,
                padding: const EdgeInsets.all(8),
                child: const Row(
                  children: [
                    Expanded(flex: 2, child: Text('Subject', style: headerStyle)),
                    Expanded(child: Text('Max', style: headerStyle)),
                    Expanded(child: Text('Obtained', style: headerStyle)),
                  ],
                ),
              ),

              // One row per subject
              for (final line in card.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                  child: Row(
                    children: [
                      Expanded(flex: 2, child: Text(line.subjectName)),
                      Expanded(child: Text(line.maxMarks.toString())),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              line.obtained?.toString() ?? 'Pending',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: line.obtained == null ? AppColors.warning : null,
                              ),
                            ),
                            // A saved mark the teacher has not submitted yet (can still change)
                            if (line.isDraft)
                              const Text('Not submitted',
                                  style: TextStyle(fontSize: 11, color: AppColors.warning)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              const Divider(height: 30, thickness: 2),

              if (!card.isComplete)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  color: Colors.orange.shade50,
                  child: Text(
                    '${card.waitingMessage} '
                    'Percentage and grade will appear when every subject is submitted.',
                  ),
                )
              else ...[
                // Wrap: on a narrow phone the percentage moves to its own line
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      Text('Total: ${card.totalObtained} / ${card.totalMax}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      Text('Percentage: ${card.percentage!.toStringAsFixed(1)}%',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Grade: ${card.grade}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: card.grade == 'F' ? AppColors.danger : AppColors.success,
                  ),
                ),
              ],

              const SizedBox(height: 24),
              // The saved Performance Review (+ Generate / Regenerate for the people allowed to)
              PerformanceReviewCard(
                studentId: widget.studentId,
                review: card.review,
                canWrite: card.canWriteReview,
                onWritten: (review) => setState(() => _refreshed = card.withReview(review)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
