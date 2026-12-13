// lib/screens/admin/previous_results_screen.dart
// Admin Panel > Previous Results: view permanently archived exam results (such as Assessment 1
// or published terms) and optionally archive a completed class's current marks into history.

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../models/app_notification.dart' show formatDay;
import '../../models/archived_result.dart';
import '../../models/school_class.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/search_picker.dart';

class PreviousResultsTab extends StatefulWidget {
  final ValueListenable<int>? refreshTick;
  final bool embedded;
  const PreviousResultsTab({super.key, this.refreshTick, this.embedded = true});

  @override
  State<PreviousResultsTab> createState() => _PreviousResultsTabState();
}

class _PreviousResultsTabState extends State<PreviousResultsTab>
    with AutomaticKeepAliveClientMixin {
  late Future<ArchivedResultsResponse> _future;
  String? _selectedExam;
  String? _selectedClass;
  String _query = '';
  bool _archiving = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.refreshTick?.addListener(_onRefreshTick);
    _future = dataService.getArchivedResults();
  }

  @override
  void didUpdateWidget(covariant PreviousResultsTab oldWidget) {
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
      _future = dataService.getArchivedResults(
        examName: _selectedExam,
        className: _selectedClass,
      );
    });
    try {
      await _future;
    } catch (_) {}
  }

  Future<void> _openDetail(ArchivedResultSummary item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ArchivedResultDetailScreen(resultId: item.id)),
    );
  }

  Future<void> _openArchiveDialog() async {
    if (_archiving) return;
    setState(() => _archiving = true);
    List<SchoolClass> classes = [];
    String defaultExam = 'Assessment 1';
    try {
      final overview = await dataService.getOverview();
      classes = overview.classes;
      try {
        final info = await dataService.getResultDate();
        if (info.examName != null && info.examName!.trim().isNotEmpty) {
          defaultExam = info.examName!.trim();
        }
      } catch (_) {}
    } catch (e) {
      if (mounted) {
        setState(() => _archiving = false);
        showMessage(context, errorText(e), isError: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _archiving = false);

    if (classes.isEmpty) {
      showMessage(context, 'No classes available to archive.', isError: true);
      return;
    }

    final req = await showDialog<(int, String)?>(
      context: context,
      builder: (_) => _ArchiveClassDialog(classes: classes, defaultExam: defaultExam),
    );
    if (req == null || !mounted) return;

    setState(() => _archiving = true);
    try {
      final message = await dataService.archiveClassResults(req.$1, examName: req.$2);
      if (!mounted) return;
      showMessage(context, message);
      _selectedExam = req.$2;
      _selectedClass = null;
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _archiving = false);
    }
  }

  bool _matches(ArchivedResultSummary r) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return r.studentName.toLowerCase().contains(q) ||
        r.rollNo.toLowerCase().contains(q) ||
        r.className.toLowerCase().contains(q) ||
        r.examName.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final semantic = AppSemanticColors.of(context);
    final body = FutureBuilder<ArchivedResultsResponse>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LoadingView(message: 'Loading previous results...');
        }
        if (snapshot.hasError) {
          return ErrorView(error: snapshot.error!, onRetry: _reload);
        }
        final data = snapshot.data!;
        final filtered = data.results.where(_matches).toList();
        final currentClassFilter =
            (_selectedClass != null && data.classes.contains(_selectedClass)) ? _selectedClass : null;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SearchBox(
                hint: 'Search student, roll number, or class',
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (data.exams.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('All exams'),
                        selected: _selectedExam == null,
                        onSelected: (_) {
                          setState(() => _selectedExam = null);
                          _reload();
                        },
                      ),
                    ),
                    for (final exam in data.exams)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(exam),
                          selected: _selectedExam == exam,
                          onSelected: (_) {
                            setState(() {
                              _selectedExam = exam;
                              _selectedClass = null;
                            });
                            _reload();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            if (data.classes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: DropdownButtonFormField<String?>(
                  key: const Key('previousResultsClassFilter'),
                  initialValue: currentClassFilter,
                  decoration: InputDecoration(
                    labelText: 'Class',
                    isDense: true,
                    prefixIcon: const Icon(Icons.class_outlined),
                    filled: true,
                    fillColor: semantic.surfaceCard,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('All classes')),
                    for (final cls in data.classes)
                      DropdownMenuItem<String?>(value: cls, child: Text(cls)),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedClass = val);
                    _reload();
                  },
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _reload,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                  children: [
                    Text(
                      'Showing ${filtered.length} archived result(s)',
                      style: TextStyle(color: semantic.muted),
                    ),
                    const SizedBox(height: 8),
                    if (filtered.isEmpty)
                      const EmptyView(message: 'No previous results match this filter.'),
                    for (final item in filtered) _resultCard(item, semantic),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );

    final scaffold = Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('Previous Results')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'archive_results',
        key: const Key('archiveCurrentResultsButton'),
        onPressed: _archiving ? null : _openArchiveDialog,
        icon: const Icon(Icons.inventory_2_outlined),
        label: const Text('Archive current results'),
      ),
      body: body,
    );
    return scaffold;
  }

  Widget _resultCard(ArchivedResultSummary item, AppSemanticColors semantic) {
    final gradeColor = item.grade == 'F' ? semantic.danger : semantic.success;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: semantic.infoSurface,
          foregroundColor: semantic.accent,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(item.rollNo)),
          ),
        ),
        title: Text(item.studentName, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('${item.examName}  •  ${item.className}\n'
            '${item.totalObtained}/${item.totalMax}  •  ${item.percentage.toStringAsFixed(1)}%'),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: gradeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                item.grade,
                style: TextStyle(color: gradeColor, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right),
          ],
        ),
        onTap: () => _openDetail(item),
      ),
    );
  }
}

class _ArchiveClassDialog extends StatefulWidget {
  final List<SchoolClass> classes;
  final String defaultExam;
  const _ArchiveClassDialog({required this.classes, required this.defaultExam});

  @override
  State<_ArchiveClassDialog> createState() => _ArchiveClassDialogState();
}

class _ArchiveClassDialogState extends State<_ArchiveClassDialog> {
  final _formKey = GlobalKey<FormState>();
  late int _classId = widget.classes.first.id;
  late final _examController = TextEditingController(text: widget.defaultExam);

  @override
  void dispose() {
    _examController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Archive class results'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              initialValue: _classId,
              decoration: const InputDecoration(labelText: 'Class'),
              items: [
                for (final c in widget.classes)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _classId = v);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _examController,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Exam name'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Exam name is required' : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(context, (_classId, _examController.text.trim()));
          },
          child: const Text('Archive'),
        ),
      ],
    );
  }
}

class ArchivedResultDetailScreen extends StatefulWidget {
  final int resultId;
  const ArchivedResultDetailScreen({super.key, required this.resultId});

  @override
  State<ArchivedResultDetailScreen> createState() => _ArchivedResultDetailScreenState();
}

class _ArchivedResultDetailScreenState extends State<ArchivedResultDetailScreen> {
  late Future<ArchivedResultDetail> _future;

  @override
  void initState() {
    super.initState();
    _future = dataService.getArchivedResultDetail(widget.resultId);
  }

  void _reload() => setState(() => _future = dataService.getArchivedResultDetail(widget.resultId));

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    const headerStyle = TextStyle(color: Colors.white, fontWeight: FontWeight.bold);
    const tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

    return Scaffold(
      appBar: AppBar(title: const Text('Archived Result Card')),
      body: FutureBuilder<ArchivedResultDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LoadingView(message: 'Loading archived result...');
          }
          if (snapshot.hasError) {
            return ErrorView(error: snapshot.error!, onRetry: _reload);
          }
          final d = snapshot.data!;
          final infoRows = <(String, String)>[
            ('Student Name', d.studentName),
            ('Roll Number', d.rollNo),
            ('Class', d.className),
            if (d.classTeacherName != null) ('Class Teacher', d.classTeacherName!),
            ('Exam', d.examName),
            if (d.archivedAt != null) ('Saved on', formatDay(d.archivedAt!)),
          ];

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${d.examName.toUpperCase()} - RESULT CARD',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 24),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: semantic.surfaceSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: semantic.border),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < infoRows.length; i++) ...[
                            if (i > 0) const SizedBox(height: 6),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: Text(
                                    infoRows[i].$1,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: semantic.muted,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 6,
                                  child: Text(
                                    infoRows[i].$2,
                                    textAlign: TextAlign.end,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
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
                          Expanded(flex: 2, child: Text('Max', style: headerStyle, textAlign: TextAlign.end)),
                          SizedBox(width: 8),
                          Expanded(flex: 3, child: Text('Obtained', style: headerStyle, textAlign: TextAlign.end)),
                        ],
                      ),
                    ),
                    for (var i = 0; i < d.marks.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 6,
                              child: Text(d.marks[i].subjectName,
                                  style: const TextStyle(fontWeight: FontWeight.w500)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: Text('${d.marks[i].maxMarks}',
                                  style: tabular, textAlign: TextAlign.end),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: Text(
                                '${d.marks[i].obtained}',
                                style: tabular.copyWith(fontWeight: FontWeight.bold),
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(height: 24),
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
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 16,
                              runSpacing: 4,
                              children: [
                                Text(
                                  'Total: ${d.totalObtained} / ${d.totalMax}',
                                  style: tabular.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'Percentage: ${d.percentage.toStringAsFixed(1)}%',
                                  style: tabular.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Grade: ${d.grade}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: d.grade == 'F' ? semantic.danger : semantic.success,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (d.remarks != null && d.remarks!.trim().isNotEmpty) ...[
                      const SizedBox(height: 16),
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
                            const Text(
                              'Performance Review',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(color: semantic.accent, width: 3.5),
                                ),
                              ),
                              child: Text(d.remarks!, style: const TextStyle(height: 1.45, fontSize: 14.5)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
