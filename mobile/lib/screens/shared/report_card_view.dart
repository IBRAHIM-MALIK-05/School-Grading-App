// lib/screens/shared/report_card_view.dart
// One student's result card, built from the marks that teachers uploaded.
// Print / Save PDF: ONLY the Class Teacher of this class (the API says so with canPrint).
// Before printing, the card is loaded again, so the exam name, Result Date and marks on the
// PDF are the current ones (the VP may have renamed the exam while the card was open). If that
// fails, nothing is printed; if something changed, the new card is shown and printed only
// after the Class Teacher confirms.
// Principal/VP and Admin can view it but not print; subject teachers get 403 from the API.
//
// Staying current: the card is loaded again when the app / browser tab becomes active again,
// with the Refresh button, and when a Performance Review could not be saved because its inputs
// changed (409 "reviewInputsChanged"): a review the API cleared then disappears. While it reloads
// the card stays on screen; if the reload fails the card stays and a line says it may be outdated.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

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

class _ReportCardViewState extends State<ReportCardView> with WidgetsBindingObserver {
  ReportCard? _card; // the card on screen (the last one the server sent)
  DateTime? _loadedAt; // when it arrived
  Object? _loadError; // the first load failed (nothing to show yet)
  Object? _refreshError; // a later load failed: the card on screen may be out of date
  bool _loading = false; // the latest load has not answered yet
  int _asked = 0; // number of the latest load: an older answer that arrives late is ignored
  bool _isPrinting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back to this app / browser tab: another role may have changed a mark or the exam meanwhile
  // (one load on each return, no timer; not while printing - that loads the card itself)
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _loading || _isPrinting) return;
    if (ModalRoute.of(context)?.isCurrent ?? false) _reload();
  }

  // Loads the card again. The card on screen stays while loading; true = the screen is current.
  Future<bool> _reload() async {
    final number = ++_asked;
    setState(() => _loading = true);
    try {
      final card = await dataService.getReportCard(widget.studentId);
      if (!mounted || number != _asked) return false;
      setState(() {
        _card = card;
        _loadedAt = DateTime.now();
        _loadError = null;
        _refreshError = null;
        _loading = false;
      });
      return true;
    } catch (e) {
      if (!mounted || number != _asked) return false;
      setState(() {
        if (_card == null) {
          _loadError = e;
        } else {
          _refreshError = e; // keep showing the last card
        }
        _loading = false;
      });
      return false;
    }
  }

  // A newer card arrived another way (printing, a saved review): it wins over a load in flight
  void _show(ReportCard card) {
    _asked++;
    setState(() {
      _card = card;
      _loadedAt = DateTime.now();
      _refreshError = null;
      _loading = false;
    });
  }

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
      if (shown.review?.text != fresh.review?.text ||
          shown.review?.isCurrentFormat != fresh.review?.isCurrentFormat)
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
    _show(fresh); // the screen now shows the current card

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

    // 4) Never silently print an outdated or unverified review onto an official PDF
    ReportCard toPrint = fresh;
    if (fresh.review != null && !fresh.review!.isCurrentFormat) {
      setState(() => _isPrinting = false);
      final printWithoutRemarks = await confirmDialog(
        context,
        title: 'Performance review needs refreshing',
        message: 'The saved Performance Review was written with an earlier or unverified format and '
            'will not be printed on the official PDF.\n\n'
            'Return to the result card and tap Refresh Review to update it, or print the current '
            'result card without performance remarks.',
        cancelText: 'Return to refresh',
        confirmText: 'Print without remarks',
      );
      if (!printWithoutRemarks || !mounted) return;
      toPrint = fresh.withoutReview();
      setState(() => _isPrinting = true);
    }

    try {
      await ReportCardView.printer(toPrint); // browser / system print dialog ("Save as PDF" too)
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
    final semantic = AppSemanticColors.of(context);
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: semantic.surfaceCard,
          border: Border(top: BorderSide(color: semantic.border)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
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
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
            if (!card.isComplete)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Printing is available once every subject is submitted.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: semantic.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Result Card'),
        actions: [
          if (card != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: _loading || _isPrinting ? null : _reload,
            ),
        ],
      ),
      body: card != null
          ? _buildCard(card)
          : _loadError != null && !_loading
              ? ErrorView(error: _loadError!, onRetry: _reload)
              : const LoadingView(message: 'Preparing result card...'),
      bottomNavigationBar: card == null ? null : _printBar(card),
    );
  }

  // "Updating..." while a reload runs; after a failed reload: the card may be out of date
  Widget _freshness() {
    final error = _refreshError;
    if (!_loading && error == null) return const SizedBox.shrink();
    final semantic = AppSemanticColors.of(context);
    final t = _loadedAt!;
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    final failed = error != null && !_loading;
    final color = failed ? semantic.warning : semantic.muted;
    return Container(
      key: const Key('cardFreshness'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: failed ? semantic.warningSurface : semantic.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: failed ? semantic.warning.withValues(alpha: 0.45) : semantic.border,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(failed ? Icons.sync_problem : Icons.update, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              failed
                  ? 'Could not refresh the result card: ${errorText(error)} '
                      'Showing the card from $time; it may be out of date. Tap Refresh to try again.'
                  : 'Updating the result card...',
              style: TextStyle(
                fontSize: 13,
                color: failed ? Theme.of(context).colorScheme.onSurface : color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(ReportCard card) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
      child: Column(
        children: [
          _freshness(),
          _cardBody(card),
        ],
      ),
    );
  }

  Widget _cardBody(ReportCard card) {
    final semantic = AppSemanticColors.of(context);
    const headerStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.bold);
    const tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Text(
                card.schoolName,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: semantic.accent,
                ),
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
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  card.examTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                card.isPublished ? 'FINAL RESULT' : 'NOT PUBLISHED YET',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: card.isPublished ? semantic.success : semantic.warning,
                ),
              ),
            ),
            const Divider(height: 24),
            _infoGrid(
              semantic,
              [
                ('Student Name', card.studentName),
                ('Roll Number', card.rollNo),
                ('Class', card.className),
                if (card.classTeacherName != null) ('Class Teacher', card.classTeacherName!),
                if (card.examName != null) ('Exam', card.examName!),
                if (card.resultDate != null) ('Result Date', formatDay(card.resultDate!)),
              ],
            ),
            const SizedBox(height: 16),

            // Table header
            Container(
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: const Row(
                children: [
                  Expanded(flex: 6, child: Text('Subject', style: headerStyle)),
                  SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text('Max', style: headerStyle),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text('Obtained', style: headerStyle),
                    ),
                  ),
                ],
              ),
            ),

            // One row per subject
            for (var i = 0; i < card.lines.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                child: Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: Text(
                        card.lines[i].subjectName,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Text(
                        card.lines[i].maxMarks.toString(),
                        style: tabular,
                        textAlign: TextAlign.end,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            card.lines[i].obtained?.toString() ?? 'Pending',
                            style: tabular.copyWith(
                              fontWeight: FontWeight.bold,
                              color: card.lines[i].obtained == null ? semantic.warning : null,
                            ),
                            textAlign: TextAlign.end,
                          ),
                          if (card.lines[i].isDraft)
                            Text(
                              'Not submitted',
                              textAlign: TextAlign.end,
                              style: TextStyle(fontSize: 11, color: semantic.warning),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const Divider(height: 24),

            if (!card.isComplete)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.warningSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: semantic.warning.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '${card.waitingMessage} '
                  'Percentage and grade will appear when every subject is submitted.',
                ),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: semantic.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: semantic.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Wrap: on a narrow phone the percentage moves to its own line
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Total: ${card.totalObtained} / ${card.totalMax}',
                            style: tabular.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Percentage: ${card.percentage!.toStringAsFixed(1)}%',
                            style: tabular.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Grade: ${card.grade}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: card.grade == 'F' ? semantic.danger : semantic.success,
                      ),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 16),
            // The saved Performance Review (+ Generate / Regenerate for the people allowed to)
            PerformanceReviewCard(
              studentId: widget.studentId,
              review: card.review,
              canWrite: card.canWriteReview,
              onWritten: (review) => _show(card.withReview(review)),
              // 409: the marks / exam changed and the API cleared the old review: show the current card
              onInputsChanged: _reload,
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoGrid(AppSemanticColors semantic, List<(String, String)> rows) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: semantic.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    rows[i].$1,
                    style: TextStyle(fontSize: 13, color: semantic.muted, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 6,
                  child: Text(
                    rows[i].$2,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
