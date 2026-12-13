// lib/screens/teacher/notifications_screen.dart
// Teacher Notifications inbox: unread first, then earlier ones.
// Keeps real notifications, push alerts opt-in (when off), Mark as read,
// Mark all read, navigation, and read receipts working without header clutter.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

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

final _notePattern = RegExp(r'\s*\bNote:\s*(.+)$', dotAll: true);

/// Splits a trailing `"Note: ..."` portion out of a notification message
/// so teacher notes can be displayed with clear visual hierarchy.
({String body, String? note}) splitNotificationNote(String message) {
  final match = _notePattern.firstMatch(message);
  if (match == null) return (body: message, note: null);
  final note = match.group(1)?.trim() ?? '';
  if (note.isEmpty) return (body: message, note: null);
  final body = message.substring(0, match.start).trim();
  return (body: body, note: note);
}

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

  // "Open marks" / "My class" / "My subjects"
  Future<void> _goTo(AppNotification n) async {
    // Opening a reminder counts as reading it (a failure here must not block navigation)
    notificationCenter.markRead(n).catchError((_) {});

    if (n.target == NotificationTarget.mySubjects) {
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
      final mine = await dataService.getMyAssignments();
      if (!mounted) return;
      final assignment = assignmentById(mine, n.assignmentId);
      if (assignment == null) {
        showMessage(
          context,
          'This subject and class are no longer assigned to you, so their marks cannot be opened.',
          isError: true,
        );
        return;
      }
      setState(() => _opening = null);
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => MarksEntryScreen(assignmentId: assignment.id)),
      );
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
          ? 'Pop-up alerts turned on.'
          : 'Pop-up alerts were not allowed. Notifications still appear here.',
      isError: !on,
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final appBarFg = Theme.of(context).appBarTheme.foregroundColor ?? Colors.white;

    return ListenableBuilder(
      listenable: notificationCenter,
      builder: (context, _) {
        final inbox = notificationCenter.inbox;
        final unread = inbox.items.where((n) => !n.isRead).toList();
        final earlier = inbox.items.where((n) => n.isRead).toList();
        final alertsWidget = _alertsCard(semantic);
        final width = MediaQuery.sizeOf(context).width;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final compactMarkAll = width < 360 || (width / textScale) < 285;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Notifications'),
            actions: [
              if (compactMarkAll)
                IconButton(
                  key: const Key('markAllReadButton'),
                  onPressed: inbox.unreadCount > 0 ? _markAllRead : null,
                  tooltip: 'Mark all read',
                  icon: const Icon(Icons.done_all),
                  color: appBarFg,
                  disabledColor: appBarFg.withValues(alpha: 0.38),
                )
              else
                TextButton.icon(
                  key: const Key('markAllReadButton'),
                  onPressed: inbox.unreadCount > 0 ? _markAllRead : null,
                  style: TextButton.styleFrom(
                    foregroundColor: appBarFg,
                    disabledForegroundColor: appBarFg.withValues(alpha: 0.38),
                  ),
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
                if (alertsWidget != null) ...[
                  alertsWidget,
                  const SizedBox(height: 8),
                ],
                if (inbox.items.isEmpty)
                  const EmptyView(
                    message: 'No notifications yet.\nReminders about your marks appear here.',
                  ),
                if (unread.isNotEmpty) _heading('Unread (${unread.length})', semantic),
                for (final n in unread) _card(n, semantic),
                if (earlier.isNotEmpty) _heading('Earlier', semantic),
                for (final n in earlier) _card(n, semantic),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _heading(String text, AppSemanticColors semantic) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: semantic.muted,
          ),
        ),
      );

  // Only shown when pop-up alerts are off or blocked — never clutters the inbox when alerts are on/unsupported.
  Widget? _alertsCard(AppSemanticColors semantic) {
    switch (LocalAlerts.instance.status) {
      case AlertStatus.on:
      case AlertStatus.unsupported:
        return null;
      case AlertStatus.blocked:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: semantic.warningSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: semantic.warning.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Icon(Icons.notifications_off_outlined, size: 18, color: semantic.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pop-up alerts are blocked in settings. Notifications still appear here.',
                  style: TextStyle(fontSize: 13, color: semantic.warning),
                ),
              ),
            ],
          ),
        );
      case AlertStatus.off:
        return Card(
          margin: const EdgeInsets.only(bottom: 4),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Turn on pop-up alerts',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  'Optional — reminders always appear here.',
                  style: TextStyle(fontSize: 13, color: semantic.muted),
                ),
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

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
        ),
      );

  Widget _actions(AppNotification n, AppSemanticColors semantic) {
    const compact = VisualDensity.compact;
    final opening = _opening == n.id;
    final toMarks = n.target == NotificationTarget.marksEntry;
    final toClass = n.target == NotificationTarget.myClass;

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (n.isRead)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.done, size: 16, color: semantic.muted),
                const SizedBox(width: 4),
                Text('Read', style: TextStyle(fontSize: 12, color: semantic.muted)),
              ],
            ),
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
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  toMarks
                      ? Icons.edit_note
                      : toClass
                          ? Icons.groups_outlined
                          : Icons.list_alt,
                  size: 18,
                ),
          label: Text(
            toMarks
                ? 'Open marks'
                : toClass
                    ? 'My class'
                    : 'My subjects',
          ),
        ),
      ],
    );
  }

  Widget _card(AppNotification n, AppSemanticColors semantic) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final highlighted = widget.highlightNotificationId == n.id;
    final Color color;
    final IconData icon;
    final String badge;
    if (n.isUrgent) {
      color = semantic.danger;
      icon = Icons.warning_amber_rounded;
      badge = 'URGENT';
    } else if (n.isReadReceipt) {
      color = semantic.success;
      icon = Icons.mark_email_read_outlined;
      badge = 'Marked read';
    } else if (n.isClassTeacherReminder) {
      color = semantic.accent;
      icon = Icons.campaign_outlined;
      badge = 'Class Teacher';
    } else {
      color = semantic.warning;
      icon = Icons.event_note;
      badge = 'Result Date';
    }

    final split = splitNotificationNote(n.message);
    final cardColor = highlighted
        ? color.withValues(alpha: 0.10)
        : (n.isUrgent && !n.isRead ? semantic.dangerSurface : null);

    return Card(
      key: highlighted ? Key('highlightedNotification_${n.id}') : null,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          width: highlighted ? 2 : 1,
          color: highlighted
              ? color
              : (n.isRead ? semantic.border : color.withValues(alpha: 0.55)),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: n.isRead ? semantic.muted : color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _badge(badge, n.isRead ? semantic.muted : color),
                        Text(
                          formatTimestamp(n.createdAt),
                          style: TextStyle(fontSize: 12, color: semantic.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                n.title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: n.isRead ? FontWeight.w600 : FontWeight.bold,
                  color: (n.isUrgent && !n.isRead) ? semantic.danger : onSurface,
                ),
              ),
              if (split.body.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  split.body,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.45,
                    color: onSurface,
                  ),
                ),
              ],
              if (split.note != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: semantic.noteSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border(
                      left: BorderSide(color: color, width: 3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Note',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: semantic.muted,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        split.note!,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.45,
                          color: onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _actions(n, semantic),
            ],
          ),
        ),
      ),
    );
  }
}
