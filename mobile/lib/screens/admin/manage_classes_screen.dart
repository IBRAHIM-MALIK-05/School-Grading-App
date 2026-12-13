// lib/screens/admin/manage_classes_screen.dart
// Admin Panel > Classes tab: every class with its Class Teacher and subject teachers.
//  - Search by class name, Class Teacher or subject teacher
//  - "New class": create a class and pick its teachers
//  - "Edit" on each card: change the name, Class Teacher, subjects and their teachers
//  - "Delete" on each card: soft delete (hidden in the app, kept in the database)
//  - "View Results" on each card: the class's submission status and every student's result card
//    (view only; the Admin may also generate a Performance Review, but cannot print or publish)

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../models/school_class.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/search_picker.dart';
import '../shared/class_tracker_screen.dart';
import 'class_editor_screen.dart';

class ClassesTab extends StatefulWidget {
  final ValueListenable<int>? refreshTick;
  const ClassesTab({super.key, this.refreshTick});

  @override
  State<ClassesTab> createState() => _ClassesTabState();
}

class _ClassesTabState extends State<ClassesTab> with AutomaticKeepAliveClientMixin {
  late Future<SchoolOverview> _future;
  final Set<int> _busyDeleteClassIds = <int>{};
  final Set<int> _inFlightDeleteClassIds = <int>{};
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.refreshTick?.addListener(_onRefreshTick);
    _future = dataService.getOverview();
  }

  @override
  void didUpdateWidget(covariant ClassesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      oldWidget.refreshTick?.removeListener(_onRefreshTick);
      widget.refreshTick?.addListener(_onRefreshTick);
    }
  }

  @override
  void dispose() {
    widget.refreshTick?.removeListener(_onRefreshTick);
    super.dispose();
  }

  void _onRefreshTick() {
    if (mounted) _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _future = dataService.getOverview();
    });
    try {
      await _future;
    } catch (_) {} // FutureBuilder shows the error + Retry; do not rethrow into the caller
  }

  Future<void> _openEditor({SchoolClass? existing}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ClassEditorScreen(existing: existing)),
    );
    if (saved == true) _reload();
  }

  // The class's status and result cards (the same screen the Principal / VP uses)
  Future<void> _openResults(SchoolClass c) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => ClassTrackerScreen(classId: c.id, isClassTeacher: false)));
    if (mounted) _reload(); // a review written there does not change the list, but marks may have
  }

  // Soft delete: the class leaves every list, but its students + marks stay in the database.
  Future<void> _delete(SchoolClass c) async {
    if (_busyDeleteClassIds.contains(c.id)) return;
    setState(() => _busyDeleteClassIds.add(c.id));
    try {
      final ok = await confirmDialog(
        context,
        title: 'Delete ${c.name}?',
        message: '• ${c.name} will be soft deleted and hidden from active lists and pickers.\n'
            '• Its ${c.studentCount} student(s) and all marks are retained in the database.\n'
            '• Its Class Teacher becomes free to lead another class.',
        confirmText: 'Delete',
        isDanger: true,
      );
      if (!ok || !mounted) return;

      setState(() => _inFlightDeleteClassIds.add(c.id));
      final message = await dataService.softDeleteClass(c.id);
      if (!mounted) return;
      showMessage(context, message);
      _reload();
    } catch (e) {
      if (mounted) {
        showMessage(context, errorText(e), isError: true);
        _reload();
      }
    } finally {
      if (mounted) {
        setState(() {
          _busyDeleteClassIds.remove(c.id);
          _inFlightDeleteClassIds.remove(c.id);
        });
      }
    }
  }

  bool _matches(SchoolClass c) {
    final q = _query.trim().toLowerCase();
    return q.isEmpty ||
        c.name.toLowerCase().contains(q) ||
        (c.classTeacherName?.toLowerCase().contains(q) ?? false) ||
        c.subjects.any((s) =>
            s.subjectName.toLowerCase().contains(q) ||
            (s.teacherName?.toLowerCase().contains(q) ?? false));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'classes',
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('New class'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SearchBox(
                hint: 'Search classes or teachers',
                onChanged: (v) => setState(() => _query = v)),
          ),
          Expanded(
            child: FutureBuilder<SchoolOverview>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LoadingView(message: 'Loading classes...');
                }
                if (snapshot.hasError) return ErrorView(error: snapshot.error!, onRetry: _reload);
                final all = snapshot.data!.classes;
                final classes = all.where(_matches).toList();

                return RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      Text('Showing ${classes.length} of ${all.length} classes',
                          style: const TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 8),
                      if (classes.isEmpty) const EmptyView(message: 'No class matches your search.'),
                      for (final c in classes) _classCard(c),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // Narrow-phone safe: the name has its own line and wraps; the actions sit in a Wrap that moves
  // a button to the next line instead of overflowing (320 px, long names, large text).
  Widget _classCard(SchoolClass c) {
    final count = c.studentCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.class_outlined, color: AppColors.primary),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(c.name,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text('$count ${count == 1 ? 'student' : 'students'}',
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.person_pin_outlined, size: 18, color: AppColors.muted),
                const SizedBox(width: 6),
                Flexible( // a long name wraps instead of overflowing on a narrow phone
                  child: Text(
                    'Class Teacher: ${c.classTeacherName ?? 'not assigned'}',
                    style: TextStyle(
                        color: c.classTeacherName == null ? AppColors.warning : null,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (c.subjects.isEmpty)
              const Text('No subjects yet', style: TextStyle(color: AppColors.muted))
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  // Looks like an outlined chip, but a long "subject • teacher" wraps onto
                  // a second line instead of being cut off (a Chip keeps one line and fades)
                  for (final s in c.subjects)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                      ),
                      child: Text('${s.subjectName} (${s.maxMarks}) • ${s.teacherName ?? '-'}',
                          style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: Key('viewResults${c.id}'),
                  onPressed: () => _openResults(c),
                  icon: const Icon(Icons.assignment_outlined, size: 18),
                  label: Text('View Results', semanticsLabel: 'View Results of ${c.name}'),
                ),
                TextButton.icon(
                  onPressed: () => _openEditor(existing: c),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text('Edit', semanticsLabel: 'Edit ${c.name}'),
                ),
                IconButton(
                  icon: _inFlightDeleteClassIds.contains(c.id)
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline, color: AppColors.danger),
                  tooltip: 'Delete ${c.name}',
                  onPressed: _busyDeleteClassIds.contains(c.id) ? null : () => _delete(c),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
