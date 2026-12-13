// lib/screens/admin/previous_results_screen.dart
// Admin Panel > Previous Results: view permanently saved exam results (such as Assessment 1
// and every result automatically saved when a class publishes).

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../models/app_notification.dart' show formatDay;
import '../../models/archived_result.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';

const List<String> _monthFullNames = [
  '',
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _monthShortNames = [
  '',
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatMonthYear(ArchivedResultSummary item) {
  final year = item.archivedYear > 0 ? item.archivedYear : (item.archivedAt?.year ?? 0);
  final month = item.archivedMonth > 0 ? item.archivedMonth : (item.archivedAt?.month ?? 0);
  if (year > 0 && month >= 1 && month <= 12) {
    return '${_monthShortNames[month]} $year';
  }
  return '';
}

class PreviousResultsTab extends StatefulWidget {
  final ValueListenable<int>? refreshTick;
  final bool embedded;
  final DateTime? currentDate;

  const PreviousResultsTab({
    super.key,
    this.refreshTick,
    this.embedded = true,
    this.currentDate,
  });

  @override
  State<PreviousResultsTab> createState() => _PreviousResultsTabState();
}

class _PreviousResultsTabState extends State<PreviousResultsTab>
    with AutomaticKeepAliveClientMixin {
  late Future<ArchivedResultsResponse> _future;
  int? _selectedYear;
  int? _selectedMonth;
  String? _selectedExam;
  String? _selectedClass;
  final _searchController = TextEditingController();
  String _query = '';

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
    _searchController.dispose();
    super.dispose();
  }

  void _onRefreshTick() {
    if (mounted) _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _future = dataService.getArchivedResults(
        year: _selectedYear,
        month: _selectedMonth,
        examName: _selectedExam,
        className: _selectedClass,
      );
    });
    try {
      await _future;
    } catch (_) {}
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _selectedYear = null;
      _selectedMonth = null;
      _selectedExam = null;
      _selectedClass = null;
      _query = '';
    });
    _reload();
  }

  Future<void> _openDetail(ArchivedResultSummary item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ArchivedResultDetailScreen(resultId: item.id)),
    );
  }

  bool _matches(ArchivedResultSummary r) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final monthYear = _formatMonthYear(r).toLowerCase();
    return r.studentName.toLowerCase().contains(q) ||
        r.rollNo.toLowerCase().contains(q) ||
        r.className.toLowerCase().contains(q) ||
        r.examName.toLowerCase().contains(q) ||
        monthYear.contains(q);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final semantic = AppSemanticColors.of(context);
    final now = widget.currentDate ?? DateTime.now();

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

        // Only past + current years are ever shown; future years are strictly excluded.
        final allowedYears = <int>{now.year, ...data.years}
            .where((y) => y <= now.year)
            .toList()
          ..sort((a, b) => b.compareTo(a));
        final currentYearFilter =
            (_selectedYear != null && allowedYears.contains(_selectedYear)) ? _selectedYear : null;

        // When current year is selected, exclude future months (> now.month).
        final maxAllowedMonth = (currentYearFilter == now.year) ? now.month : 12;
        final allowedMonths = [for (var m = 1; m <= maxAllowedMonth; m++) m];
        final currentMonthFilter =
            (_selectedMonth != null && allowedMonths.contains(_selectedMonth)) ? _selectedMonth : null;

        final currentExamFilter =
            (_selectedExam != null && data.exams.contains(_selectedExam)) ? _selectedExam : null;

        final currentClassFilter =
            (_selectedClass != null && data.classes.contains(_selectedClass)) ? _selectedClass : null;

        final hasActiveFilter = currentYearFilter != null ||
            currentMonthFilter != null ||
            currentExamFilter != null ||
            currentClassFilter != null ||
            _query.trim().isNotEmpty;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: TextField(
                key: const Key('previousResultsSearchBox'),
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Search student, roll number, exam, or class',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  filled: true,
                  fillColor: semantic.surfaceCard,
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 460;
                  InputDecoration filterDecoration(IconData icon) => InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        prefixIcon: compact ? null : Icon(icon, size: 18),
                        prefixIconConstraints:
                            compact ? null : const BoxConstraints(minWidth: 36, minHeight: 36),
                        filled: true,
                        fillColor: semantic.surfaceCard,
                      );
                  Widget labeledFilter(String label, Widget child) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 2, bottom: 4),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: semantic.muted,
                              ),
                            ),
                          ),
                          child,
                        ],
                      );

                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: labeledFilter(
                              'Year',
                              KeyedSubtree(
                                key: const Key('previousResultsYearFilter'),
                                child: DropdownButtonFormField<int?>(
                                  key: ValueKey('yr_$currentYearFilter'),
                                  initialValue: currentYearFilter,
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: filterDecoration(Icons.calendar_today_outlined),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('All years', overflow: TextOverflow.ellipsis),
                                    ),
                                    for (final y in allowedYears)
                                      DropdownMenuItem<int?>(
                                        value: y,
                                        child: Text('$y', overflow: TextOverflow.ellipsis),
                                      ),
                                  ],
                                  onChanged: (val) {
                                    setState(() {
                                      _selectedYear = val;
                                      if (val == now.year &&
                                          _selectedMonth != null &&
                                          _selectedMonth! > now.month) {
                                        _selectedMonth = null;
                                      }
                                      _selectedExam = null;
                                      _selectedClass = null;
                                    });
                                    _reload();
                                  },
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: labeledFilter(
                              'Month',
                              KeyedSubtree(
                                key: const Key('previousResultsMonthFilter'),
                                child: DropdownButtonFormField<int?>(
                                  key: ValueKey('mo_${currentYearFilter}_$currentMonthFilter'),
                                  initialValue: currentMonthFilter,
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: filterDecoration(Icons.date_range_outlined),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('All months', overflow: TextOverflow.ellipsis),
                                    ),
                                    for (final m in allowedMonths)
                                      DropdownMenuItem<int?>(
                                        value: m,
                                        child:
                                            Text(_monthFullNames[m], overflow: TextOverflow.ellipsis),
                                      ),
                                  ],
                                  onChanged: (val) {
                                    setState(() {
                                      _selectedMonth = val;
                                      _selectedExam = null;
                                      _selectedClass = null;
                                    });
                                    _reload();
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: labeledFilter(
                              'Exam',
                              KeyedSubtree(
                                key: const Key('previousResultsExamFilter'),
                                child: DropdownButtonFormField<String?>(
                                  key: ValueKey(
                                      'ex_${currentYearFilter}_${currentMonthFilter}_$currentExamFilter'),
                                  initialValue: currentExamFilter,
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: filterDecoration(Icons.assignment_outlined),
                                  items: [
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All exams', overflow: TextOverflow.ellipsis),
                                    ),
                                    for (final exam in data.exams)
                                      DropdownMenuItem<String?>(
                                        value: exam,
                                        child: Text(exam, overflow: TextOverflow.ellipsis),
                                      ),
                                  ],
                                  onChanged: (val) {
                                    setState(() {
                                      _selectedExam = val;
                                      _selectedClass = null;
                                    });
                                    _reload();
                                  },
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: labeledFilter(
                              'Class',
                              KeyedSubtree(
                                key: const Key('previousResultsClassFilter'),
                                child: DropdownButtonFormField<String?>(
                                  key: ValueKey('cls_${currentExamFilter}_$currentClassFilter'),
                                  initialValue: currentClassFilter,
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: filterDecoration(Icons.class_outlined),
                                  items: [
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All classes', overflow: TextOverflow.ellipsis),
                                    ),
                                    for (final cls in data.classes)
                                      DropdownMenuItem<String?>(
                                        value: cls,
                                        child: Text(cls, overflow: TextOverflow.ellipsis),
                                      ),
                                  ],
                                  onChanged: (val) {
                                    setState(() => _selectedClass = val);
                                    _reload();
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _reload,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Showing ${filtered.length} saved result(s)',
                            style: TextStyle(color: semantic.muted),
                          ),
                          if (hasActiveFilter)
                            TextButton.icon(
                              key: const Key('previousResultsClearFilters'),
                              onPressed: _clearFilters,
                              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                              label: const Text('Clear filters'),
                            ),
                        ],
                      ),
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

    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('Previous Results')),
      body: body,
    );
  }

  Widget _resultCard(ArchivedResultSummary item, AppSemanticColors semantic) {
    final gradeColor = item.grade == 'F' ? semantic.danger : semantic.success;
    final monthYear = _formatMonthYear(item);
    final headerMeta = monthYear.isEmpty
        ? '${item.examName}  •  ${item.className}'
        : '$monthYear  •  ${item.examName}  •  ${item.className}';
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
        subtitle: Text('$headerMeta\n'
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
      appBar: AppBar(title: const Text('Previous Result Card')),
      body: FutureBuilder<ArchivedResultDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LoadingView(message: 'Loading result...');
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
