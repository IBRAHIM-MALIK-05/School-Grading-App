// lib/widgets/notification_bell.dart
//  - NotificationBell : the bell in a Teacher's AppBar with a red unread-count badge
//  - ResultDateBanner : "Result Date: Sat 28 Nov 2026 - 2 days left" on the Teacher home screen
//                       (green "all your marks are submitted" once nothing is pending)
// Both redraw by themselves whenever notificationCenter gets new data (every 30 seconds).

import 'package:flutter/material.dart';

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
        if (date == null || days == null || days < 0) return const SizedBox.shrink();

        final urgent = days <= 2 && !allSubmitted;
        final color = allSubmitted
            ? AppColors.success
            : (urgent ? AppColors.danger : AppColors.primary);
        final IconData icon = allSubmitted
            ? Icons.check_circle
            : (urgent ? Icons.warning_amber_rounded : Icons.event);
        return Card(
          color: allSubmitted
              ? const Color(0xFFE8F5E9)
              : (urgent ? const Color(0xFFFFEBEE) : null),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: color.withValues(alpha: 0.5)),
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
