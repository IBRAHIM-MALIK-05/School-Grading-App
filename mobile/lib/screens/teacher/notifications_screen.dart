// lib/screens/teacher/notifications_screen.dart
// The Teacher's Notifications: unread first, then earlier ones.
//  - URGENT (2 days or less before the Result Date): red card
//  - Class Teacher reminders: "From Class Teacher" badge + "Open marks" (that subject's
//    marks screen, only if the subject + class is still assigned to this teacher)
//  - Result Date reminders: "My subjects" (back to the teacher home with all subjects)
//  - "Mark as read" button (or tap the card), "Mark all read" in the AppBar.
//    A card turns "Read" only when the server confirms it; if not, a red message says why.
//    Opening a reminder also marks it as read.
//  - "Enable Browser Alerts": asks for pop-up permission only after a real click (web safe)

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/app_notification.dart';
import '../../models/assignment.dart';
import '../../services/current_service.dart';
import '../../services/local_alerts.dart';
import '../../services/notification_center.dart';
import '../../services/push_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../shared/class_tracker_screen.dart';
import 'marks_entry.dart';

class NotificationsScreen extends StatefulWidget {
  final int? highlightNotificationId;
  const NotificationsScreen({super.key, this.highlightNotificationId});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _enabling = false;
  int? _opening; // id of the reminder whose marks screen is being opened

  @override
  void initState() {
    super.initState();
    notificationCenter.refresh(); // fresh list as soon as the screen opens
  }

  Future<void> _markAllRead() async {
    try {
      await notificationCenter.markAllRead();
      if (mounted) showMessage(context, 'All notifications marked as read.');
    } catch (e) {
      if (mounted) showMessage(context, 'Not marked as read. ${errorText(e)}', isError: true);
    }
  }

  Future<void> _open(AppNotification n) async {
    try {
      await notificationCenter.markRead(n);
    } catch (e) {
      if (mounted) showMessage(context, 'Not marked as read. ${errorText(e)}', isError: true);
    }
  }

  // "Open marks" / "My subjects"
  Future<void> _goTo(AppNotification n) async {
    // Opening a reminder counts as reading it (a failure here must not block the way there;
    // the card and the bell then simply stay unread)
    notificationCenter.markRead(n).catchError((_) {});

    if (n.target == NotificationTarget.mySubjects) {
      // The teacher home (first screen after login) is the list of all my subjects
      Navigator.popUntil(context, (route) => route.isFirst);
      return;
    }

    if (n.target == NotificationTarget.myClass) {
      final classId = dataService.currentUser?.classTeacherOfClassId;
      if (classId == null) {
        Navigator.popUntil(context, (route) => route.isFirst);
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ClassTrackerScreen(classId: classId, isClassTeacher: true)),
      );
      notificationCenter.refresh();
      return;
    }

    setState(() => _opening = n.id);
    try {
      // Only MY subjects: the Admin may have given this subject + class to another teacher
      // (the API would refuse it too, with 403)
      final mine = await dataService.getMyAssignments();
      if (!mounted) return;
      final assignment = assignmentById(mine, n.assignmentId);
      if (assignment == null) {
        showMessage(context,
            'This subject and class are no longer assigned to you, so their marks cannot be opened.',
            isError: true);
        return;
      }
      setState(() => _opening = null);
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => MarksEntryScreen(assignmentId: assignment.id)));
      notificationCenter.refresh();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Future<void> _enableAlerts() async {
    setState(() => _enabling = true);
    final on = await LocalAlerts.instance.enable();
    if (on) {
      await pushService.requestPermissionAndSync();
    }
    if (!mounted) return;
    setState(() => _enabling = false);
    showMessage(
      context,
      on
          ? 'Pop-up alerts are on. New notifications will pop up even in another tab.'
          : 'Pop-up alerts were not allowed. The bell in the app still shows every notification.',
      isError: !on,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: notificationCenter,
      builder: (context, _) {
        final inbox = notificationCenter.inbox;
        final unread = inbox.items.where((n) => !n.isRead).toList();
        final earlier = inbox.items.where((n) => n.isRead).toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('Notifications'),
            actions: [
              TextButton.icon(
                onPressed: inbox.unreadCount > 0 ? _markAllRead : null,
                style: TextButton.styleFrom(
                    foregroundColor: Colors.white, disabledForegroundColor: Colors.white38),
                icon: const Icon(Icons.done_all, size: 18),
                label: const Text('Mark all read'),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: notificationCenter.refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _alertsCard(),
                if (inbox.resultDate != null && (inbox.daysRemaining ?? -1) >= 0) _resultDateLine(inbox),
                const SizedBox(height: 8),
                if (inbox.items.isEmpty)
                  const EmptyView(message: 'No notifications yet.\nReminders about your marks will appear here.'),
                if (unread.isNotEmpty) _heading('Unread (${unread.length})'),
                for (final n in unread) _card(n),
                if (earlier.isNotEmpty) _heading('Earlier'),
                for (final n in earlier) _card(n),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );

  Widget _resultDateLine(NotificationInbox inbox) {
    final urgent = (inbox.daysRemaining ?? 99) <= 2;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(Icons.event, size: 18, color: urgent ? AppColors.danger : AppColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Result Date: ${formatDay(inbox.resultDate!)}  •  ${daysLeftText(inbox.daysRemaining)}',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: urgent ? AppColors.danger : AppColors.primary),
            ),
          ),
        ],
      ),
    );
  }

  // "Enable Browser Alerts" (or a short note if pop-ups are on / blocked / not available)
  Widget _alertsCard() {
    final status = LocalAlerts.instance.status;
    final where = kIsWeb ? 'Browser' : 'Pop-up';
    switch (status) {
      case AlertStatus.on:
        return _note(Icons.notifications_active, AppColors.success, '$where alerts are on.');
      case AlertStatus.blocked:
        return _note(
            Icons.notifications_off_outlined,
            AppColors.warning,
            kIsWeb
                ? 'Browser alerts are blocked in browser settings. The bell still shows everything.'
                : 'Pop-up alerts are blocked in phone settings. The bell still shows everything.');
      case AlertStatus.unsupported:
        return _note(Icons.info_outline, AppColors.muted,
            'Pop-up alerts are not available here. The bell still shows everything.');
      case AlertStatus.off:
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Get a pop-up when a reminder arrives',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('Optional. Without it, new reminders still show on the bell.',
                    style: TextStyle(fontSize: 13, color: AppColors.muted)),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _enabling ? null : _enableAlerts,
                    icon: const Icon(Icons.notifications_on_outlined, size: 18),
                    label: Text(kIsWeb ? 'Enable Desktop/Browser Alerts' : 'Enable Pop-up Alerts'),
                  ),
                ),
              ],
            ),
          ),
        );
    }
  }

  Widget _note(IconData icon, Color color, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: color))),
          ],
        ),
      );

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
      );

  // Bottom of a card: "Mark as read" (or "Read") + where the reminder leads.
  // Wrap = on a narrow phone the second button moves to its own line.
  Widget _actions(AppNotification n) {
    const compact = VisualDensity.compact;
    final opening = _opening == n.id;
    final toMarks = n.target == NotificationTarget.marksEntry;
    final toClass = n.target == NotificationTarget.myClass;
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (n.isRead)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.done, size: 16, color: AppColors.muted),
              SizedBox(width: 4),
              Text('Read', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          )
        else
          TextButton.icon(
            style: TextButton.styleFrom(visualDensity: compact),
            onPressed: () => _open(n),
            icon: const Icon(Icons.mark_email_read_outlined, size: 18),
            label: const Text('Mark as read'),
          ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(visualDensity: compact),
          onPressed: _opening != null ? null : () => _goTo(n),
          icon: opening
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(
                  toMarks
                      ? Icons.edit_note
                      : toClass
                          ? Icons.groups_outlined
                          : Icons.list_alt,
                  size: 18,
                ),
          label: Text(toMarks
              ? 'Open marks'
              : toClass
                  ? 'My class'
                  : 'My subjects'),
        ),
      ],
    );
  }

  Widget _card(AppNotification n) {
    final highlighted = widget.highlightNotificationId == n.id;
    final Color color;
    final IconData icon;
    final String badge;
    if (n.isUrgent) {
      color = AppColors.danger;
      icon = Icons.warning_amber_rounded;
      badge = 'URGENT';
    } else if (n.isReadReceipt) {
      color = AppColors.success;
      icon = Icons.mark_email_read_outlined;
      badge = 'Marked read';
    } else if (n.isClassTeacherReminder) {
      color = AppColors.primary;
      icon = Icons.campaign_outlined;
      badge = 'From Class Teacher';
    } else {
      color = AppColors.warning;
      icon = Icons.event_note;
      badge = 'Result Date';
    }

    return Card(
      key: highlighted ? Key('highlightedNotification_${n.id}') : null,
      color: highlighted
          ? color.withValues(alpha: 0.08)
          : (n.isUrgent && !n.isRead ? const Color(0xFFFFEBEE) : null),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          width: highlighted ? 2 : 1,
          color: highlighted ? color : (n.isRead ? Colors.black12 : color.withValues(alpha: 0.6)),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: n.isRead ? AppColors.muted : color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Wrap = with a narrow phone or large text the time moves under the badge
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _badge(badge, color),
                        Text(formatTimestamp(n.createdAt),
                            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(n.title,
                        style: TextStyle(
                            fontWeight: n.isRead ? FontWeight.w500 : FontWeight.bold,
                            color: n.isRead ? Colors.black87 : color)),
                    const SizedBox(height: 2),
                    Text(n.message, style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 4),
                    _actions(n),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
