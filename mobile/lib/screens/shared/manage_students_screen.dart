// lib/screens/shared/manage_students_screen.dart
// Opened from the side menu ("Manage Students") by the Admin and Class Teachers.
//  - Admin: every class.  Class Teacher: ONLY their own class.
//    (Subject teachers do not get this screen; the API answers them 403.)
//  - Add a student (name + roll number) or delete one (with a clear confirmation).
//    There is no "edit student": a wrong entry is deleted and added again.
//  - Deleting removes the student AND all their marks from every subject of the class;
//    the subject teachers then see a notice on their marks screen.
//  - Blocked while the class results are published (locked).
//  - Adding a student makes that class's subjects "not submitted" again,
//    because the new student has no marks yet.

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../models/student.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';

class ManageStudentsScreen extends StatefulWidget {
  final bool embedded;
  final ValueListenable<int>? refreshTick;
  const ManageStudentsScreen({super.key, this.embedded = false, this.refreshTick});

  @override
  State<ManageStudentsScreen> createState() => _ManageStudentsScreenState();
}

class _ManageStudentsScreenState extends State<ManageStudentsScreen> {
  // classId -> class name, for the dropdown
  Map<int, String>? _classOptions;
  Object? _optionsError;

  int? _selectedClassId;
  Future<ClassStudents>? _studentsFuture;
  bool _isWorking = false;

  @override
  void initState() {
    super.initState();
    widget.refreshTick?.addListener(_onRefreshTick);
    _loadClassOptions();
  }

  @override
  void didUpdateWidget(covariant ManageStudentsScreen oldWidget) {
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
    if (mounted) _loadClassOptions();
  }

  // Which classes can this user manage?
  Future<void> _loadClassOptions() async {
    setState(() {
      _classOptions = null;
      _optionsError = null;
    });
    try {
      final user = dataService.currentUser!;
      final options = <int, String>{};
      if (user.isAdmin) {
        final overview = await dataService.getOverview();
        for (final c in overview.classes) {
          options[c.id] = c.name;
        }
      } else if (user.isClassTeacher) {
        // A Class Teacher manages ONLY their own class (not classes they just teach a subject in)
        options[user.classTeacherOfClassId!] = user.classTeacherOfClassName!;
      }
      final sortedIds = options.keys.toList()..sort();
      if (!mounted) return; // screen closed while loading
      setState(() {
        _classOptions = {for (final id in sortedIds) id: options[id]!};
        if (sortedIds.isEmpty) {
          _selectedClassId = null;
          _studentsFuture = null;
        } else {
          final targetId =
              (_selectedClassId != null && options.containsKey(_selectedClassId))
                  ? _selectedClassId!
                  : sortedIds.first;
          _selectClass(targetId);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _optionsError = e);
    }
  }

  void _selectClass(int classId) {
    _selectedClassId = classId;
    _studentsFuture = dataService.getClassStudents(classId);
  }

  Future<void> _reloadStudents() async {
    if (_selectedClassId == null) return;
    setState(() => _selectClass(_selectedClassId!));
    try {
      await _studentsFuture;
    } catch (_) {}
  }

  Future<void> _addStudent(ClassStudents data) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _StudentFormDialog(className: data.className),
    );
    if (result == null) return;

    setState(() => _isWorking = true);
    try {
      final student = await dataService.addStudent(data.classId, result.$1, result.$2);
      if (!mounted) return;
      showMessage(context,
          '${student.fullName} added (roll ${student.rollNo}). Teachers must enter marks and submit again.');
      _reloadStudents();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<void> _editStudent(Student student, String className) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _StudentFormDialog(className: className, existing: student),
    );
    if (result == null) return;

    setState(() => _isWorking = true);
    try {
      final updated = await dataService.updateStudent(student.id, result.$1, result.$2);
      if (!mounted) return;
      showMessage(context, '${updated.fullName} updated (roll ${updated.rollNo}).');
      _reloadStudents();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<void> _deleteStudent(Student student, String className) async {
    final actor = dataService.currentUser?.isAdmin == true ? 'Admin' : 'Class Teacher';
    final ok = await confirmDialog(
      context,
      title: 'Permanently delete ${student.fullName}?',
      message: '• ${student.fullName} (roll ${student.rollNo}) will be permanently deleted from $className.\n'
          '• ALL of their marks across every subject are permanently removed (NOT retained).\n'
          '• Subject teachers of $className will see a notice: removed by the $actor. This cannot be undone.',
      confirmText: 'Delete from all subjects',
      isDanger: true,
    );
    if (!ok) return;

    setState(() => _isWorking = true);
    try {
      // e.g. "Ali was deleted from Class 8 - B by the Class Teacher (removed from all subjects)."
      final message = await dataService.deleteStudent(student.id);
      if (!mounted) return;
      showMessage(context, message);
      _reloadStudents();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('Manage Students')),
      body: _buildBody(),
      floatingActionButton: _buildAddButton(),
    );
  }

  Widget? _buildAddButton() {
    if (_studentsFuture == null) return null;
    return FutureBuilder<ClassStudents>(
      future: _studentsFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done ||
            data == null ||
            data.isPublished) {
          return const SizedBox.shrink(); // no "Add" while loading or locked
        }
        return FloatingActionButton.extended(
          onPressed: _isWorking ? null : () => _addStudent(data),
          icon: const Icon(Icons.person_add),
          label: const Text('Add student'),
        );
      },
    );
  }

  Widget _buildBody() {
    if (_optionsError != null) {
      return ErrorView(error: _optionsError!, onRetry: _loadClassOptions);
    }
    if (_classOptions == null) return const LoadingView();
    if (_classOptions!.isEmpty) {
      return const EmptyView(
          message: 'Only a Class Teacher or Admin can manage students.');
    }

    final semantic = AppSemanticColors.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 4),
                child: Text(
                  'Class',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: semantic.muted,
                  ),
                ),
              ),
              DropdownButtonFormField<int>(
                initialValue: _selectedClassId,
                isExpanded: true,
                isDense: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  prefixIcon: const Icon(Icons.class_outlined, size: 18),
                  prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  filled: true,
                  fillColor: semantic.surfaceCard,
                ),
                items: [
                  for (final entry in _classOptions!.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) {
                  if (id != null) setState(() => _selectClass(id));
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<ClassStudents>(
            future: _studentsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LoadingView(message: 'Loading students...');
              }
              if (snapshot.hasError) {
                return ErrorView(error: snapshot.error!, onRetry: _reloadStudents);
              }
              return _studentList(snapshot.data!, semantic);
            },
          ),
        ),
      ],
    );
  }

  Widget _studentList(ClassStudents data, AppSemanticColors semantic) {
    return RefreshIndicator(
      onRefresh: _reloadStudents,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        children: [
          if (data.isPublished)
            Card(
              color: semantic.successSurface,
              child: ListTile(
                leading: Icon(Icons.lock, color: semantic.success),
                title: const Text('Results published — class is locked'),
                subtitle: Text(
                  dataService.currentUser?.isAdmin == true
                      ? 'The Class Teacher must unpublish results before adding, editing, or deleting students.'
                      : 'Unpublish results before adding, editing, or deleting students.',
                ),
              ),
            ),
          Text('${data.students.length} students in ${data.className}',
              style: TextStyle(color: semantic.muted)),
          const SizedBox(height: 8),
          if (data.students.isEmpty)
            const EmptyView(message: 'No students yet. Tap "Add student".'),
          for (final student in data.students)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(student.rollNo)),
                  ),
                ),
                title: Text(student.fullName),
                subtitle: Text('Roll No. ${student.rollNo}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: data.isPublished
                          ? 'Locked while results are published'
                          : 'Edit student',
                      onPressed: (data.isPublished || _isWorking)
                          ? null
                          : () => _editStudent(student, data.className),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      color: semantic.danger,
                      tooltip: data.isPublished
                          ? 'Locked while results are published'
                          : 'Delete student',
                      onPressed: (data.isPublished || _isWorking)
                          ? null
                          : () => _deleteStudent(student, data.className),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Popup with 2 fields: name + roll number. Returns (name, rollNo).
class _StudentFormDialog extends StatefulWidget {
  final String className;
  final Student? existing;
  const _StudentFormDialog({required this.className, this.existing});

  @override
  State<_StudentFormDialog> createState() => _StudentFormDialogState();
}

class _StudentFormDialogState extends State<_StudentFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.existing?.fullName ?? '');
  late final _rollController = TextEditingController(text: widget.existing?.rollNo ?? '');

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _nameController.dispose();
    _rollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEdit
          ? 'Edit ${widget.existing!.fullName}'
          : 'Add student to ${widget.className}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              autofocus: true,
              maxLength: 100, // same limit as the database
              decoration: const InputDecoration(labelText: 'Student name'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Name is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _rollController,
              maxLength: 10, // same limit as the database
              decoration: const InputDecoration(
                  labelText: 'Roll number', hintText: 'e.g. 06'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Roll number is required' : null,
            ),
            if (!_isEdit) ...[
              const SizedBox(height: 12),
              Text(
                'Adding a student reopens all subjects for mark entry.',
                style: TextStyle(fontSize: 12, color: AppSemanticColors.of(context).muted),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
                context, (_nameController.text.trim(), _rollController.text.trim()));
          },
          child: Text(_isEdit ? 'Save changes' : 'Add'),
        ),
      ],
    );
  }
}
