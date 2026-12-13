// lib/widgets/exam_chip.dart
// A small "Exam: Pre-Board Exams" pill: which exam the marks on this screen are for.
// The name is the active exam set by the Principal / VP (from the API). An older API
// sends no name: then nothing is shown. A long custom name (up to 100 characters) wraps
// onto more lines instead of being cut off, so it can always be read in full.

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

class ExamChip extends StatelessWidget {
  final String? examName;

  const ExamChip(this.examName, {super.key});

  @override
  Widget build(BuildContext context) {
    final name = examName;
    if (name == null) return const SizedBox.shrink();
    final accent = AppSemanticColors.of(context).accent;
    return Container(
      key: const Key('examChip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.assignment_outlined, size: 16, color: accent),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text('Exam: $name',
                softWrap: true,
                style: TextStyle(color: accent, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
