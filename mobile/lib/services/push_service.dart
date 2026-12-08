// lib/services/push_service.dart
// Manages Android push registration (FCM token sync, token rotation, account switching,
// logout removal) and tap-to-open navigation through an injectable PushBridge.
// In Phase 1, NoopPushBridge is the default until Firebase Android config is added in Phase 2.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'current_service.dart';
import 'local_alerts.dart';

class IncomingPushMessage {
  final int? notificationId;
  final String title;
  final String body;
  final bool isUrgent;

  const IncomingPushMessage({
    this.notificationId,
    required this.title,
    required this.body,
    this.isUrgent = false,
  });
}

abstract class PushBridge {
  Future<bool> requestPermission();
  Future<String?> getToken();
  Stream<String> get onTokenRefresh;
  Stream<IncomingPushMessage> get onForegroundMessage;
  Stream<int?> get onMessageOpenedApp;
  Future<int?> getInitialNotificationId();
}

class NoopPushBridge implements PushBridge {
  const NoopPushBridge();

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<String?> getToken() async => null;

  @override
  Stream<String> get onTokenRefresh => const Stream.empty();

  @override
  Stream<IncomingPushMessage> get onForegroundMessage => const Stream.empty();

  @override
  Stream<int?> get onMessageOpenedApp => const Stream.empty();

  @override
  Future<int?> getInitialNotificationId() async => null;
}

class PushService {
  PushBridge _bridge = const NoopPushBridge();
  StreamSubscription<String>? _refreshSub;
  StreamSubscription<IncomingPushMessage>? _fgSub;
  StreamSubscription<int?>? _openSub;

  String? _lastToken;
  int? _registeredUserId;
  int? _pendingNotificationId;
  bool _permissionDenied = false;
  bool _initialChecked = false;
  bool _autoRequestPermissionOnLogin = false;
  bool _permissionRequested = false;

  /// Callback supplied by TeacherDashboard while a teacher session is open.
  void Function(int? notificationId)? onOpenNotification;

  /// Callback supplied by NotificationCenter for foreground push deduplication.
  Future<void> Function(IncomingPushMessage msg)? onForegroundPush;

  bool get permissionDenied => _permissionDenied;

  /// True once a real push bridge (such as [FirebasePushBridge]) replaces [NoopPushBridge].
  bool get isPushBridgeActive => _bridge is! NoopPushBridge;

  /// Installs the platform push bridge (e.g. [FirebasePushBridge] on Android).
  void setBridge(PushBridge bridge, {bool autoRequestPermissionOnLogin = false}) {
    _refreshSub?.cancel();
    _fgSub?.cancel();
    _openSub?.cancel();
    _refreshSub = null;
    _fgSub = null;
    _openSub = null;
    _lastToken = null;
    _registeredUserId = null;
    _initialChecked = false;
    _permissionRequested = false;
    _autoRequestPermissionOnLogin = autoRequestPermissionOnLogin;
    _bridge = bridge;
  }

  @visibleForTesting
  void setBridgeForTest(PushBridge bridge) {
    resetForTest();
    _bridge = bridge;
  }

  @visibleForTesting
  void resetForTest() {
    _refreshSub?.cancel();
    _fgSub?.cancel();
    _openSub?.cancel();
    _refreshSub = null;
    _fgSub = null;
    _openSub = null;
    _lastToken = null;
    _registeredUserId = null;
    _pendingNotificationId = null;
    _permissionDenied = false;
    _initialChecked = false;
    _autoRequestPermissionOnLogin = false;
    _permissionRequested = false;
    onOpenNotification = null;
    onForegroundPush = null;
    _bridge = const NoopPushBridge();
  }

  Future<void> initializeListeners() async {
    _fgSub ??= _bridge.onForegroundMessage.listen((msg) {
      onForegroundPush?.call(msg);
    });
    _openSub ??= _bridge.onMessageOpenedApp.listen(handleAlertTap);

    if (!_initialChecked) {
      _initialChecked = true;
      final initialId = await _bridge.getInitialNotificationId();
      if (initialId != null) {
        handleAlertTap(initialId);
      }
    }
  }

  Future<bool> requestPermissionAndSync() async {
    try {
      final allowed = await _bridge.requestPermission();
      _permissionDenied = !allowed;
      if (allowed) {
        await LocalAlerts.instance.enableIfAlreadyAllowed();
      }
      await syncForCurrentUser();
      return allowed;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncForCurrentUser() async {
    final user = dataService.currentUser;
    if (user == null || user.mustChangePassword) return;

    await initializeListeners();
    if (_autoRequestPermissionOnLogin && !_permissionRequested) {
      _permissionRequested = true;
      try {
        final allowed = await _bridge.requestPermission();
        _permissionDenied = !allowed;
        await LocalAlerts.instance.enableIfAlreadyAllowed();
        if (!allowed) {
          LocalAlerts.instance.markBlockedFromPush();
        }
      } catch (_) {
        // Permission prompt failure must never block inbox or token sync attempts.
      }
    }

    _refreshSub ??= _bridge.onTokenRefresh.listen((newToken) async {
      final trimmed = newToken.trim();
      if (trimmed.isNotEmpty) {
        await _registerToken(trimmed);
      }
    });

    try {
      final token = await _bridge.getToken();
      if (token == null || token.trim().isEmpty) return;
      await _registerToken(token.trim());
    } catch (_) {
      // Never break login or inbox if push registration fails.
    }
  }

  Future<void> _registerToken(String token) async {
    final user = dataService.currentUser;
    if (user == null || user.mustChangePassword) return;
    if (_lastToken == token && _registeredUserId == user.id) return;
    try {
      await dataService.registerDeviceToken(token);
      _lastToken = token;
      _registeredUserId = user.id;
    } catch (_) {
      // Retry on next login / lifecycle resume.
    }
  }

  Future<void> unregisterBeforeLogout() async {
    final token = _lastToken ?? await _safeGetToken();
    _lastToken = null;
    _registeredUserId = null;
    _pendingNotificationId = null;
    await LocalAlerts.instance.cancelAll();
    if (token == null || token.isEmpty || dataService.currentUser == null) return;
    try {
      await dataService.unregisterDeviceToken(token);
    } catch (_) {
      // Best-effort: never block offline logout; login/account switch will reassign token.
    }
  }

  Future<String?> _safeGetToken() async {
    try {
      final t = await _bridge.getToken();
      return (t == null || t.trim().isEmpty) ? null : t.trim();
    } catch (_) {
      return null;
    }
  }

  void handleAlertTap(int? notificationId) {
    if (notificationId == null) return;
    final cb = onOpenNotification;
    if (cb != null && dataService.currentUser != null) {
      cb(notificationId);
    } else {
      // User launched from notification while logged out: open once logged in.
      _pendingNotificationId = notificationId;
    }
  }

  void clearPendingNotificationId() {
    _pendingNotificationId = null;
  }

  int? peekPendingNotificationId() => _pendingNotificationId;

  int? takePendingNotificationId() {
    final id = _pendingNotificationId;
    _pendingNotificationId = null;
    return id;
  }
}

final PushService pushService = PushService();
