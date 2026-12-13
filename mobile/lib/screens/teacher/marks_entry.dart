// lib/screens/teacher/marks_entry.dart
// A subject teacher enters marks for one class + subject.
//  - "Save Progress": saves what is typed so far (can be incomplete) -> "Saved draft"
//  - "Review & Submit Marks": opens a review list first; only "Confirm & Final Submit"
//    there sends the final submit -> "Final submitted" (the Class Teacher sees it).
//  - Changing a box shows "Unsaved changes" until the API confirms a save. Leaving the screen
//    with unsaved changes (Back button, system Back, a back gesture or the browser's Back
//    button) asks: Stay or Discard. On the web, leaving the whole page (reload, closing the
//    tab, jumping back several pages) makes the browser ask "Leave site?" first.
//  - A failed save keeps every typed mark on screen.
//  - If the Class Teacher published the results while this screen was open, the API refuses
//    the save (409). The teacher is first told exactly which typed marks were NOT saved
//    ("Marks not saved", with a Copy list button); only then does the screen show the
//    published, locked marks. A banner keeps the list available ("Show").
//  - The active exam ("Exam: Pre-Board Exams") is checked again before the review opens and
//    just before the final submit. If the Principal / VP renamed it meanwhile, nothing is
//    submitted: the teacher is told, sees the current name and submits again (typed marks
//    stay). After Save Progress a renamed exam is pointed out too. The final submit also
//    sends the reviewed exam name: if the exam is renamed in the very last moment, the API
//    refuses it (409 "examChanged", nothing saved) and the same message is shown.
// Rows contain ONLY the marks box. Students are added / deleted by the Class Teacher;
// if one was deleted, a notice at the top explains why the name disappeared.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../models/assignment.dart';
import '../../models/marks_draft.dart';
import '../../models/submission_state.dart';
import '../../services/app_exception.dart';
import '../../services/current_service.dart';
import '../../services/leave_page_warning.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/exam_chip.dart';
import '../../widgets/status_chip.dart';
import 'review_marks_screen.dart';

class MarksEntryScreen extends StatefulWidget {
  final int assignmentId;
  const MarksEntryScreen({super.key, required this.assignmentId});

  @override
  State<MarksEntryScreen> createState() => _MarksEntryScreenState();
}

class _MarksEntryScreenState extends State<MarksEntryScreen> {
  final _formKey = GlobalKey<FormState>();
  // After a refused save ("0 - 60"), check the boxes while typing, so the error goes away
  // as soon as the mark is corrected
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;

  AssignmentMarks? _data; // loaded from the service
  Object? _loadError;
  bool _isSaving = false;

  // One text box + one focus node per student (same order as _data.rows)
  final List<TextEditingController> _controllers = [];
  final List<FocusNode> _focusNodes = [];

  // The marks the API last CONFIRMED as saved (studentId -> mark, null = empty).
  // The boxes are compared with these to know if there are unsaved changes.
  Map<int, int?> _savedMarks = {};
  bool _unsaved = false;
  // Typed marks the API refused because the results were published meanwhile
  // ("Roll 01 · Ali: 45 (published: 40)"), shown in the "Marks not saved" message
  List<String> _notSaved = const [];
  // Set when the Principal / VP renamed the active exam while this screen was open
  // ("... changed the active exam from "Final Term" to "Pre-Board Exams" ...")
  String? _examNotice;
  // Immediate inline message when a teacher tries to type marks above maxMarks
  final Map<int, String> _limitNotices = {};
  bool get _hasUnsavedChanges => _unsaved;
  // Every change also switches the browser's "Leave site?" question (web only)
  set _hasUnsavedChanges(bool value) {
    _unsaved = value;
    leavePageWarning.enabled = value;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    leavePageWarning.enabled = false; // left the screen (saved, or Discard was chosen)
    for (final c in _controllers) {
      c.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  TextEditingController _newBox(int? mark) =>
      TextEditingController(text: mark?.toString() ?? '')..addListener(_onBoxChanged);

  // First load (and "Retry"): one box per student, pre-filled with the saved marks
  Future<void> _load() async {
    setState(() {
      _data = null;
      _loadError = null;
    });
    try {
      final data = await dataService.getAssignmentMarks(widget.assignmentId);
      // The user may have left this screen while we waited: then dispose() already
      // ran, so creating new controllers / focus nodes now would leak them.
      if (!mounted) return;
      for (final c in _controllers) {
        c.dispose();
      }
      for (final node in _focusNodes) {
        node.dispose();
      }
      _controllers
        ..clear()
        ..addAll(data.rows.map((r) => _newBox(r.obtained)));
      _focusNodes
        ..clear()
        ..addAll(data.rows.map((_) => FocusNode()));
      _savedMarks = {for (final r in data.rows) r.studentId: r.obtained};
      setState(() {
        _data = data;
        _limitNotices.clear();
        _hasUnsavedChanges = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  // After a CONFIRMED save: ask the API again (e.g. the Class Teacher added a student meanwhile)
  // WITHOUT replacing what is in the boxes. Anything typed while this was loading stays on
  // screen and shows as "Unsaved changes" if it differs from the saved marks.
  Future<void> _refreshAfterSave() async {
    final AssignmentMarks fresh;
    try {
      fresh = await dataService.getAssignmentMarks(widget.assignmentId);
    } catch (_) {
      return; // the confirmed save already updated the badge; the next visit loads again
    }
    if (!mounted || _data == null) return;

    // Save Progress: the drafts are kept under the ONE exam name, so say so if it changed
    final shownExam = _data!.examName;
    final examChanged = shownExam != null && fresh.examName != null && fresh.examName != shownExam;

    final oldIds = _data!.rows.map((r) => r.studentId).toList();
    final newIds = fresh.rows.map((r) => r.studentId).toList();
    if (!listEquals(oldIds, newIds)) {
      // Students were added / removed: keep each remaining student's box (and its text)
      final boxes = <int, (TextEditingController, FocusNode)>{
        for (var i = 0; i < oldIds.length; i++) oldIds[i]: (_controllers[i], _focusNodes[i]),
      };
      final controllers = <TextEditingController>[];
      final nodes = <FocusNode>[];
      for (final r in fresh.rows) {
        final kept = boxes.remove(r.studentId);
        controllers.add(kept?.$1 ?? _newBox(r.obtained));
        nodes.add(kept?.$2 ?? FocusNode());
      }
      _controllers
        ..clear()
        ..addAll(controllers);
      _focusNodes
        ..clear()
        ..addAll(nodes);
      // boxes of removed students: free them after their rows are gone from the screen
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final (controller, node) in boxes.values) {
          controller.dispose();
          node.dispose();
        }
      });
    }
    _savedMarks = {for (final r in fresh.rows) r.studentId: r.obtained};
    setState(() {
      _data = fresh;
      _hasUnsavedChanges = _computeUnsaved();
    });
    if (examChanged) {
      _useCurrentExam(shownExam, fresh.examName!);
      showMessage(context,
          'Progress saved. Note: the active exam is now "${fresh.examName}" (changed by the Principal / VP).');
    }
  }

  bool _computeUnsaved() {
    final rows = _data?.rows;
    if (rows == null || rows.length != _controllers.length) return false;
    return hasUnsavedChanges(_savedMarks, {
      for (var i = 0; i < rows.length; i++) rows[i].studentId: _controllers[i].text,
    });
  }

  // Called on every key press in any box
  void _onBoxChanged() {
    final unsaved = _computeUnsaved();
    if (unsaved != _hasUnsavedChanges) setState(() => _hasUnsavedChanges = unsaved);
  }

  // studentId -> marks (null = empty box)
  Map<int, int?> _collectMarks() {
    final result = <int, int?>{};
    for (var i = 0; i < _data!.rows.length; i++) {
      final text = _controllers[i].text.trim();
      result[_data!.rows[i].studentId] = text.isEmpty ? null : int.parse(text);
    }
    return result;
  }

  // Every box is empty or 0..max? (null form = the class has no students)
  bool _marksAreValid() {
    final form = _formKey.currentState;
    if (form == null || form.validate()) return true;
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    return false;
  }

  // "Save Progress": keep what is typed, nothing is submitted
  Future<void> _saveProgress() async {
    if (!_marksAreValid()) return;
    await _send(_collectMarks(), submit: false);
  }

  // The exam on screen is out of date: show the current name (the typed marks stay as they are)
  void _useCurrentExam(String shown, String current) {
    setState(() {
      _data = AssignmentMarks(
        assignment: _data!.assignment,
        rows: _data!.rows,
        removedStudents: _data!.removedStudents,
        examName: current,
      );
      _examNotice = 'The Principal / VP changed the active exam from "$shown" to "$current" '
          'while this screen was open. Your marks are for "$current".';
    });
  }

  // Before a FINAL submit: is the exam on screen still the active one? If the VP renamed it,
  // or it cannot be checked, nothing is submitted, the typed marks stay, and the teacher is
  // told why (they review the current name and press Review & Submit again).
  Future<bool> _examStillCurrent() async {
    final shown = _data?.examName;
    if (shown == null) return true; // an older API: no exam name on screen
    setState(() => _isSaving = true);
    String? current;
    Object? error;
    try {
      current = (await dataService.getAssignmentMarks(widget.assignmentId)).examName;
    } catch (e) {
      error = e;
    }
    if (!mounted) return false;
    setState(() => _isSaving = false); // no spinner behind the message
    if (error != null) {
      await _infoDialog(
        'Not submitted',
        'The active exam could not be checked: ${errorText(error)}\n\n'
            'Nothing was submitted and your marks are still on screen. Please try again.',
      );
      return false;
    }
    if (current == null || current == shown) return true;
    await _explainExamChange(shown, current);
    return false;
  }

  // The exam on screen was renamed: show the current name and say what happened. Nothing was
  // submitted, every typed mark stays; the teacher must review and confirm again.
  Future<void> _explainExamChange(String shown, String current) async {
    _useCurrentExam(shown, current);
    await _infoDialog(
      'The active exam has changed',
      'While you were entering marks, the Principal / VP changed the active exam '
          'from "$shown" to "$current".\n\n'
          'Nothing was submitted and your typed marks are kept. Check the exam name, then '
          'use Review & Submit again to submit your marks for "$current".',
    );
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

  // "Review & Submit Marks": show the review list; submit only after "Confirm & Final Submit".
  // The active exam is checked before the review opens AND again just before submitting
  // (the VP may rename it while the review is open). The final submit also sends the exam
  // name the teacher reviewed: the API checks it in the same transaction as the write, so a
  // rename in the last moment is refused there (409 "examChanged", nothing saved).
  Future<void> _reviewAndSubmit() async {
    if (!_marksAreValid()) return;
    if (!await _examStillCurrent() || !mounted) return;
    final marks = _collectMarks();
    final reviewedExam = _data!.examName;

    final confirmed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ReviewMarksScreen(
          assignment: _data!.assignment,
          rows: _data!.rows,
          marks: marks,
          examName: reviewedExam,
        ),
      ),
    );
    if (confirmed != true || !mounted) return; // "Go Back & Edit"
    if (!await _examStillCurrent() || !mounted) return;
    await _send(marks, submit: true, reviewedExam: reviewedExam);
  }

  Future<void> _send(Map<int, int?> marks, {required bool submit, String? reviewedExam}) async {
    setState(() => _isSaving = true);
    try {
      await dataService.saveMarks(widget.assignmentId, marks, submit: submit, examName: reviewedExam);
      if (!mounted) return;
      // The API confirmed it: these marks are now the saved ones, and the badge follows.
      _savedMarks = Map.of(marks);
      setState(() {
        _data = AssignmentMarks(
          assignment: _data!.assignment.afterSave(marks, submit: submit),
          rows: _data!.rows,
          removedStudents: _data!.removedStudents,
          examName: _data!.examName,
        );
        _hasUnsavedChanges = _computeUnsaved(); // true if a box was changed while saving
      });
      showMessage(
          context,
          submit
              ? 'Final Submitted! The Class Teacher can now see your marks.'
              : 'Progress saved — not submitted yet.');
      if (submit && !_hasUnsavedChanges) {
        Navigator.pop(context);
      } else {
        _refreshAfterSave();
      }
    } catch (e) {
      if (!mounted) return;
      // 409 "examChanged": the VP renamed the exam just before the API wrote the marks.
      // The API saved NOTHING: show the current name, explain, keep every typed mark.
      if (e is ExamChangedException) {
        setState(() => _isSaving = false); // no spinner behind the message
        await _explainExamChange(reviewedExam ?? _data!.examName ?? '', e.currentExamName);
        return;
      }
      // 409 = refused because of the class's state: published meanwhile? (handled there)
      if (e is AppException && e.statusCode == 409 && await _showIfPublishedMeanwhile()) return;
      // Nothing was confirmed: every typed mark stays on screen (still "Unsaved changes")
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // A save was refused with 409. Ask the server whether the class is published now (the same
  // 409 is also sent when two saves happen at the same moment). If it is: first say which
  // typed marks were not saved, then show the published marks, locked. Returns false if
  // the class is not published (or cannot be checked): then nothing changes here.
  Future<bool> _showIfPublishedMeanwhile() async {
    final AssignmentMarks fresh;
    try {
      fresh = await dataService.getAssignmentMarks(widget.assignmentId);
    } catch (_) {
      return false;
    }
    if (!mounted || !fresh.assignment.isClassPublished) return false;

    // Compare what is typed (the boxes are still untouched) with what was published
    final published = {for (final r in fresh.rows) r.studentId: r.obtained};
    final notSaved = <String>[];
    for (var i = 0; i < _data!.rows.length; i++) {
      final row = _data!.rows[i];
      if (!published.containsKey(row.studentId)) continue;
      final typed = _controllers[i].text.trim();
      final mark = published[row.studentId];
      if (typed == (mark?.toString() ?? '')) continue;
      notSaved.add('Roll ${row.rollNo} · ${row.studentName}: ${typed.isEmpty ? 'empty' : typed} '
          '(published: ${mark ?? 'empty'})');
    }
    setState(() {
      _notSaved = notSaved;
      _isSaving = false; // the refused save is over (no spinner behind the message)
    });
    if (notSaved.isNotEmpty) {
      await _showNotSaved();
    } else {
      showMessage(context, 'Results are published by the Class Teacher. Marks are locked.',
          isError: true);
    }
    if (mounted) _showPublished(fresh);
    return true;
  }

  // "Marks not saved": the typed marks the API refused, so the teacher can note them
  Future<void> _showNotSaved() {
    final className = _data!.assignment.className;
    final count = _notSaved.length;
    final semantic = AppSemanticColors.of(context);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.lock, color: semantic.danger),
        title: const Text('Marks not saved'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('The Class Teacher published the results of $className while you were '
                  'editing. Marks are now locked, so '
                  '${count == 1 ? 'this change was' : 'these $count changes were'} NOT saved:'),
              const SizedBox(height: 8),
              for (final line in _notSaved)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('•  $line', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              const SizedBox(height: 12),
              Text(
                'Ask the Class Teacher to unpublish results before changing marks.',
                style: TextStyle(color: semantic.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(
                  text: 'Marks not saved ($className):\n${_notSaved.join('\n')}'));
              if (context.mounted) showMessage(context, 'List copied.');
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy list'),
          ),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
        ],
      ),
    );
  }

  // The published marks, locked (same boxes: students cannot change once published)
  void _showPublished(AssignmentMarks fresh) {
    FocusManager.instance.primaryFocus?.unfocus();
    final byId = {for (final r in fresh.rows) r.studentId: r.obtained};
    _savedMarks = {for (final r in _data!.rows) r.studentId: byId[r.studentId]};
    final sameRows = listEquals(_data!.rows.map((r) => r.studentId).toList(),
        fresh.rows.map((r) => r.studentId).toList());
    _data = sameRows
        ? fresh
        : AssignmentMarks(
            assignment: fresh.assignment,
            rows: _data!.rows,
            removedStudents: fresh.removedStudents,
            examName: fresh.examName);
    for (var i = 0; i < _data!.rows.length; i++) {
      _controllers[i].text = _savedMarks[_data!.rows[i].studentId]?.toString() ?? '';
    }
    setState(() {
      _autovalidate = AutovalidateMode.disabled;
      _limitNotices.clear();
      _hasUnsavedChanges = false;
    });
  }

  // Back with unsaved changes: Stay (default) or Discard
  Future<void> _confirmLeave() async {
    final discard = await confirmDialog(
      context,
      title: 'Leave without saving?',
      message: 'You changed marks that are not saved yet. '
          'If you leave now, these changes will be lost.',
      confirmText: 'Discard',
      cancelText: 'Stay',
      isDanger: true,
    );
    if (discard && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final a = _data?.assignment;

    // canPop false = the Back button, system Back and back gestures call onPopInvoked instead
    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          // Title comes from the real assignment (no hard-coded subject)
          title: Text(a == null ? 'Marks Entry' : '${a.className} • ${a.subjectName}'),
        ),
        body: _buildBody(),
        bottomNavigationBar: (a == null || a.isClassPublished) ? null : _buildButtons(),
      ),
    );
  }

  Widget _banner(IconData icon, Color color, Color background, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: background,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  // Stays on screen after "Marks not saved", so the list can be opened again
  Widget _notSavedBanner(AppSemanticColors semantic) {
    final count = _notSaved.length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      color: semantic.dangerSurface,
      child: Row(
        children: [
          Icon(Icons.error_outline, color: semantic.danger, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(count == 1
                ? 'Your change was not saved: results were published while editing.'
                : 'Your $count changes were not saved: results were published while editing.'),
          ),
          TextButton(onPressed: _showNotSaved, child: const Text('Show')),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loadError != null) return ErrorView(error: _loadError!, onRetry: _load);
    if (_data == null) return const LoadingView(message: 'Loading students...');

    final semantic = AppSemanticColors.of(context);
    final a = _data!.assignment;
    final rows = _data!.rows;
    final locked = a.isClassPublished;
    const bold = TextStyle(fontWeight: FontWeight.bold);

    return Column(
      children: [
        // Info bar: counts + status badge.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: semantic.surfaceCard,
            border: Border(bottom: BorderSide(color: semantic.border)),
          ),
          child: Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_data!.examName != null) ExamChip(_data!.examName),
              Text('Students: ${rows.length}', style: bold),
              Text('Max marks: ${a.maxMarks}', style: bold),
              StatusChip.marks(a.marksStatus(unsaved: _hasUnsavedChanges)),
            ],
          ),
        ),
        if (_examNotice != null)
          _banner(Icons.info_outline, semantic.warning, semantic.warningSurface, _examNotice!),
        if (locked)
          _banner(Icons.lock, semantic.success, semantic.successSurface,
              'Results are published. Marks are locked.'),
        if (locked && _notSaved.isNotEmpty) _notSavedBanner(semantic),
        if (!locked && _hasUnsavedChanges)
          _banner(Icons.edit_note, semantic.unsaved, semantic.unsavedSurface,
              'Unsaved changes. Use Save Progress or Review & Submit to keep them.'),
        if (!locked && !_hasUnsavedChanges && a.state == SubmissionState.submitted)
          _banner(Icons.verified, semantic.success, semantic.successSurface,
              'Final submitted. You can still correct marks until results are published.'),
        // Students the Class Teacher deleted: say so instead of letting them silently vanish
        for (final notice in _data!.removedStudents)
          _banner(Icons.person_remove_outlined, semantic.warning, semantic.warningSurface,
              notice.message),
        Expanded(
          child: rows.isEmpty
              ? const EmptyView(message: 'No students in this class yet.')
              : Form(
                  key: _formKey,
                  autovalidateMode: _autovalidate,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: rows.length,
                    itemBuilder: (context, index) => _studentRow(index, a.maxMarks, locked, semantic),
                  ),
                ),
        ),
      ],
    );
  }

  void _onMaxMarksExceeded(int studentId, String attempted, int maxMarks) {
    if (!mounted) return;
    setState(() {
      _limitNotices[studentId] = 'You entered $attempted — max marks are $maxMarks.';
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Cannot enter more than $maxMarks marks.'),
          backgroundColor: AppColors.danger,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Widget _studentRow(int index, int maxMarks, bool locked, AppSemanticColors semantic) {
    final row = _data!.rows[index];
    final isLast = index == _data!.rows.length - 1;
    final limitNotice = _limitNotices[row.studentId];

    return Card(
      key: ValueKey(row.studentId), // the box stays with its student if the list changes
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: semantic.infoSurface,
                  foregroundColor: semantic.accent,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(row.rollNo)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(row.studentName,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 116,
                  child: TextFormField(
                    controller: _controllers[index],
                    focusNode: _focusNodes[index],
                    enabled: !locked,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      _MaxMarksInputFormatter(
                        maxMarks,
                        onExceeded: (attempted) =>
                            _onMaxMarksExceeded(row.studentId, attempted, maxMarks),
                      ),
                    ],
                    onChanged: (_) {
                      if (_limitNotices.containsKey(row.studentId)) {
                        setState(() => _limitNotices.remove(row.studentId));
                      }
                    },
                    textInputAction: isLast ? TextInputAction.done : TextInputAction.next,
                    onFieldSubmitted: (_) {
                      // Jump to the next student's box
                      if (!isLast) {
                        FocusScope.of(context).requestFocus(_focusNodes[index + 1]);
                      } else {
                        FocusScope.of(context).unfocus();
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Marks',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      suffixText: '/$maxMarks',
                      isDense: true,
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) return null; // empty is fine while saving progress
                      final number = int.tryParse(value);
                      if (number == null || number < 0 || number > maxMarks) {
                        return '0 - $maxMarks';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            if (limitNotice != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 15, color: semantic.danger),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      limitNotice,
                      key: Key('limitNotice_${row.studentId}'),
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.danger,
                        fontWeight: FontWeight.w600,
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

  Widget _buildButtons() {
    final semantic = AppSemanticColors.of(context);
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: semantic.surfaceCard,
          border: Border(top: BorderSide(color: semantic.border)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isSaving ? null : _saveProgress,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save Progress', textAlign: TextAlign.center),
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _reviewAndSubmit,
                icon: _isSaving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('Review & Submit Marks', textAlign: TextAlign.center),
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MaxMarksInputFormatter extends TextInputFormatter {
  final int maxMarks;
  final void Function(String attempted)? onExceeded;
  const _MaxMarksInputFormatter(this.maxMarks, {this.onExceeded});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final parsed = int.tryParse(newValue.text);
    if (parsed == null || parsed < 0 || parsed > maxMarks) {
      if (parsed != null && parsed > maxMarks) {
        onExceeded?.call(newValue.text);
      }
      return oldValue;
    }
    return newValue;
  }
}
