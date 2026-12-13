// lib/widgets/notification_bell.dart
//  - NotificationBell : the bell in a Teacher's AppBar with a red unread-count badge
//  - ResultDateBanner : "Pre-Board Exams • Result Date: Sat 28 Nov 2026 - 2 days left" on the
//                       Teacher home screen (green "all your marks are submitted" once nothing
//                       is pending). Without a Result Date it still shows the active exam.
// Both redraw by themselves whenever notificationCenter gets new data (every 30 seconds).

import 'package:material_ui/material_ui.dart';

import '../models/app_notification.dart';
import '../screens/teacher/notifications_screen.dart';
import '../services/notification_center.dart';
import 'app_theme.dart';

class NotificationBell extends StatelessWidget {
  // Called after the Notifications screen closes (the teacher home reloads its subjects:
  // a reminder may have opened a marks screen, or the teacher pressed "My subjects")
  final VoidCallback? onReturn;

  const NotificationBell({super.key, this.onReturn});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: notificationCenter,
      builder: (context, _) {
        final count = notificationCenter.unreadCount;
        return IconButton(
          tooltip: 'Notifications',
          onPressed: () async {
            await Navigator.push(
                context, MaterialPageRoute(builder: (_) => const NotificationsScreen()));
            notificationCenter.refresh();
            onReturn?.call();
          },
          icon: Badge(
            isLabelVisible: count > 0,
            backgroundColor: AppColors.danger,
            label: Text(count > 99 ? '99+' : '$count'),
            child: Icon(count > 0 ? Icons.notifications_active : Icons.notifications_outlined),
          ),
        );
      },
    );
  }
}

class ResultDateBanner extends StatelessWidget {
  // true = every subject of this teacher is submitted -> calm green banner
  final bool allSubmitted;

  const ResultDateBanner({super.key, required this.allSubmitted});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: notificationCenter,
      builder: (context, _) {
        final inbox = notificationCenter.inbox;
        final date = inbox.resultDate;
        final days = inbox.daysRemaining;
        final exam = inbox.examName;
        final semantic = AppSemanticColors.of(context);
        if (date == null || days == null || days < 0) {
          // No (upcoming) Result Date: still say which exam the marks are for.
          // An older API sends no exam name: then nothing is shown, as before.
          if (exam == null) return const SizedBox.shrink();
          return Card(
            key: const Key('activeExamBanner'),
            child: ListTile(
              leading: Icon(Icons.assignment_outlined, color: semantic.accent),
              title: Text('Active exam: $exam',
                  style: TextStyle(fontWeight: FontWeight.bold, color: semantic.accent)),
              subtitle: Text(date == null
                  ? 'Result Date not set yet.'
                  : 'Result Date: ${formatDay(date)} (passed)'),
            ),
          );
        }

        final urgent = days <= 2 && !allSubmitted;
        final color = allSubmitted
            ? semantic.success
            : (urgent ? semantic.danger : semantic.accent);
        final IconData icon = allSubmitted
            ? Icons.check_circle
            : (urgent ? Icons.warning_amber_rounded : Icons.event);
        return Card(
          color: allSubmitted
              ? semantic.successSurface
              : (urgent ? semantic.dangerSurface : null),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: color.withValues(alpha: 0.45)),
          ),
          child: ListTile(
            leading: Icon(icon, color: color),
            // "Pre-Board Exams • Result Date: Sat 28 Nov 2026" (an older API: just the date)
            title: Text(examAndResultDateText(inbox.examName, date),
                style: TextStyle(fontWeight: FontWeight.bold, color: color)),
            subtitle: Text(resultDateBannerText(days, allSubmitted: allSubmitted)),
          ),
        );
      },
    );
  }
}
