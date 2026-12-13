// lib/screens/teacher/teacher_dashboard.dart
// Teacher home: "My Class" card (if Class Teacher) + all subjects/classes
// this teacher must upload marks for, each with a live status chip.
// Also the Notification Bell (checked every 30 s) and the Result Date banner.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_notification.dart';
import '../../models/assignment.dart';
import '../../services/current_service.dart';
import '../../services/local_alerts.dart';
import '../../services/notification_center.dart';
import '../../services/push_service.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/status_chip.dart';
import '../shared/class_tracker_screen.dart';
import 'marks_entry.dart';
import 'notifications_screen.dart';

class TeacherDashboard extends StatefulWidget {
  const TeacherDashboard({super.key});

  @override
  State<TeacherDashboard> createState() => _TeacherDashboardState();
}

class _TeacherDashboardState extends State<TeacherDashboard> with WidgetsBindingObserver {
  late Future<List<TeacherAssignment>> _future;
  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void initState() {
    super.initState();
    _future = dataService.getMyAssignments();
    // Notification Bell: check now (login), then every 30 seconds
    notificationCenter.onNew = _showNewNotifications;
    pushService.onOpenNotification = _openNotificationById;
    notificationCenter.start();
    final pendingId = pushService.peekPendingNotificationId();
    if (pendingId != null) {
      notificationCenter.markAlerted(pendingId);
    }
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pendingId = pushService.takePendingNotificationId();
      if (pendingId != null && mounted) {
        _openNotificationById(pendingId);
      }
    });
  }

  @override
  void dispose() {
    // Leaving the teacher home (logout): stop the 30-second timer
    WidgetsBinding.instance.removeObserver(this);
    if (notificationCenter.onNew == _showNewNotifications) notificationCenter.onNew = null;
    if (pushService.onOpenNotification == _openNotificationById) {
      pushService.onOpenNotification = null;
    }
    notificationCenter.stop();
    _messenger?.clearSnackBars();
    super.dispose();
  }

  // Pause 30-second inbox polling in background; resume & refresh without duplicate
  // local pop-ups when returning to the app on Android.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      notificationCenter.pausePolling();
    } else if (state == AppLifecycleState.resumed) {
      LocalAlerts.instance.enableIfAlreadyAllowed();
      pushService.syncForCurrentUser();
      notificationCenter.resumePolling(
        suppressLocalPopup: !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android &&
            pushService.isPushBridgeActive,
      );
    }
  }

  Future<void> _reload() async {
    notificationCenter.refresh();
    setState(() {
      _future = dataService.getMyAssignments();
    });
    await _future;
  }

  // Back from the Notifications screen (e.g. after "My subjects" or a marks screen opened
  // from a reminder): reload, because statuses may have changed
  Future<void> _openNotifications({int? highlightId}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => NotificationsScreen(highlightNotificationId: highlightId)),
    );
    if (mounted) _reload();
  }

  void _openNotificationById(int? notificationId) {
    if (!mounted || notificationId == null) return;
    _openNotificationIfOwned(notificationId);
  }

  /// Confirms [notificationId] belongs to the currently logged-in teacher via
  /// the authenticated inbox before opening or highlighting it.
  Future<void> _openNotificationIfOwned(int notificationId) async {
    await notificationCenter.refresh();
    if (!mounted) return;
    final owned = notificationCenter.inbox.items.any((n) => n.id == notificationId);
    if (!owned) return;
    notificationCenter.markAlerted(notificationId);
    await _openNotifications(highlightId: notificationId);
  }

  // In-app message for new notifications (works even if pop-up alerts are blocked)
  void _showNewNotifications(List<AppNotification> fresh) {
    if (!mounted || fresh.isEmpty) return;
    final urgent = fresh.any((n) => n.isUrgent);
    final text = fresh.length == 1 ? fresh.first.title : 'You have ${fresh.length} new notifications.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Row(
          children: [
            Icon(urgent ? Icons.warning_amber_rounded : Icons.notifications_active, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(color: Colors.white))),
          ],
        ),
        backgroundColor: urgent ? AppColors.danger : AppColors.primary,
        duration: const Duration(seconds: 6),
        showCloseIcon: true, // with a screen reader on, Flutter keeps it open until closed
        closeIconColor: Colors.white,
        action: SnackBarAction(label: 'View', textColor: Colors.white, onPressed: _openNotifications),
      ));
  }

  Future<void> _openMarksEntry(TeacherAssignment a) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MarksEntryScreen(assignmentId: a.id)),
    );
    _reload(); // statuses may have changed
  }

  Future<void> _openMyClass() async {
    final user = dataService.currentUser!;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ClassTrackerScreen(
            classId: user.classTeacherOfClassId!, isClassTeacher: true),
      ),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final user = dataService.currentUser!;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My teaching subjects'),
        actions: [
          NotificationBell(onReturn: _reload), // red badge = unread notifications
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _reload,
          ),
        ],
      ),
      drawer: AppDrawer(onReturn: _reload),
      body: FutureBuilder<List<TeacherAssignment>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LoadingView(message: 'Loading your subjects...');
          }
          if (snapshot.hasError) {
            return ErrorView(error: snapshot.error!, onRetry: _reload);
          }
          final assignments = snapshot.data!;

          // Group by subject: show "Subject • Out of N" when uniform across classes,
          // or show "Subject" and put each class's "Out of N" on its card when they differ.
          final groups = <String, List<TeacherAssignment>>{};
          for (final a in assignments) {
            groups.putIfAbsent(a.subjectName, () => []).add(a);
          }

          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.all(16.0),
              children: [
                Text(
                  'Welcome, ${user.fullName}',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                // the active exam (+ the Result Date once the VP sets it); green once all marks
                // are submitted
                ResultDateBanner(
                  allSubmitted: assignments.isNotEmpty &&
                      assignments.every((a) => a.submittedAt != null),
                ),
                if (user.isClassTeacher) _classTeacherCard(user.classTeacherOfClassName!),
                const SizedBox(height: 14),
                if (assignments.isEmpty)
                  const EmptyView(
                      message: 'No subjects are assigned to you yet.\n'
                          'Contact your Admin if this is unexpected.'),
                for (final entry in groups.entries) ...[
                  () {
                    final list = entry.value;
                    final uniformMax = list.map((a) => a.maxMarks).toSet().length == 1;
                    final heading = uniformMax ? '${entry.key} • Out of ${list.first.maxMarks}' : entry.key;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            heading,
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                        ),
                        for (final a in list) _subjectCard(a, showMaxInCard: !uniformMax),
                        const SizedBox(height: 12),
                      ],
                    );
                  }(),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _classTeacherCard(String className) {
    final semantic = AppSemanticColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.groups_outlined, size: 20, color: semantic.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Class Teacher: $className',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Track submissions, reminders, and result cards.',
              style: TextStyle(fontSize: 13, color: semantic.muted),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _openMyClass,
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Open my class'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _subjectCard(TeacherAssignment a, {bool showMaxInCard = false}) {
    final semantic = AppSemanticColors.of(context);
    final countText = a.isClassPublished
        ? 'Results published (locked)'
        : '${a.enteredCount}/${a.studentCount} students marked';
    final subtitle = showMaxInCard ? 'Out of ${a.maxMarks} • $countText' : countText;
    final chip = StatusChip.marks(a.marksStatus());

    return Card(
      child: LayoutBuilder(
        // Narrow phone (about 320 px): the badge goes under the counts, so the class
        // name and counts keep their full width instead of breaking letter by letter.
        builder: (context, box) {
          final narrow = box.maxWidth < 340;
          return ListTile(
            leading: Icon(
              a.isClassPublished ? Icons.lock : Icons.edit_note,
              color: Theme.of(context).colorScheme.onSurface,
            ),
            title: Text(a.className, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subtitle, style: TextStyle(fontSize: 13, color: semantic.muted)),
                if (narrow) ...[const SizedBox(height: 6), chip],
              ],
            ),
            trailing: narrow ? null : chip,
            onTap: () => _openMarksEntry(a),
          );
        },
      ),
    );
  }
}
