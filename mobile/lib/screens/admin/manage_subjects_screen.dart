// lib/screens/admin/manage_subjects_screen.dart
// Admin Panel > Subjects tab: every subject of the school.
//  - Search as you type
//  - "Add subject": name + maximum marks (duplicate names are refused by the API, 409)
//  - "Edit": rename or change the maximum marks
//  - "Delete": only for a subject that is not taught in any class (otherwise 409)

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../models/school_class.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/search_picker.dart';

class SubjectsTab extends StatefulWidget {
  final ValueListenable<int>? refreshTick;
  final VoidCallback? onOpenClassesTab;
  const SubjectsTab({super.key, this.refreshTick, this.onOpenClassesTab});

  @override
  State<SubjectsTab> createState() => _SubjectsTabState();
}

class _SubjectsTabState extends State<SubjectsTab> with AutomaticKeepAliveClientMixin {
  late Future<List<SubjectInfo>> _future;
  final Set<int> _busyDeleteSubjectIds = <int>{};
  final Set<int> _inFlightDeleteSubjectIds = <int>{};
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.refreshTick?.addListener(_onRefreshTick);
    _future = dataService.getSubjects();
  }

  @override
  void didUpdateWidget(covariant SubjectsTab oldWidget) {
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
      _future = dataService.getSubjects();
    });
    try {
      await _future;
    } catch (_) {}
  }

  Future<void> _openDialog({SubjectInfo? existing}) async {
    final saved = await showDialog<SubjectInfo>(
      context: context,
      builder: (_) => _SubjectDialog(existing: existing),
    );
    if (saved == null || !mounted) return;
    showMessage(context, existing == null ? '${saved.name} added.' : '${saved.name} saved.');
    _reload();
  }

  Future<void> _delete(SubjectInfo s) async {
    if (!s.canDelete || _busyDeleteSubjectIds.contains(s.id)) return;
    setState(() => _busyDeleteSubjectIds.add(s.id));

    try {
      final ok = await confirmDialog(
        context,
        title: 'Permanently delete ${s.name}?',
        message: '• ${s.name} will be permanently deleted (cannot be undone).\n'
            '• Allowed only because it is unused in all classes and has no marks.',
        confirmText: 'Delete',
        isDanger: true,
      );
      if (!ok || !mounted) return;

      setState(() => _inFlightDeleteSubjectIds.add(s.id));
      final message = await dataService.deleteSubject(s.id);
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
          _busyDeleteSubjectIds.remove(s.id);
          _inFlightDeleteSubjectIds.remove(s.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'subjects',
        onPressed: () => _openDialog(),
        icon: const Icon(Icons.add),
        label: const Text('Add subject'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SearchBox(hint: 'Search subjects', onChanged: (v) => setState(() => _query = v)),
          ),
          Expanded(
            child: FutureBuilder<List<SubjectInfo>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LoadingView(message: 'Loading subjects...');
                }
                if (snapshot.hasError) return ErrorView(error: snapshot.error!, onRetry: _reload);
                final all = snapshot.data!;
                final q = _query.trim().toLowerCase();
                final subjects = all.where((s) => s.name.toLowerCase().contains(q)).toList();

                return RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      Text('Showing ${subjects.length} of ${all.length} subjects',
                          style: const TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 8),
                      if (subjects.isEmpty) const EmptyView(message: 'No subject matches your search.'),
                      for (final s in subjects) _subjectCard(s),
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

  Widget _subjectCard(SubjectInfo s) {
    final semantic = AppSemanticColors.of(context);
    final status = s.classCount > 0
        ? (s.classCount == 1 ? 'Taught in 1 active class' : 'Taught in ${s.classCount} active classes')
        : (s.deleteBlocker != null ? 'Protected (history retained)' : 'Unused');
    final blockerText = s.canDelete
        ? null
        : (s.deleteBlocker ??
            '${s.name} is taught in ${s.classCount} class(es). Remove it from those classes first.');

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.primary.withValues(alpha: 0.1),
              foregroundColor: AppColors.primary,
              child: const Icon(Icons.menu_book_outlined, size: 20),
            ),
            title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('Default max: ${s.maxMarks}  •  $status'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'Edit ${s.name}',
                  onPressed: () => _openDialog(existing: s),
                ),
                if (s.canDelete)
                  IconButton(
                    icon: _inFlightDeleteSubjectIds.contains(s.id)
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delete_outline, color: AppColors.danger),
                    tooltip: 'Delete ${s.name}',
                    onPressed: _busyDeleteSubjectIds.contains(s.id) ? null : () => _delete(s),
                  ),
              ],
            ),
          ),
          if (blockerText != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(Icons.lock_outline, size: 15, color: semantic.muted),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          blockerText,
                          style: TextStyle(fontSize: 12, color: semantic.muted),
                        ),
                      ),
                    ],
                  ),
                  if (s.classCount > 0 && widget.onOpenClassesTab != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: widget.onOpenClassesTab,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Open Classes tab'),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// Add / edit one subject. Returns the saved subject (null = cancelled).
class _SubjectDialog extends StatefulWidget {
  final SubjectInfo? existing;
  const _SubjectDialog({this.existing});

  @override
  State<_SubjectDialog> createState() => _SubjectDialogState();
}

class _SubjectDialogState extends State<_SubjectDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.existing?.name ?? '');
  late final _maxController =
      TextEditingController(text: '${widget.existing?.maxMarks ?? 100}');
  bool _isSaving = false;
  String? _serverError;

  @override
  void dispose() {
    _nameController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _serverError = null;
    });
    try {
      final name = _nameController.text.trim();
      final max = int.parse(_maxController.text.trim());
      final saved = widget.existing == null
          ? await dataService.createSubject(name, max)
          : await dataService.updateSubject(widget.existing!.id, name, max);
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      // e.g. 409 "A subject called English already exists." - shown inside the dialog
      if (mounted) setState(() => _serverError = errorText(e));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    return AlertDialog(
      title: Text(isNew ? 'Add subject' : 'Edit ${widget.existing!.name}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              autofocus: true,
              maxLength: 50, // same limit as the database
              decoration: const InputDecoration(
                  labelText: 'Subject name', hintText: 'e.g. Computer Science'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _maxController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Default maximum marks', hintText: '100'),
              validator: (v) {
                final n = int.tryParse(v?.trim() ?? '');
                if (n == null || n < 1 || n > 1000) return 'A number from 1 to 1000';
                return null;
              },
            ),
            if (_serverError != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_serverError!,
                    style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: Text(isNew ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
