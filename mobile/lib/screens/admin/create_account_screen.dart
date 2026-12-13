// lib/screens/admin/create_account_screen.dart
// Admin creates a Teacher or Principal/VP account (= "Registration"), or EDITS one later.
// The server generates the Login ID (never changes) + a temporary password.
//
// Teaching duties are picked "Subject first":
//   1. search + pick a subject (e.g. Mathematics)
//   2. search + tick the classes for it (e.g. Class 8 - A, Class 8 - B)
//   3. every duty is shown as a removable chip: "Mathematics → Class 8 - A"
// Class Teacher of: a searchable class picker (classes that already have one are greyed out).

import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../../models/account.dart';
import '../../models/app_user.dart';
import '../../models/school_class.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/search_picker.dart';
import 'credentials_dialog.dart';

class CreateAccountScreen extends StatefulWidget {
  final AppUser? existing; // null = create a new account
  const CreateAccountScreen({super.key, this.existing});

  @override
  State<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends State<CreateAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _classesPickerKey = GlobalKey();
  late final _nameController = TextEditingController(text: widget.existing?.fullName ?? '');
  late final _emailController = TextEditingController(text: widget.existing?.contactEmail ?? '');

  late String _role = widget.existing?.role ?? 'teacher';
  late int? _classTeacherOfClassId = widget.existing?.classTeacherOfClassId;
  final Set<SubjectClassPair> _pairs = {}; // what this teacher will teach
  int? _pickedSubjectId; // step 1
  bool _needsClassSelection = false;
  bool _isSaving = false;

  String _initialName = '';
  String _initialEmail = '';
  late final String _initialRole = widget.existing?.role ?? 'teacher';
  int? _initialClassTeacherOfClassId;
  Set<SubjectClassPair> _initialPairs = {};
  bool _wasDirty = false;
  bool _allowPop = false;

  // Loaded from the API: classes (with who teaches what) + all subjects
  List<SchoolClass>? _classes;
  List<SubjectInfo>? _subjects;
  Object? _loadError;

  bool get _isEdit => widget.existing != null;

  bool get _hasUnsavedChanges {
    if (_classes == null || _subjects == null) return false;
    return _nameController.text.trim() != _initialName ||
        _emailController.text.trim() != _initialEmail ||
        _role != _initialRole ||
        (_role == 'teacher' && _needsClassSelection) ||
        (_role == 'teacher' && _classTeacherOfClassId != _initialClassTeacherOfClassId) ||
        (_role == 'teacher' && !setEquals(_pairs, _initialPairs));
  }

  void _onTextChanged() {
    final dirty = _hasUnsavedChanges;
    if (dirty != _wasDirty && mounted) {
      setState(() => _wasDirty = dirty);
    }
  }

  @override
  void initState() {
    super.initState();
    _initialName = _nameController.text.trim();
    _initialEmail = _emailController.text.trim();
    _initialClassTeacherOfClassId = _classTeacherOfClassId;
    _nameController.addListener(_onTextChanged);
    _emailController.addListener(_onTextChanged);
    _load();
  }

  @override
  void dispose() {
    _nameController.removeListener(_onTextChanged);
    _emailController.removeListener(_onTextChanged);
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final overview = await dataService.getOverview();
      final subjects = await dataService.getSubjects();
      if (!mounted) return;
      setState(() {
        _classes = overview.classes;
        _subjects = subjects;
        _pairs.clear();
        // Editing: reconcile Class Teacher and subject duties from fresh overview data
        if (_isEdit) {
          _classTeacherOfClassId = overview.classes
              .where((c) => c.classTeacherId == widget.existing!.id)
              .firstOrNull
              ?.id;
          for (final c in overview.classes) {
            for (final s in c.subjects) {
              if (s.teacherId == widget.existing!.id) _pairs.add(SubjectClassPair(s.subjectId, c.id));
            }
          }
        }
        _initialClassTeacherOfClassId = _classTeacherOfClassId;
        _initialPairs = Set.of(_pairs);
        _wasDirty = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  SubjectInfo? _subject(int id) => _subjects!.where((s) => s.id == id).firstOrNull;
  SchoolClass? _class(int id) => _classes!.where((c) => c.id == id).firstOrNull;

  // ---------------- pickers ----------------

  Future<void> _pickClassTeacherOf() async {
    final myId = widget.existing?.id;
    final picked = await showSearchPicker<int?>(
      context,
      title: 'Class Teacher of',
      searchHint: 'Search classes',
      selected: _classTeacherOfClassId,
      items: [
        const PickerItem(value: null, title: 'Not a Class Teacher', icon: Icons.block),
        for (final c in _classes!)
          PickerItem(
            value: c.id,
            title: c.name,
            icon: Icons.class_outlined,
            // one Class Teacher per class
            enabled: c.classTeacherId == null || c.classTeacherId == myId,
            subtitle: c.classTeacherId == null
                ? 'No Class Teacher yet'
                : c.classTeacherId == myId
                    ? 'This teacher'
                    : 'Class Teacher: ${c.classTeacherName}',
          ),
      ],
    );
    if (picked != null) setState(() => _classTeacherOfClassId = picked.value);
  }

  // Step 1: which subject?
  Future<void> _pickSubject() async {
    final picked = await showSearchPicker<int>(
      context,
      title: 'Step 1 - Pick a subject',
      searchHint: 'Search subjects',
      selected: _pickedSubjectId,
      items: [
        for (final s in _subjects!)
          PickerItem(
            value: s.id,
            title: s.name,
            subtitle: 'Out of ${s.maxMarks}',
            icon: Icons.menu_book_outlined,
          ),
      ],
    );
    if (picked != null) {
      setState(() {
        _pickedSubjectId = picked.value;
        _needsClassSelection = !_pairs.any((p) => p.subjectId == picked.value);
      });
      await _pickClasses();
    }
  }

  // Step 2: which classes for that subject?
  Future<void> _pickClasses() async {
    final subjectId = _pickedSubjectId!;
    final subject = _subject(subjectId)!;
    final myId = widget.existing?.id;

    final picked = await showMultiSearchPicker<int>(
      context,
      title: 'Step 2 - Classes for ${subject.name}',
      searchHint: 'Search classes',
      selected: {for (final p in _pairs) if (p.subjectId == subjectId) p.classId},
      items: [
        for (final c in _classes!) _classItem(c, subjectId, myId),
      ],
    );
    if (!mounted) return;
    if (picked == null) {
      setState(() {
        _needsClassSelection = !_pairs.any((p) => p.subjectId == subjectId);
      });
      return;
    }
    setState(() {
      if (picked.isEmpty) {
        _needsClassSelection = true;
      } else {
        _pairs.removeWhere((p) => p.subjectId == subjectId);
        _pairs.addAll(picked.map((classId) => SubjectClassPair(subjectId, classId)));
        _needsClassSelection = false;
      }
    });
  }

  PickerItem<int> _classItem(SchoolClass c, int subjectId, int? myId) {
    final taught = c.subjects.where((s) => s.subjectId == subjectId).firstOrNull;
    if (taught == null) {
      return PickerItem(
        value: c.id,
        title: c.name,
        enabled: !c.isPublished,
        subtitle: c.isPublished
            ? 'Results published - cannot add a subject'
            : 'Not taught here yet - will be added',
      );
    }
    return PickerItem(
      value: c.id,
      title: c.name,
      subtitle: taught.teacherId == myId
          ? 'Taught by this teacher'
          : 'Now: ${taught.teacherName ?? 'nobody'} - moves to this teacher (marks kept)',
    );
  }

  // ---------------- save ----------------

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_role == 'teacher' && _needsClassSelection) {
      final pickerCtx = _classesPickerKey.currentContext;
      if (pickerCtx != null) {
        await Scrollable.ensureVisible(
          pickerCtx,
          alignment: 0.25,
          duration: const Duration(milliseconds: 250),
        );
      }
      if (!mounted) return;
      showMessage(
        context,
        'Select at least one class for ${_subject(_pickedSubjectId!)!.name} before saving.',
        isError: true,
      );
      return;
    }
    setState(() => _isSaving = true);
    final isTeacher = _role == 'teacher';
    final pairs = isTeacher ? _sortedPairs() : <SubjectClassPair>[];

    try {
      if (_isEdit) {
        await dataService.updateUser(
          widget.existing!.id,
          EditUserRequest(
            fullName: _nameController.text.trim(),
            contactEmail: _emailController.text.trim(),
            classTeacherOfClassId: isTeacher ? _classTeacherOfClassId : null,
            assignments: pairs,
          ),
        );
        if (!mounted) return;
        final name = _nameController.text.trim();
        showMessage(
          context,
          isTeacher
              ? '$name saved (${pairs.length} teaching ${pairs.length == 1 ? 'duty' : 'duties'}).'
              : '$name saved.',
        );
        _allowPop = true;
        Navigator.pop(context, true);
      } else {
        final credentials = await dataService.register(NewAccountRequest(
          fullName: _nameController.text.trim(),
          role: _role,
          contactEmail: _emailController.text.trim(),
          classTeacherOfClassId: isTeacher ? _classTeacherOfClassId : null,
          assignments: pairs,
        ));
        if (!mounted) return;
        await showCredentialsDialog(context, credentials, isReset: false);
        if (mounted) {
          _allowPop = true;
          Navigator.pop(context, true); // back to the users list
        }
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  List<SubjectClassPair> _sortedPairs() {
    final list = _pairs.where((p) => _subject(p.subjectId) != null && _class(p.classId) != null).toList();
    list.sort((a, b) {
      final bySubject = _subject(a.subjectId)!.name.compareTo(_subject(b.subjectId)!.name);
      return bySubject != 0 ? bySubject : _class(a.classId)!.name.compareTo(_class(b.classId)!.name);
    });
    return list;
  }

  // ---------------- UI ----------------

  Future<void> _confirmLeave() async {
    final discard = await confirmDialog(
      context,
      title: 'Leave without saving?',
      message: 'You have unsaved changes for ${_nameController.text.trim().isEmpty ? 'this account' : _nameController.text.trim()}. '
          'If you leave now, these changes will not be saved.',
      confirmText: 'Discard',
      cancelText: 'Stay',
      isDanger: true,
    );
    if (discard && mounted) {
      _allowPop = true;
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final dirty = _hasUnsavedChanges;
    return PopScope(
      canPop: _allowPop || !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_isEdit ? 'Edit ${widget.existing!.fullName}' : 'Create Account')),
        body: _loadError != null
            ? ErrorView(error: _loadError!, onRetry: _load)
            : (_classes == null || _subjects == null)
                ? const LoadingView()
                : _buildForm(),
        bottomNavigationBar: _classes == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (dirty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Icon(Icons.edit_note, size: 18, color: semantic.warning),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Unsaved changes — press ${_isEdit ? 'Save changes' : 'Create account'} to apply.',
                                  style: TextStyle(
                                    color: semantic.warning,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      FilledButton.icon(
                        onPressed: _isSaving ? null : _save,
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                        icon: _isSaving
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Icon(_isEdit ? Icons.save : Icons.person_add_alt_1),
                        label: Text(_isEdit ? 'Save changes' : 'Create account'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _section(String title, IconData icon, List<Widget> children, {String? hint}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
            ]),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            ],
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _buildForm() {
    final nameField = TextFormField(
      controller: _nameController,
      maxLength: 100,
      decoration: const InputDecoration(
        labelText: 'Full name',
        hintText: 'e.g. Ali Raza',
        prefixIcon: Icon(Icons.person),
      ),
      validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null,
    );
    final emailField = TextFormField(
      controller: _emailController,
      keyboardType: TextInputType.emailAddress,
      maxLength: 150,
      decoration: const InputDecoration(
        labelText: 'Contact email',
        hintText: 'e.g. ali.raza@gmail.com',
        helperText: 'Optional',
        prefixIcon: Icon(Icons.mail_outline),
      ),
      validator: (v) {
        final value = v?.trim() ?? '';
        if (value.isEmpty) return null;
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
          return 'Enter a valid email';
        }
        return null;
      },
    );

    return Form(
      key: _formKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 700;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _section('Account', Icons.person_outline, [
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: nameField),
                      const SizedBox(width: 12),
                      Expanded(child: emailField),
                    ],
                  )
                else ...[
                  nameField,
                  const SizedBox(height: 8),
                  emailField,
                ],
                const SizedBox(height: 8),
                if (_isEdit)
                  Text(
                    'Editing ${widget.existing!.fullName} • ${widget.existing!.isVp ? 'Principal / VP' : 'Teacher'} • '
                    'Login ID: ${widget.existing!.loginId} (fixed)',
                    style: const TextStyle(color: AppColors.muted),
                  )
                else ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'teacher', label: Text('Teacher'), icon: Icon(Icons.co_present)),
                      ButtonSegment(
                          value: 'vp', label: Text('Principal / VP'), icon: Icon(Icons.account_balance)),
                    ],
                    selected: {_role},
                    onSelectionChanged: (value) => setState(() => _role = value.first),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'The Login ID is generated automatically and cannot be changed.',
                    style: TextStyle(color: AppSemanticColors.of(context).muted, fontSize: 13),
                  ),
                ],
              ]),
              if (_role == 'teacher') ..._teacherSections(),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  String? _dutyChangeNote(SubjectClassPair pair) {
    final cls = _class(pair.classId);
    if (cls == null) return null;
    final taught = cls.subjects.where((s) => s.subjectId == pair.subjectId).firstOrNull;
    if (taught == null) return 'New in class';
    if (taught.teacherId == widget.existing?.id) return null;
    return 'Moves from ${taught.teacherName ?? 'nobody'} (marks kept)';
  }

  List<Widget> _teacherSections() {
    final picked = _pickedSubjectId == null ? null : _subject(_pickedSubjectId!);
    final pickedCount =
        picked == null ? 0 : _pairs.where((p) => p.subjectId == picked.id).length;
    final ctClass = _classTeacherOfClassId == null ? null : _class(_classTeacherOfClassId!);
    final sorted = _sortedPairs();
    final removed = _initialPairs
        .where((p) => !_pairs.contains(p) && _subject(p.subjectId) != null && _class(p.classId) != null)
        .toList();
    final semantic = AppSemanticColors.of(context);

    return [
      _section('Class Teacher (optional)', Icons.person_pin_outlined, [
        PickerField(
          label: 'Class Teacher of',
          valueText: ctClass?.name ?? 'Not a Class Teacher',
          isEmpty: ctClass == null,
          icon: Icons.groups_outlined,
          onTap: _pickClassTeacherOf,
        ),
      ], hint: 'Can add / delete students and publish result cards for that class.'),
      _section('Subjects to teach (optional)', Icons.menu_book_outlined, [
        PickerField(
          label: '1. Subject',
          valueText: picked == null
              ? 'Search and pick a subject'
              : '${picked.name} (out of ${picked.maxMarks})',
          isEmpty: picked == null,
          icon: Icons.menu_book_outlined,
          onTap: _pickSubject,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: _classesPickerKey,
          onPressed: picked == null ? null : _pickClasses,
          icon: const Icon(Icons.checklist),
          label: Text(picked == null
              ? '2. Pick classes (choose a subject first)'
              : '2. Pick classes for ${picked.name} ($pickedCount selected)'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
            side: _needsClassSelection && picked != null
                ? BorderSide(color: semantic.danger, width: 1.5)
                : null,
          ),
        ),
        if (_needsClassSelection && picked != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(Icons.info_outline, size: 16, color: semantic.danger),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Select at least one class for ${picked.name} before saving.',
                    style: TextStyle(color: semantic.danger, fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _pickedSubjectId = null;
                    _needsClassSelection = false;
                  }),
                  child: const Text('Clear'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Text(
          sorted.isEmpty
              ? 'No teaching duties assigned yet.'
              : 'Duties after saving (${sorted.length}):',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (sorted.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in sorted) _dutyChip(p, semantic),
            ],
          ),
        ],
        if (removed.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Will remove (${removed.length}): ${removed.map((p) => '${_subject(p.subjectId)!.name} • ${_class(p.classId)!.name}').join(', ')}',
            style: TextStyle(color: semantic.warning, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
        if (_isEdit) ...[
          const SizedBox(height: 10),
          const Text(
            'A subject with entered marks cannot be removed here; reassign it in the Classes tab instead.',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ], hint: 'Pick a subject, then choose the classes for it. Press Save changes at the bottom to persist.'),
    ];
  }

  Widget _dutyChip(SubjectClassPair p, AppSemanticColors semantic) {
    final label = '${_subject(p.subjectId)!.name} • ${_class(p.classId)!.name}';
    final note = _dutyChangeNote(p);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: note == null ? semantic.surfaceSubtle : semantic.warningSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: note == null ? semantic.border : semantic.warning),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            note == null ? Icons.class_outlined : Icons.swap_horiz,
            size: 16,
            color: note == null ? AppColors.primary : semantic.warning,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                if (note != null)
                  Text(
                    note,
                    style: TextStyle(fontSize: 11, color: semantic.warning, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
          IconButton(
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.close, size: 16),
            tooltip: 'Remove $label',
            onPressed: () => setState(() => _pairs.remove(p)),
          ),
        ],
      ),
    );
  }
}
