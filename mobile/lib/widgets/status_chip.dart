// lib/widgets/status_chip.dart
// Coloured little labels: the subject teacher's 5 marks states
// (Not started / Unsaved changes / Saved draft / Final submitted / Published),
// and Pending / Ready to publish / Published for a whole class.
// Every label has its own word AND icon, so it does not rely on colour alone,
// and the words are short (max "Unsaved changes") so they fit on a 320 px wide phone.

import 'package:material_ui/material_ui.dart';

import '../models/submission_state.dart';
import 'app_theme.dart';

class StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const StatusChip({super.key, required this.label, required this.color, this.icon});

  // For one subject of one class, as the SUBJECT TEACHER sees it
  factory StatusChip.marks(MarksStatus status) {
    switch (status) {
      case MarksStatus.notStarted:
        return const StatusChip(
            label: 'Not started', color: AppColors.danger, icon: Icons.radio_button_unchecked);
      case MarksStatus.unsaved:
        return const StatusChip(
            label: 'Unsaved changes', color: AppColors.unsaved, icon: Icons.edit_note);
      case MarksStatus.savedDraft:
        return const StatusChip(
            label: 'Saved draft', color: AppColors.warning, icon: Icons.save_outlined);
      case MarksStatus.finalSubmitted:
        return const StatusChip(
            label: 'Final submitted', color: AppColors.success, icon: Icons.verified_outlined);
      case MarksStatus.published:
        return const StatusChip(label: 'Published', color: AppColors.primary, icon: Icons.lock);
    }
  }

  // The same subject as the CLASS TEACHER sees it: simply Submitted or Pending
  factory StatusChip.classTeacherView(SubmissionState state) {
    if (state == SubmissionState.submitted) {
      return const StatusChip(
          label: 'Submitted', color: AppColors.success, icon: Icons.check_circle);
    }
    return StatusChip(
        label: 'Pending',
        color: state == SubmissionState.notUploaded ? AppColors.danger : AppColors.warning,
        icon: Icons.hourglass_bottom);
  }

  // One student's result card: Ready or Waiting
  factory StatusChip.cardReady(bool isReady) => isReady
      ? const StatusChip(label: 'Ready', color: AppColors.success, icon: Icons.check_circle)
      : const StatusChip(label: 'Waiting', color: AppColors.warning, icon: Icons.schedule);

  // For a whole class: "Published", "Ready to publish", "Pending"
  factory StatusChip.classStatus(String statusLabel) {
    switch (statusLabel) {
      case 'Published':
        return const StatusChip(label: 'Published', color: AppColors.success, icon: Icons.lock);
      case 'Ready to publish':
        return const StatusChip(
            label: 'Ready to publish', color: AppColors.primary, icon: Icons.task_alt);
      default:
        return const StatusChip(label: 'Pending', color: AppColors.warning, icon: Icons.hourglass_bottom);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final resolved = semantic.resolveStatus(color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: resolved.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: resolved.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: resolved),
            const SizedBox(width: 4),
          ],
          // Flexible: with large accessibility text in a tight row the words wrap instead of overflowing
          Flexible(
            child: Text(label,
                style: TextStyle(
                    color: resolved, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
