// lib/services/notification_center.dart
// Keeps the Notification Bell up to date for a logged-in Teacher.
//  - start(): right after login, then every 30 seconds -> GET /api/notifications
//    (the server also runs the automatic Result Date check at that moment, no cron job)
//  - a notification that was not seen before in this session -> pop-up alert
//    (local_alerts.dart) + an in-app message on the screen (onNew)
//  - stop(): on logout / when the teacher home screen is closed -> the timer is cancelled
//  - markRead / markAllRead: the card and the bell change only after the server confirms
//    (a failed request leaves them unread and the error goes to the screen)
//  - Several GETs can be on their way at once (polling, opening Notifications, after a read):
//    each one gets a number, and an answer older than what is already shown is ignored,
//    so a slow old answer never brings back an old list or bell count.
// The bell and the Notifications screen listen to it (ChangeNotifier) and redraw by themselves.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_notification.dart';
import 'current_service.dart';
import 'local_alerts.dart';
import 'push_service.dart';

class NotificationCenter extends ChangeNotifier {
  static const pollEvery = Duration(seconds: 30);

  Timer? _timer;
  bool _started = false;
  bool _paused = false;
  int _session = 0; // changes on start/stop, so an old answer after logout is ignored
  int _asked = 0; // number of the latest GET sent
  int _shown = 0; // the inbox shows the answer to this GET (or something newer: a confirmed read)
  final Set<int> _alerted = {}; // ids already shown as a pop-up in this session

  NotificationInbox inbox = NotificationInbox.empty;

  // The teacher home screen sets this to show an in-app message for new notifications
  void Function(List<AppNotification> fresh)? onNew;

  int get unreadCount => inbox.unreadCount;

  void start() {
    stop();
    _started = true;
    _paused = false;
    _session++;
    LocalAlerts.instance.onTap = pushService.handleAlertTap;
    LocalAlerts.instance.enableIfAlreadyAllowed();
    pushService.onForegroundPush = (msg) => onPushReceived(
          notificationId: msg.notificationId ?? 0,
          title: msg.title,
          body: msg.body,
          urgent: msg.isUrgent,
        );
    pushService.syncForCurrentUser();
    refresh();
    _timer = Timer.periodic(pollEvery, (_) => refresh());
  }

  /// Pauses the 30-second foreground inbox poll while the app is backgrounded
  /// so background push delivery relies solely on FCM without duplicate local alerts.
  void pausePolling() {
    _timer?.cancel();
    _timer = null;
    _paused = true;
  }

  /// Resumes foreground 30-second polling and immediately refreshes the inbox.
  Future<void> resumePolling({bool suppressLocalPopup = false}) async {
    if (!_started || dataService.currentUser == null) return;
    _paused = false;
    _timer ??= Timer.periodic(pollEvery, (_) => refresh());
    await refresh(suppressLocalPopup: suppressLocalPopup);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _started = false;
    _paused = false;
    _session++;
    _alerted.clear();
    inbox = NotificationInbox.empty;
    notifyListeners();
  }

  /// Records that a notification ID was already displayed or opened via push
  /// so the 30-second poll does not raise a duplicate local pop-up.
  void markAlerted(int notificationId) {
    if (notificationId > 0) _alerted.add(notificationId);
  }

  /// Handles a foreground push without trusting push text: refreshes the
  /// authenticated inbox first so only notifications belonging to the currently
  /// logged-in user trigger a local alert or banner.
  Future<void> onPushReceived({
    required int notificationId,
    required String title,
    required String body,
    bool urgent = false,
  }) async {
    if (dataService.currentUser == null) return;
    await refresh();
  }

  Future<void> refresh({bool suppressLocalPopup = false}) async {
    if (dataService.currentUser == null) return;
    final session = _session;
    final number = ++_asked;
    try {
      final latest = (await dataService.getNotifications()).withoutRetiredDaily();
      if (session != _session) return; // logged out meanwhile
      if (number <= _shown) return; // a newer answer (or a confirmed read) is already shown
      _shown = number;
      inbox = latest;
      notifyListeners();

      final activeIds = await LocalAlerts.instance.getActiveNotificationIds();
      if (session != _session) return;
      _alerted.addAll(activeIds);

      final fresh = latest.items.where((n) => !n.isRead && !_alerted.contains(n.id)).toList();
      if (fresh.isEmpty) return;
      _alerted.addAll(fresh.map((n) => n.id));
      if (_paused) return;
      if (!suppressLocalPopup) {
        for (final n in fresh.take(3)) {
          await LocalAlerts.instance.show(id: n.id, title: n.title, body: n.message, urgent: n.isUrgent);
        }
      }
      onNew?.call(fresh);
    } catch (_) {
      // No connection / server asleep: keep the old list, try again in 30 seconds
    }
  }

  // Throws if the server refuses or cannot be reached: then nothing changes on screen
  Future<void> markRead(AppNotification n) async {
    if (n.isRead) return;
    final session = _session;
    await dataService.markNotificationRead(n.id);
    if (session != _session) return;
    _confirmed(id: n.id);
    await refresh();
  }

  Future<void> markAllRead() async {
    final session = _session;
    await dataService.markAllNotificationsRead();
    if (session != _session) return;
    _confirmed();
    await refresh();
  }

  // The server confirmed it: show it, and ignore every GET sent before now
  // (it may have been answered before the read was saved). id null = all of them.
  void _confirmed({int? id}) {
    _shown = _asked;
    final wasUnread = inbox.items.any((x) => x.id == id && !x.isRead);
    inbox = NotificationInbox(
      unreadCount: id == null
          ? 0
          : (wasUnread && inbox.unreadCount > 0 ? inbox.unreadCount - 1 : inbox.unreadCount),
      resultDate: inbox.resultDate,
      daysRemaining: inbox.daysRemaining,
      examName: inbox.examName,
      items: [for (final x in inbox.items) id == null || x.id == id ? x.markedRead() : x],
    );
    notifyListeners();
  }
}

final NotificationCenter notificationCenter = NotificationCenter();
