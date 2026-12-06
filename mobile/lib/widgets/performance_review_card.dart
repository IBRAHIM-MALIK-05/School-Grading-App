// lib/widgets/performance_review_card.dart
// The "Performance Review" box on the result card.
//  - Shows the SAVED review (from GET /api/students/{id}/report-card), its time, and a badge that
//    says who wrote it: "AI Review" (the external AI model, synthetic demo data only) or
//    "Automated Summary" (the school's own summary from the marks).
//  - Generate Review / Regenerate Review: only for the Class Teacher of the class, the Principal /
//    VP and the Admin (canWrite). While it is being written the button is disabled with a spinner.
//  - A failed (re)generation keeps the review that is already shown and explains what happened:
//    400 no marks yet, 403 not allowed, 409 the marks changed meanwhile (nothing saved, try again),
//    no connection (try again).

import 'package:flutter/material.dart';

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

  const PerformanceReviewCard({
    super.key,
    required this.studentId,
    required this.review,
    required this.canWrite,
    this.onWritten,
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
    if (widget.review?.text != old.review?.text || widget.review?.updatedAt != old.review?.updatedAt) {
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

  String _time(DateTime t) =>
      '${formatDay(t)}, ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final review = _review;
    return Container(
      key: const Key('performanceReview'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title + source badge (wraps under the title on a narrow phone)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Performance Review', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              if (review != null) _SourceBadge(review: review),
            ],
          ),
          const SizedBox(height: 10),
          if (review != null) ...[
            Text(review.text, key: const Key('reviewText'), style: const TextStyle(height: 1.4)),
            if (review.updatedAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Updated ${_time(review.updatedAt!)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
          ] else
            Text(
              widget.canWrite
                  ? 'No performance review yet. Generate one from the marks entered so far.'
                  : 'No performance review yet.',
              style: const TextStyle(fontStyle: FontStyle.italic, color: AppColors.muted),
            ),
          if (_error != null)
            Container(
              key: const Key('reviewError'),
              width: double.infinity,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(_error!, style: const TextStyle(color: Colors.black87)),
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
                      : Icon(review == null ? Icons.auto_awesome_outlined : Icons.refresh),
                  label: Text(_writing
                      ? 'Writing review...'
                      : review == null
                          ? 'Generate Review'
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

// "AI Review" (purple) or "Automated Summary" (grey-blue)
class _SourceBadge extends StatelessWidget {
  final PerformanceReview review;
  const _SourceBadge({required this.review});

  @override
  Widget build(BuildContext context) {
    final color = review.isAi ? AppColors.unsaved : AppColors.primary;
    return Container(
      key: const Key('reviewSource'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(review.isAi ? Icons.auto_awesome : Icons.calculate_outlined, size: 14, color: color),
          const SizedBox(width: 4),
          Text(review.sourceLabel, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
