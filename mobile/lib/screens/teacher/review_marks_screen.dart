// lib/screens/teacher/review_marks_screen.dart
// The last check before a FINAL submit. Nothing is sent from here:
//  - "Go Back & Edit"          -> returns false (back to the marks boxes)
//  - "Confirm & Final Submit"  -> returns true  (the marks screen then submits)
// "Confirm" is disabled while any student has no marks.

import 'package:material_ui/material_ui.dart';

import '../../models/assignment.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/exam_chip.dart';

// Same grade scale as the API (helpers/GradeHelper.cs)
String gradeFor(double percentage) {
  if (percentage >= 80) return 'A+';
  if (percentage >= 70) return 'A';
  if (percentage >= 60) return 'B';
  if (percentage >= 50) return 'C';
  if (percentage >= 40) return 'D';
  return 'F';
}

class ReviewMarksScreen extends StatelessWidget {
  final TeacherAssignment assignment;
  final List<MarkRow> rows;
  final Map<int, int?> marks; // studentId -> marks typed (null = empty)
  final String? examName; // the active exam these marks are for (null = older API)

  const ReviewMarksScreen({
    super.key,
    required this.assignment,
    required this.rows,
    required this.marks,
    this.examName,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final max = assignment.maxMarks;
    final graded = rows.where((r) => marks[r.studentId] != null).length;
    final missing = rows.length - graded;
    final zeros = rows.where((r) => marks[r.studentId] == 0).length;
    final canSubmit = rows.isNotEmpty && missing == 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Review marks before submitting')),
      body: Column(
        children: [
          // Summary
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: semantic.surfaceCard,
              border: Border(bottom: BorderSide(color: semantic.border)),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${assignment.className} • ${assignment.subjectName}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                if (examName != null) ...[
                  const SizedBox(height: 6),
                  ExamChip(examName),
                ],
                const SizedBox(height: 6),
                Text(
                  '$graded of ${rows.length} students graded   •   out of $max',
                  style: TextStyle(
                    color: missing == 0 ? semantic.success : semantic.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (missing > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '$missing student(s) have no marks. Go back and enter all marks to submit.',
                      style: TextStyle(color: semantic.danger),
                    ),
                  ),
                if (zeros > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '$zeros student(s) have 0 marks — please check.',
                      style: TextStyle(color: semantic.warning),
                    ),
                  ),
              ],
            ),
          ),
          // Table header
          Container(
            color: AppColors.primary,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: const Row(
              children: [
                SizedBox(width: 44, child: Text('Roll', style: _header)),
                Expanded(child: Text('Student', style: _header)),
                SizedBox(width: 78, child: Text('Marks', style: _header)),
                SizedBox(width: 64, child: Text('%  Grade', style: _header)),
              ],
            ),
          ),
          // Scrollable list of every student
          Expanded(
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) => _row(rows[i], max, semantic),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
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
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Go Back & Edit', textAlign: TextAlign.center),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: canSubmit ? () => Navigator.pop(context, true) : null,
                  icon: const Icon(Icons.verified_outlined, size: 18),
                  label: const Text('Confirm & Final Submit', textAlign: TextAlign.center),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _header = TextStyle(color: Colors.white, fontWeight: FontWeight.bold);
  static const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

  Widget _row(MarkRow row, int max, AppSemanticColors semantic) {
    final value = marks[row.studentId];
    String? warning;
    Color? warningColor;
    if (value == null) {
      warning = 'Missing marks';
      warningColor = semantic.danger;
    } else if (value == 0) {
      warning = '0 marks — please check';
      warningColor = semantic.warning;
    }
    final percent = value == null || max == 0 ? null : value * 100 / max;

    return Container(
      color: value == null ? semantic.dangerSurface : null,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          SizedBox(width: 44, child: Text(row.rollNo, style: _tabular)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.studentName, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (warning != null)
                  Text(warning, style: TextStyle(color: warningColor, fontSize: 12)),
              ],
            ),
          ),
          SizedBox(
            width: 78,
            child: Text(
              value == null ? '— / $max' : '$value / $max',
              style: _tabular.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              percent == null ? '-' : '${percent.toStringAsFixed(0)}%  ${gradeFor(percent)}',
              style: _tabular,
            ),
          ),
        ],
      ),
    );
  }
}
