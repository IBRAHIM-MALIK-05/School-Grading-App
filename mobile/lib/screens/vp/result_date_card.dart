// lib/screens/vp/result_date_card.dart
// The "Active Exam & Result Date" card at the top of the Principal / VP dashboard.
//
// Active exam: ONE school-wide label (e.g. "Final Term", "Pre-Board Exams") that the marks
// and result cards belong to. The VP picks a preset or types a custom name (max 100) and
// saves it on its own: the Result Date does not change. The marks table has no exam column,
// so renaming the exam relabels the marks and result cards that already exist; if there are
// any, the VP must confirm first.
//
// Result Date: the date (or "Not set yet") and the days left. "Set / Change Result Date"
// opens a calendar; "Clear" removes the date. Teachers get automatic reminders 7 days
// before, daily from 6 to 3 days, and URGENT from 2 days.

import 'package:flutter/material.dart';

import '../../models/app_notification.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';

// The exam names the VP can pick (anything else = "Custom...")
const examPresets = [
  'First Term',
  'Second Term',
  'Final Term',
  'Mid-Term',
  'Assessment Test',
  'Mock Exams',
  'Pre-Board Exams',
  'Test Series 1',
  'Test Series 2',
  'Test Series 3',
  'Test Series 4',
  'Test Series 5',
];
const customExamOption = 'Custom...';
const examNameMaxLength = 100; // the column is VARCHAR(100)

// Why a name cannot be saved (null = fine). The API checks the same rules.
String? examNameProblem(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return 'Enter the exam name.';
  if (trimmed.length > examNameMaxLength) return 'Use at most $examNameMaxLength characters.';
  return null;
}

class ResultDateCard extends StatefulWidget {
  const ResultDateCard({super.key});

  @override
  State<ResultDateCard> createState() => _ResultDateCardState();
}

class _ResultDateCardState extends State<ResultDateCard> {
  ResultDateInfo? _info;
  Object? _loadError;
  bool _loading = true;
  bool _saving = false; // Result Date
  bool _savingExam = false;

  String _selected = 'Final Term'; // a preset or customExamOption
  final _customCtrl = TextEditingController();
  String? _examError; // shown under the selector (validation or a failed save)
  String? _examSaved; // "Saved." line after a successful save

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final info = await dataService.getResultDate();
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
        _resetExamForm(info);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  // Selector = the exam that is saved now
  void _resetExamForm(ResultDateInfo info) {
    final current = info.examName;
    if (current == null || examPresets.contains(current)) {
      _selected = current ?? 'Final Term';
      _customCtrl.text = '';
    } else {
      _selected = customExamOption;
      _customCtrl.text = current;
    }
    _examError = null;
  }

  // The name the selector shows now (trimmed)
  String get _chosenName => _selected == customExamOption ? _customCtrl.text.trim() : _selected;

  bool get _examChanged => _info?.examName != null && _chosenName != _info!.examName;

  // ---------------- Active exam ----------------
  Future<void> _saveExam() async {
    final info = _info!;
    final name = _chosenName;
    final problem = examNameProblem(name);
    if (problem != null) {
      setState(() {
        _examError = problem;
        _examSaved = null;
      });
      return;
    }
    if (info.renameRelabelsExisting) {
      final parts = <String>[
        if (info.marksCount > 0) '${info.marksCount} mark(s) already entered',
        if (info.publishedClassCount > 0) 'the published results of ${info.publishedClassCount} class(es)',
      ];
      final ok = await confirmDialog(
        context,
        title: 'Rename the active exam?',
        message: 'There is one exam name for the whole school. Changing "${info.examName}" to "$name" '
            'relabels ${parts.join(' and ')}, and every result card will show "$name".\n\n'
            'The marks themselves are not changed or copied, and the Result Date stays the same.',
        confirmText: 'Rename exam',
      );
      if (!ok || !mounted) return;
    }

    setState(() {
      _savingExam = true;
      _examError = null;
      _examSaved = null;
    });
    try {
      final saved = await dataService.setExamName(name);
      if (!mounted) return;
      setState(() {
        _info = saved;
        _resetExamForm(saved);
        _examSaved = 'Saved. The active exam is now "${saved.examName ?? name}".';
      });
      showMessage(context, 'Active exam set to "${saved.examName ?? name}". The Result Date did not change.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _examError = 'Not saved: ${errorText(e)}');
      showMessage(context, 'Exam name not saved: ${errorText(e)}', isError: true);
    } finally {
      if (mounted) setState(() => _savingExam = false);
    }
  }

  // ---------------- Result Date ----------------
  Future<void> _save(DateTime? day) async {
    setState(() => _saving = true);
    try {
      final info = await dataService.setResultDate(day);
      if (!mounted) return;
      final keepTyping = _examChanged; // do not throw away an exam name the VP is still choosing
      setState(() {
        _info = info;
        if (!keepTyping) _resetExamForm(info);
      });
      showMessage(
          context,
          day == null
              ? 'Result Date cleared.'
              : 'Result Date set to ${formatDay(day)} (${daysLeftText(info.daysRemaining)}).');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pick(ResultDateInfo info) async {
    final today = info.today; // the school's "today" from the server
    final current = info.resultDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: (current != null && !current.isBefore(today)) ? current : today.add(const Duration(days: 7)),
      firstDate: today, // a past date is not allowed
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Pick the Result Date',
      confirmText: 'Set date',
    );
    if (picked != null) await _save(picked);
  }

  Future<void> _clear() async {
    final ok = await confirmDialog(
      context,
      title: 'Clear the Result Date?',
      message: 'Teachers will stop getting automatic Result Date reminders until a new date is set.',
      confirmText: 'Clear',
      isDanger: true,
    );
    if (ok) await _save(null);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Card(
          child: Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())));
    }
    if (_loadError != null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.error_outline, color: AppColors.danger),
          title: const Text('Active exam & Result Date could not be loaded'),
          subtitle: Text(errorText(_loadError!)),
          trailing: IconButton(tooltip: 'Retry', icon: const Icon(Icons.refresh), onPressed: _load),
        ),
      );
    }
    final info = _info!;
    final days = info.daysRemaining;
    final urgent = days != null && days >= 0 && days <= 2;
    final color = urgent ? AppColors.danger : AppColors.primary;

    return Card(
      elevation: 3,
      // false: the exam list, field and buttons stay separate for screen readers
      // (otherwise the whole card is announced as one button)
      semanticContainer: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event, color: color),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Active Exam & Result Date',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                if (info.isSet)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(daysLeftText(days), style: TextStyle(color: color, fontWeight: FontWeight.bold)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _examSection(info),
            const Divider(height: 28),
            const Text('Result Date', style: TextStyle(fontSize: 13, color: AppColors.muted)),
            const SizedBox(height: 2),
            Text(info.isSet ? formatDay(info.resultDate!) : 'Not set yet',
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.bold, color: info.isSet ? color : AppColors.muted)),
            const SizedBox(height: 4),
            Text(
              info.isSet
                  ? 'Teachers with pending marks get reminders 7 days before, '
                      'every day from 6 days, and an URGENT alert from 2 days before.'
                  : 'Set the day results are announced. Teachers with pending marks '
                      'will then get automatic reminders.',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : () => _pick(info),
                    icon: const Icon(Icons.edit_calendar, size: 18),
                    label: const Text('Set / Change Result Date'),
                  ),
                ),
                if (info.isSet) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _saving ? null : _clear,
                    style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                    child: const Text('Clear'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _examSection(ResultDateInfo info) {
    // An older API (during a deployment) has no exam name yet: show the date part only
    if (info.examName == null) {
      return const Text('Active exam: not available from the server yet.',
          style: TextStyle(fontSize: 13, color: AppColors.muted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Active exam', style: TextStyle(fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 2),
        Text(info.examName!,
            key: const Key('activeExamName'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.primary)),
        const SizedBox(height: 4),
        const Text(
          'One exam name for the whole school. Changing it relabels the marks and result cards '
          'that already exist; the Result Date stays the same.',
          style: TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        const SizedBox(height: 10),
        InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Exam',
            border: OutlineInputBorder(),
            isDense: true,
            contentPadding: EdgeInsets.fromLTRB(12, 4, 8, 4),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const Key('examDropdown'),
              value: _selected,
              isExpanded: true,
              items: [
                for (final name in [...examPresets, customExamOption])
                  DropdownMenuItem(value: name, child: Text(name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _savingExam
                  ? null
                  : (value) => setState(() {
                        _selected = value!;
                        _examError = null;
                        _examSaved = null;
                      }),
            ),
          ),
        ),
        if (_selected == customExamOption) ...[
          const SizedBox(height: 10),
          TextField(
            key: const Key('customExamField'),
            controller: _customCtrl,
            maxLength: examNameMaxLength,
            enabled: !_savingExam,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Custom exam name',
              hintText: 'e.g. Winter Assessment',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (_) => setState(() {
              _examError = null;
              _examSaved = null;
            }),
            onSubmitted: (_) => _examChanged && !_savingExam ? _saveExam() : null,
          ),
        ],
        if (_examError != null) ...[
          const SizedBox(height: 6),
          Text(_examError!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
        ],
        if (_examSaved != null) ...[
          const SizedBox(height: 6),
          Text(_examSaved!, style: const TextStyle(color: AppColors.success, fontSize: 13)),
        ],
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('saveExamButton'),
            onPressed: _savingExam || !_examChanged ? null : _saveExam,
            icon: _savingExam
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_outlined, size: 18),
            label: const Text('Save exam name'),
          ),
        ),
      ],
    );
  }
}
