// lib/widgets/exam_chip.dart
// A small "Exam: Pre-Board Exams" pill: which exam the marks on this screen are for.
// The name is the active exam set by the Principal / VP (from the API). An older API
// sends no name: then nothing is shown.

import 'package:flutter/material.dart';

import 'app_theme.dart';

class ExamChip extends StatelessWidget {
  final String? examName;

  const ExamChip(this.examName, {super.key});

  @override
  Widget build(BuildContext context) {
    final name = examName;
    if (name == null) return const SizedBox.shrink();
    return Container(
      key: const Key('examChip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.assignment_outlined, size: 16, color: AppColors.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text('Exam: $name',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
