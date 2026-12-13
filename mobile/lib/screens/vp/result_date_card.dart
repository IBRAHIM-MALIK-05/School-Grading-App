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

import 'package:material_ui/material_ui.dart';

import '../../models/app_notification.dart';
import '../../services/app_exception.dart';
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
  String? _dateNote; // what happened to the last Result Date change, when it was not a plain success
  bool _dateNoteIsError = true;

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
  // The rename sends the exam name this screen shows (expectedExamName). If another VP session
  // (e.g. a second tab) renamed the exam meanwhile, the API changes nothing and answers 409
  // "examChanged": the current exam is loaded and the VP must confirm the change against it.
  Future<void> _saveExam() async {
    final name = _chosenName;
    final problem = examNameProblem(name);
    if (problem != null) {
      setState(() {
        _examError = problem;
        _examSaved = null;
      });
      return;
    }
    var info = _info!;
    if (info.renameRelabelsExisting && !await _confirmRename(info, name)) return;

    setState(() {
      _savingExam = true;
      _examError = null;
      _examSaved = null;
    });
    try {
      while (true) {
        try {
          final saved = await dataService.setExamName(name, expectedExamName: info.examName!);
          if (!mounted) return;
          setState(() {
            _info = saved;
            _resetExamForm(saved);
            _examSaved = 'Saved. The active exam is now "${saved.examName ?? name}".';
          });
          showMessage(context, 'Active exam set to "${saved.examName ?? name}". The Result Date did not change.');
          return;
        } on ExamChangedException catch (changed) {
          // Renamed in another session: load the current settings (the selector keeps the VP's choice)
          final fresh = await dataService.getResultDate();
          if (!mounted) return;
          setState(() {
            _info = fresh;
            _savingExam = false; // nothing is being saved while the VP decides
          });
          final current = fresh.examName ?? changed.currentExamName;
          if (current == name) {
            setState(() {
              _resetExamForm(fresh);
              _examSaved = 'The active exam is already "$current" (it was set in another session).';
            });
            return;
          }
          final ok = await _confirmRename(fresh, name, changedFrom: info.examName);
          if (!mounted) return;
          if (!ok) {
            setState(() => _examError =
                'Not renamed. The active exam is now "$current" (changed in another session).');
            return;
          }
          info = fresh; // try again against the current name
          setState(() => _savingExam = true);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _examError = 'Not saved: ${errorText(e)}');
      showMessage(context, 'Exam name not saved: ${errorText(e)}', isError: true);
    } finally {
      if (mounted) setState(() => _savingExam = false);
    }
  }

  // "Rename the active exam?" (it relabels what exists). changedFrom = the name the VP saw before
  // another session renamed it: then the dialog says so and always asks, even with no marks yet.
  Future<bool> _confirmRename(ResultDateInfo info, String name, {String? changedFrom}) {
    final parts = <String>[
      if (info.marksCount > 0) '${info.marksCount} mark(s) already entered',
      if (info.publishedClassCount > 0) 'the published results of ${info.publishedClassCount} class(es)',
    ];
    final relabels = parts.isEmpty ? 'means ' : 'relabels ${parts.join(' and ')}, and ';
    final changed = changedFrom == null
        ? ''
        : 'While you were choosing, the active exam was changed from "$changedFrom" to '
            '"${info.examName}" in another session. Nothing was renamed yet.\n\n';
    return confirmDialog(
      context,
      title: changedFrom == null ? 'Rename the active exam?' : 'The active exam was changed',
      message: '${changed}There is one exam name for the whole school. Changing "${info.examName}" to "$name" '
          '${relabels}every result card will show "$name".\n\n'
          'The marks themselves are not changed or copied, and the Result Date stays the same.',
      confirmText: changedFrom == null ? 'Rename exam' : 'Rename "${info.examName}" to "$name"',
    );
  }

  // ---------------- Result Date ----------------
  // The save sends the date this screen shows (expectedResultDate; null = not set). If another VP
  // session changed it meanwhile, the API saves nothing and answers 409 "resultDateChanged": the
  // current date is loaded and shown, and the VP must confirm the change against it (Cancel keeps
  // the server's date). Only success says "saved"; any error says it was not saved.
  Future<void> _save(DateTime? day) async {
    var info = _info!;
    setState(() {
      _saving = true;
      _dateNote = null;
    });
    try {
      while (true) {
        try {
          final saved = await dataService.setResultDate(day, expectedResultDate: info.resultDate);
          if (!mounted) return;
          _showSettings(saved);
          showMessage(
              context,
              day == null
                  ? 'Result Date cleared.'
                  : 'Result Date set to ${formatDay(day)} (${daysLeftText(saved.daysRemaining)}).');
          return;
        } on ResultDateChangedException {
          // Changed in another session: load and show the current settings first
          final fresh = await dataService.getResultDate();
          if (!mounted) return;
          _showSettings(fresh);
          setState(() => _saving = false); // nothing is being saved while the VP decides
          final current = fresh.resultDate;
          if (_sameDay(current, day)) {
            setState(() {
              _dateNote = 'The Result Date is already ${_dayText(current)} (set in another session).';
              _dateNoteIsError = false;
            });
            return;
          }
          final ok = await confirmDialog(
            context,
            title: 'The Result Date was changed',
            message: 'While you were choosing, the Result Date was changed from ${_dayText(info.resultDate)} '
                'to ${_dayText(current)} in another session. Nothing was saved yet.\n\n'
                '${day == null ? 'Clear the Result Date (now ${_dayText(current)})?' : 'Change it from ${_dayText(current)} to ${formatDay(day)}?'}',
            confirmText: day == null ? 'Clear the Result Date' : 'Set ${formatDay(day)}',
          );
          if (!mounted) return;
          if (!ok) {
            setState(() {
              _dateNote = 'Not saved. The Result Date is ${_dayText(current)} (changed in another session).';
              _dateNoteIsError = true;
            });
            return;
          }
          info = fresh; // try again against the current date
          setState(() => _saving = true);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _dateNote = 'Not saved: ${errorText(e)}';
        _dateNoteIsError = true;
      });
      showMessage(context, 'Result Date not saved: ${errorText(e)}', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // New settings from the server; an exam name the VP is still choosing is kept
  void _showSettings(ResultDateInfo info) {
    final keepTyping = _examChanged;
    setState(() {
      _info = info;
      if (!keepTyping) _resetExamForm(info);
    });
  }

  static bool _sameDay(DateTime? a, DateTime? b) =>
      a == null || b == null ? a == b : a.year == b.year && a.month == b.month && a.day == b.day;

  static String _dayText(DateTime? day) => day == null ? 'not set' : formatDay(day);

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
    final semantic = AppSemanticColors.of(context);
    if (_loading) {
      return const Card(
          child: Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())));
    }
    if (_loadError != null) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.error_outline, color: semantic.danger),
          title: const Text('Active exam & Result Date could not be loaded'),
          subtitle: Text(errorText(_loadError!)),
          trailing: IconButton(tooltip: 'Retry', icon: const Icon(Icons.refresh), onPressed: _load),
        ),
      );
    }
    final info = _info!;
    final days = info.daysRemaining;
    final urgent = days != null && days >= 0 && days <= 2;
    final color = urgent ? semantic.danger : semantic.accent;

    return Card(
      // false: the exam list, field and buttons stay separate for screen readers
      // (otherwise the whole card is announced as one button)
      semanticContainer: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: urgent ? color.withValues(alpha: 0.55) : semantic.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final badge = !info.isSet
                    ? null
                    : Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          daysLeftText(days),
                          style: TextStyle(color: color, fontWeight: FontWeight.bold),
                        ),
                      );
                if (badge != null && constraints.maxWidth < 295) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.event, color: color),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Active Exam & Result Date',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      badge,
                    ],
                  );
                }
                return Row(
                  children: [
                    Icon(Icons.event, color: color),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Active Exam & Result Date',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    ?badge,
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            _examSection(info, semantic),
            const Divider(height: 28),
            Text('Result Date', style: TextStyle(fontSize: 13, color: semantic.muted)),
            const SizedBox(height: 2),
            Text(info.isSet ? formatDay(info.resultDate!) : 'Not set yet',
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.bold, color: info.isSet ? color : semantic.muted)),
            const SizedBox(height: 4),
            Text(
              info.isSet
                  ? 'Teachers with pending marks get a 1-week heads-up and urgent reminders in the last 2 days.'
                  : 'Set the announcement day for 1-week and urgent pending-marks reminders.',
              style: TextStyle(fontSize: 13, color: semantic.muted),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final setButton = FilledButton.icon(
                  onPressed: _saving ? null : () => _pick(info),
                  icon: const Icon(Icons.edit_calendar, size: 18),
                  label: const Text('Set / Change Result Date'),
                );
                final clearButton = TextButton(
                  onPressed: _saving ? null : _clear,
                  style: TextButton.styleFrom(foregroundColor: semantic.danger),
                  child: const Text('Clear'),
                );
                if (info.isSet && constraints.maxWidth < 295) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      setButton,
                      Align(alignment: Alignment.centerRight, child: clearButton),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: setButton),
                    if (info.isSet) ...[
                      const SizedBox(width: 8),
                      clearButton,
                    ],
                  ],
                );
              },
            ),
            if (_dateNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_dateNote!,
                    key: const Key('resultDateNote'),
                    style: TextStyle(color: _dateNoteIsError ? semantic.danger : semantic.muted, fontSize: 13)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _examSection(ResultDateInfo info, AppSemanticColors semantic) {
    // An older API (during a deployment) has no exam name yet: show the date part only
    if (info.examName == null) {
      return Text('Active exam: not available from the server yet.',
          style: TextStyle(fontSize: 13, color: semantic.muted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Active exam', style: TextStyle(fontSize: 13, color: semantic.muted)),
        const SizedBox(height: 2),
        Text(info.examName!,
            key: const Key('activeExamName'),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: semantic.accent)),
        const SizedBox(height: 4),
        Text(
          'Applies to all marks and result cards; changing it keeps marks and the Result Date.',
          style: TextStyle(fontSize: 13, color: semantic.muted),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 4),
          child: Text(
            'Exam',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: semantic.muted,
            ),
          ),
        ),
        InputDecorator(
          decoration: const InputDecoration(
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
          Text(_examError!, style: TextStyle(color: semantic.danger, fontSize: 13)),
        ],
        if (_examSaved != null) ...[
          const SizedBox(height: 6),
          Text(_examSaved!, style: TextStyle(color: semantic.success, fontSize: 13)),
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
