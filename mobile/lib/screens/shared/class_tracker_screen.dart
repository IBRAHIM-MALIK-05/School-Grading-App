// lib/screens/shared/class_tracker_screen.dart
// "My Class" for the Class Teacher (and read-only "Class Status" for Principal/VP & Admin).
// Hierarchy:
//  1. Summary card first (class status, subjects & cards counts, progress bar, freshness)
//  2. Subjects: "Needs action" first (with Notify + reminder status), then "Submitted"
//  3. Students: grouped by "Waiting" and "Ready"
//  4. Publish / Unpublish section (Class Teacher only)

import 'package:material_ui/material_ui.dart';

import '../../models/app_notification.dart';
import '../../models/class_tracker.dart';
import '../../models/submission_state.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/status_chip.dart';
import 'report_card_view.dart';

class ClassTrackerScreen extends StatefulWidget {
  final int classId;
  final bool isClassTeacher; // true = can publish / unpublish and print result cards
  const ClassTrackerScreen({
    super.key,
    required this.classId,
    required this.isClassTeacher,
  });

  @override
  State<ClassTrackerScreen> createState() => _ClassTrackerScreenState();
}

class _ClassTrackerScreenState extends State<ClassTrackerScreen> with WidgetsBindingObserver {
  ClassTracker? _tracker; // the last list the server sent
  DateTime? _updatedAt; // when it arrived
  Object? _loadError; // the first load failed (nothing to show yet)
  bool _refreshFailed = false; // a later load failed: the list on screen may be out of date
  bool _loading = false; // the latest load has not answered yet
  int _asked = 0; // number of the latest load: an older answer that arrives late is ignored
  bool _isPublishing = false;
  bool _isNotifying = false;
  Map<int, SentReminder> _sentByAssignment = {};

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

  // Back to this browser tab / window / app: load again, if this screen is the one on top
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _loading) return;
    if (ModalRoute.of(context)?.isCurrent ?? false) _reload();
  }

  Future<void> _reload() async {
    final number = ++_asked;
    setState(() => _loading = true);
    try {
      final tracker = await dataService.getClassTracker(widget.classId);
      final sent = <int, SentReminder>{};
      if (widget.isClassTeacher) {
        try {
          for (final r in await dataService.getSentReminders(classId: widget.classId)) {
            if (r.assignmentId != null) sent[r.assignmentId!] = r;
          }
        } catch (_) {
          // Graceful fallback if talking to an older API or fake service without sent receipts
        }
      }
      if (!mounted || number != _asked) return;
      setState(() {
        _tracker = tracker;
        _sentByAssignment = sent;
        _updatedAt = DateTime.now();
        _loadError = null;
        _refreshFailed = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || number != _asked) return;
      setState(() {
        if (_tracker == null) {
          _loadError = e;
        } else {
          _refreshFailed = true; // keep showing the last list
        }
        _loading = false;
      });
    }
  }

  Future<void> _setPublished(ClassTracker tracker, bool publish) async {
    final ok = await confirmDialog(
      context,
      title: publish ? 'Publish results?' : 'Unpublish results?',
      message: publish
          ? 'Result cards of ${tracker.schoolClass.name} become final. '
              'Subject teachers will NOT be able to change marks, '
              'and students cannot be added or removed.'
          : 'Marks of ${tracker.schoolClass.name} will be unlocked so teachers '
              'can correct them.',
      confirmText: publish ? 'Publish' : 'Unpublish',
      isDanger: !publish,
    );
    if (!ok) return;

    setState(() => _isPublishing = true);
    try {
      await dataService.setPublished(widget.classId, publish);
      if (!mounted) return;
      showMessage(context, publish ? 'Results published.' : 'Results unpublished.');
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  Future<void> _openCard(int studentId) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReportCardView(studentId: studentId)),
    );
    if (mounted) _reload(); // back on this screen: marks may have changed meanwhile
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isClassTeacher ? 'My Class' : 'Class Status'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _reload,
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          final tracker = _tracker;
          if (tracker == null) {
            return _loadError != null && !_loading
                ? ErrorView(error: _loadError!, onRetry: _reload)
                : const LoadingView(message: 'Loading class status...');
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: _buildList(tracker, semantic),
          );
        },
      ),
    );
  }

  Widget _buildList(ClassTracker tracker, AppSemanticColors semantic) {
    final pendingSubjects =
        tracker.subjects.where((s) => s.state != SubmissionState.submitted).toList();
    final submittedSubjects =
        tracker.subjects.where((s) => s.state == SubmissionState.submitted).toList();
    final waitingStudents = tracker.readiness.where((r) => !r.isReady).toList();
    final readyStudents = tracker.readiness.where((r) => r.isReady).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        _summaryCard(tracker, semantic),
        if (_refreshFailed && !_loading) _refreshWarningBanner(semantic),
        const SizedBox(height: 12),
        _sectionHeader('Subjects', '${tracker.subjects.length}', semantic),
        if (tracker.subjects.isEmpty)
          const EmptyView(message: 'No subjects assigned to this class yet.')
        else ...[
          if (pendingSubjects.isNotEmpty) ...[
            _groupLabel(
              'Needs action (${pendingSubjects.length})',
              semantic.warning,
              key: const Key('subjectsNeedsActionHeading'),
            ),
            for (final s in pendingSubjects) _pendingSubjectCard(tracker, s, semantic),
          ],
          if (submittedSubjects.isNotEmpty) ...[
            _groupLabel(
              'Submitted (${submittedSubjects.length})',
              semantic.success,
              key: const Key('subjectsSubmittedHeading'),
            ),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < submittedSubjects.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _submittedSubjectRow(submittedSubjects[i], semantic),
                  ],
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 12),
        _sectionHeader('Students', '${tracker.readiness.length}', semantic),
        if (tracker.readiness.isEmpty)
          const EmptyView(message: 'No students in this class.')
        else ...[
          if (waitingStudents.isNotEmpty) ...[
            _groupLabel(
              'Waiting (${waitingStudents.length})',
              semantic.warning,
              key: const Key('studentsWaitingHeading'),
            ),
            for (final r in waitingStudents) _waitingStudentCard(r, semantic),
          ],
          if (readyStudents.isNotEmpty) ...[
            _groupLabel(
              'Ready (${readyStudents.length})',
              semantic.success,
              key: const Key('studentsReadyHeading'),
            ),
            for (final r in readyStudents) _readyStudentCard(r, semantic),
          ],
        ],
        if (widget.isClassTeacher) ...[
          const SizedBox(height: 12),
          _publishSection(tracker, semantic),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  String _formatUpdatedTime() {
    final t = _updatedAt!;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  Widget _summaryCard(ClassTracker tracker, AppSemanticColors semantic) {
    final c = tracker.schoolClass;
    final progress =
        tracker.subjects.isEmpty ? 0.0 : tracker.submittedCount / tracker.subjects.length;
    final time = _formatUpdatedTime();

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Class Teacher: ${c.classTeacherName ?? 'not assigned'}',
                        style: TextStyle(fontSize: 13, color: semantic.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(child: StatusChip.classStatus(c.statusLabel)),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 290;
                final subjectsBox = _statBox(
                  'Subjects',
                  '${tracker.submittedCount} of ${tracker.subjects.length} submitted',
                  semantic,
                );
                final cardsBox = _statBox(
                  'Result cards',
                  '${tracker.readyCount} of ${tracker.readiness.length} ready',
                  semantic,
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      subjectsBox,
                      const SizedBox(height: 8),
                      cardsBox,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: subjectsBox),
                    const SizedBox(width: 8),
                    Expanded(child: cardsBox),
                  ],
                );
              },
            ),
            if (tracker.subjects.isNotEmpty) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  backgroundColor: semantic.surfaceSubtle,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    progress >= 1 ? semantic.success : semantic.accent,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.update, size: 14, color: semantic.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _loading ? 'Last updated $time  •  Updating...' : 'Last updated $time',
                    style: TextStyle(fontSize: 12, color: semantic.muted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statBox(String label, String value, AppSemanticColors semantic) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: semantic.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: semantic.muted, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _refreshWarningBanner(AppSemanticColors semantic) {
    final time = _formatUpdatedTime();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: semantic.warningSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: semantic.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.sync_problem, size: 18, color: semantic.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Could not update. Showing the list from $time. Tap Refresh to try again.',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, String count, AppSemanticColors semantic) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          Text(
            count,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: semantic.muted),
          ),
        ],
      ),
    );
  }

  Widget _groupLabel(String text, Color color, {Key? key}) {
    return Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  // "Notify" only for the Class Teacher, only for a subject that is still pending
  // and taught by SOMEONE ELSE (the Class Teacher's own subject needs no reminder).
  bool _canNotify(SubjectStatus s) =>
      widget.isClassTeacher &&
      s.state != SubmissionState.submitted &&
      s.assignmentId > 0 &&
      s.teacherId != dataService.currentUser?.id;

  Future<void> _notify(ClassTracker tracker, SubjectStatus s) async {
    if (_isNotifying) return;
    var note = '';
    var closed = false;
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Notify ${s.teacherName}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Send a reminder to ${s.teacherName} for ${s.subjectName} '
              '(${tracker.schoolClass.name}: ${s.enteredCount}/${s.studentCount} entered).',
            ),
            const SizedBox(height: 12),
            TextField(
              maxLength: 200,
              maxLines: 2,
              onChanged: (v) => note = v,
              decoration: const InputDecoration(
                labelText: 'Short note (optional)',
                hintText: 'e.g. Please submit by Friday.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (closed) return;
              closed = true;
              Navigator.pop(dialogContext, false);
            },
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () {
              if (closed) return;
              closed = true;
              Navigator.pop(dialogContext, true);
            },
            icon: const Icon(Icons.send, size: 18),
            label: const Text('Send reminder'),
          ),
        ],
      ),
    );
    final cleanNote = note.trim();
    if (send != true || !mounted) return;

    setState(() => _isNotifying = true);
    try {
      final message =
          await dataService.sendReminder(s.assignmentId, cleanNote.isEmpty ? null : cleanNote);
      if (mounted) {
        showMessage(context, message);
        _reload();
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isNotifying = false);
    }
  }

  Widget _pendingSubjectCard(
    ClassTracker tracker,
    SubjectStatus s,
    AppSemanticColors semantic,
  ) {
    final receipt = widget.isClassTeacher ? _sentByAssignment[s.assignmentId] : null;
    final isDraft = s.enteredCount > 0;
    final statusColor = isDraft ? semantic.warning : semantic.danger;
    final progressLabel = isDraft
        ? '${s.enteredCount}/${s.studentCount} marks entered (draft)'
        : 'Not started';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isDraft ? Icons.edit_note : Icons.hourglass_bottom,
                  size: 20,
                  color: statusColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.subjectName,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s.teacherName}  •  $progressLabel',
                        style: TextStyle(fontSize: 13, color: semantic.muted),
                      ),
                    ],
                  ),
                ),
                if (_canNotify(s)) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _isNotifying ? null : () => _notify(tracker, s),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    icon: const Icon(Icons.notifications_active_outlined, size: 16),
                    label: const Text('Notify'),
                  ),
                ],
              ],
            ),
            if (receipt != null) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    receipt.isMarkedRead
                        ? Icons.mark_email_read_outlined
                        : Icons.schedule_send_outlined,
                    size: 14,
                    color: receipt.isMarkedRead ? semantic.success : semantic.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      receipt.statusText,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: receipt.isMarkedRead ? FontWeight.w600 : FontWeight.normal,
                        color: receipt.isMarkedRead ? semantic.success : semantic.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _submittedSubjectRow(SubjectStatus s, AppSemanticColors semantic) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.check_circle, size: 18, color: semantic.success),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.subjectName, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  '${s.teacherName}  •  ${s.enteredCount}/${s.studentCount}',
                  style: TextStyle(fontSize: 12, color: semantic.muted),
                ),
              ],
            ),
          ),
          Text(
            'Submitted',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: semantic.success),
          ),
        ],
      ),
    );
  }

  Widget _waitingStudentCard(StudentReadiness r, AppSemanticColors semantic) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: semantic.warningSurface,
                  foregroundColor: semantic.warning,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(r.rollNo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    r.fullName,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final w in r.waitingOn)
              Padding(
                padding: const EdgeInsets.only(left: 46, bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.hourglass_bottom, size: 14, color: semantic.warning),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        w.sentence,
                        style: TextStyle(fontSize: 13, color: semantic.muted),
                      ),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _openCard(r.studentId),
                child: const Text('View incomplete card'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _readyStudentCard(StudentReadiness r, AppSemanticColors semantic) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: semantic.successSurface,
                  foregroundColor: semantic.success,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(r.rollNo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    r.fullName,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _openCard(r.studentId),
                icon: Icon(
                  widget.isClassTeacher ? Icons.print_outlined : Icons.visibility_outlined,
                  size: 18,
                ),
                label: Text(
                  widget.isClassTeacher ? 'View / Print Result Card' : 'View Result Card',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _publishSection(ClassTracker tracker, AppSemanticColors semantic) {
    final c = tracker.schoolClass;
    const spinner = SizedBox(
      height: 18,
      width: 18,
      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
    );

    if (c.isPublished) {
      return Card(
        color: semantic.successSurface,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.lock, size: 18, color: semantic.success),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Results are published and marks are locked.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _isPublishing ? null : () => _setPublished(tracker, false),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.warning,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: _isPublishing ? spinner : const Icon(Icons.lock_open),
                label: const Text('Unpublish results (unlock marks)'),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed:
                  (tracker.canPublish && !_isPublishing) ? () => _setPublished(tracker, true) : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.success,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _isPublishing ? spinner : const Icon(Icons.publish),
              label: const Text('Publish results'),
            ),
            if (!tracker.canPublish)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tracker.publishHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: semantic.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
