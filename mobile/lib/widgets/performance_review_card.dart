// lib/widgets/performance_review_card.dart
// The "Performance Review" box on the result card.
//  - Shows the SAVED review (from GET /api/students/{id}/report-card), its time, and a badge that
//    says who wrote it: "AI Review" (the external AI model, synthetic demo data only) or
//    "Automated Summary" (the school's own summary from the marks).
//  - Generate Review / Regenerate Review: only for the Class Teacher of the class, the Principal /
//    VP and the Admin (canWrite). While it is being written the button is disabled with a spinner.
//  - A failed (re)generation explains what happened: 400 no marks yet, 403 not allowed, no
//    connection (try again) - these keep the review that is shown, as the server confirmed no change.
//  - 409 "reviewInputsChanged": a mark, subject or the exam changed while it was being written. The
//    API saved nothing and had already cleared the old review, so the result card is loaded again
//    (onInputsChanged): the outdated review and its badge disappear and the new marks show. If that
//    reload fails, the old review is still hidden here (the server said it is no longer valid).

import 'package:material_ui/material_ui.dart';

import '../models/app_notification.dart' show formatDay;
import '../models/report_card.dart';
import '../services/app_exception.dart';
import '../services/current_service.dart';
import 'app_theme.dart';
import 'async_views.dart';

class PerformanceReviewCard extends StatefulWidget {
  final int studentId;
  final PerformanceReview? review; // the saved review (null = none yet)
  final bool canWrite;
  final ValueChanged<PerformanceReview>? onWritten; // tells the result card about the new review
  // 409 reviewInputsChanged: load the result card again; true = it now shows the current card
  final Future<bool> Function()? onInputsChanged;

  const PerformanceReviewCard({
    super.key,
    required this.studentId,
    required this.review,
    required this.canWrite,
    this.onWritten,
    this.onInputsChanged,
  });

  @override
  State<PerformanceReviewCard> createState() => _PerformanceReviewCardState();
}

class _PerformanceReviewCardState extends State<PerformanceReviewCard> {
  PerformanceReview? _review;
  bool _writing = false;
  String? _error; // what went wrong with the last attempt
  bool _canRetry = false;

  @override
  void initState() {
    super.initState();
    _review = widget.review;
  }

  @override
  void didUpdateWidget(PerformanceReviewCard old) {
    super.didUpdateWidget(old);
    // the result card was loaded again (e.g. before printing): show what is saved now
    if (widget.review?.text != old.review?.text ||
        widget.review?.source != old.review?.source ||
        widget.review?.updatedAt != old.review?.updatedAt ||
        widget.review?.version != old.review?.version ||
        widget.review?.needsRefresh != old.review?.needsRefresh) {
      _review = widget.review;
    }
  }

  Future<void> _write() async {
    setState(() {
      _writing = true;
      _error = null;
    });
    try {
      final review = await dataService.writeReview(widget.studentId);
      if (!mounted) return;
      setState(() {
        _review = review;
        _writing = false;
      });
      widget.onWritten?.call(review);
      showMessage(context, 'Performance review saved (${review.sourceLabel}).');
    } catch (e) {
      if (!mounted) return;
      final status = e is AppException ? e.statusCode : -1;
      if (e is AppException && e.code == 'reviewInputsChanged') {
        await _inputsChanged();
        return;
      }
      setState(() {
        _writing = false;
        _error = switch (status) {
          409 => 'The marks, subjects or exam name changed while the review was being written, '
              'so it was not saved. Please try again.',
          0 => '${errorText(e)} The review was not changed.',
          _ => errorText(e),
        };
        // 400 (no marks yet) and 403 (not allowed) will not change by trying again
        _canRetry = status != 400 && status != 403;
      });
    }
  }

  // The inputs changed while writing: the API cleared the saved review in the same transaction
  // as the change. Hide the old review now and load the current result card.
  Future<void> _inputsChanged() async {
    setState(() {
      _review = null;
      _error = 'The marks, subjects or exam name changed while the review was being written, '
          'so it was not saved. Loading the current result card...';
      _canRetry = false;
    });
    final reloaded = await (widget.onInputsChanged?.call() ?? Future.value(false));
    if (!mounted) return;
    setState(() {
      _writing = false;
      _canRetry = !reloaded; // reloaded: the Generate Review button is the next step
      _error = reloaded
          ? 'The marks, subjects or exam name changed while the review was being written, so it was '
              'not saved. The result card now shows the current marks. Generate the review again.'
          : 'The marks, subjects or exam name changed while the review was being written, so it was '
              'not saved and the old review is no longer valid. The current result card could not be '
              'loaded; tap Refresh or try again.';
    });
  }

  String _time(DateTime t) =>
      '${formatDay(t)}, ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final review = _review;
    final semantic = AppSemanticColors.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Container(
      key: const Key('performanceReview'),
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
          // Title + quiet source label (wraps cleanly on a narrow phone)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Performance Review',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              if (review != null) _SourceBadge(review: review),
            ],
          ),
          const SizedBox(height: 10),
          if (review != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: semantic.accent, width: 3.5),
                ),
              ),
              child: Text(
                review.text,
                key: const Key('reviewText'),
                style: const TextStyle(height: 1.45, fontSize: 14.5),
              ),
            ),
            if (review.updatedAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Updated ${_time(review.updatedAt!)}',
                  style: TextStyle(fontSize: 12, color: semantic.muted),
                ),
              ),
            if (!review.isCurrentFormat)
              Container(
                key: const Key('reviewRefreshNotice'),
                width: double.infinity,
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: semantic.warningSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: semantic.warning.withValues(alpha: 0.45)),
                ),
                child: Text(
                  review.version == null
                      ? (widget.canWrite
                          ? 'The format of this saved review could not be verified. Tap Refresh Review to update it.'
                          : 'The format of this saved review could not be verified.')
                      : (widget.canWrite
                          ? 'Written with an earlier review format. Tap Refresh Review to update it.'
                          : 'Written with an earlier review format.'),
                  style: TextStyle(fontSize: 12, color: onSurface),
                ),
              ),
          ] else
            Text(
              widget.canWrite
                  ? 'No performance review yet. Generate one from the marks entered so far.'
                  : 'No performance review yet.',
              style: TextStyle(fontStyle: FontStyle.italic, color: semantic.muted),
            ),
          if (_error != null)
            Container(
              key: const Key('reviewError'),
              width: double.infinity,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: semantic.warningSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: semantic.warning.withValues(alpha: 0.4)),
              ),
              child: Text(_error!, style: TextStyle(color: onSurface)),
            ),
          if (widget.canWrite) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('writeReview'),
                  onPressed: _writing ? null : _write,
                  icon: _writing
                      ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(review == null ? Icons.rate_review_outlined : Icons.refresh),
                  label: Text(_writing
                      ? 'Writing review...'
                      : review == null
                          ? 'Generate Review'
                          : !review.isCurrentFormat
                              ? 'Refresh Review'
                              : 'Regenerate Review'),
                ),
                if (_error != null && _canRetry && !_writing)
                  TextButton(key: const Key('retryReview'), onPressed: _write, child: const Text('Try again')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// Quiet, truthful source label without loud promotional styling.
class _SourceBadge extends StatelessWidget {
  final PerformanceReview review;
  const _SourceBadge({required this.review});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return Container(
      key: const Key('reviewSource'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: semantic.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: semantic.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            review.isAi ? Icons.notes_outlined : Icons.calculate_outlined,
            size: 13,
            color: semantic.muted,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              review.sourceLabel,
              style: TextStyle(
                fontSize: 12,
                color: semantic.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
