// lib/services/local_alerts.dart
// Real pop-up alerts (Android / iOS notification, Windows toast, browser notification)
// with the flutter_local_notifications package. NO Firebase: the app itself shows the popup
// when the 30-second check (notification_center.dart) finds a new notification.
//
// Web safety:
//  - Only show() is used. zonedSchedule() (scheduled alerts) is NOT used: it does not work on web,
//    and the server already decides WHEN a reminder is due.
//  - The browser only asks "Allow notifications?" after the teacher presses
//    "Enable Browser Alerts" (browsers block permission requests without a click).
//  - Every call is inside try/catch: if alerts are blocked or not supported, the in-app
//    bell + message still work.

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

enum AlertStatus { unsupported, off, on, blocked }

class LocalAlerts {
  LocalAlerts._();
  static final LocalAlerts instance = LocalAlerts._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _enabled = false;
  bool _denied = false;

  /// Invoked when the user taps a local alert notification.
  void Function(int? notificationId)? onTap;

  @visibleForTesting
  void Function({required int id, required String title, required String body, bool urgent})?
      onShowForTest;

  @visibleForTesting
  bool? permissionOverrideForTest;

  @visibleForTesting
  Future<Set<int>> Function()? activeIdsOverrideForTest;

  @visibleForTesting
  void resetForTest() {
    _enabled = false;
    _denied = false;
    permissionOverrideForTest = null;
    onShowForTest = null;
    activeIdsOverrideForTest = null;
  }

  /// Matches the server FCM HTTP v1 Android notification tag (`FcmPushService.cs`).
  static const String androidTagPrefix = 'notif_';

  /// Returns the Android notification tag shared by FCM and local pop-ups for [notificationId].
  static String androidTagFor(int notificationId) => '$androidTagPrefix$notificationId';

  /// Extracts a positive notification ID from an FCM/local Android [tag].
  static int? parseAndroidNotificationId(String? tag) {
    if (tag == null || !tag.startsWith(androidTagPrefix)) return null;
    final id = int.tryParse(tag.substring(androidTagPrefix.length).trim());
    return (id != null && id > 0) ? id : null;
  }

  static const _settings = InitializationSettings(
    android: AndroidInitializationSettings('@drawable/ic_stat_notification'),
    // false = do not ask at start-up; we ask when the teacher presses "Enable"
    iOS: DarwinInitializationSettings(
        requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
    macOS: DarwinInitializationSettings(
        requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
    linux: LinuxInitializationSettings(defaultActionName: 'Open'),
    windows: WindowsInitializationSettings(
      appName: 'School Grading App',
      appUserModelId: 'SchoolGrading.App',
      guid: '6f1d9b52-3c2e-4b7a-9d0e-5a8c4f2b1e73',
    ),
    web: WebInitializationSettings(),
  );

  WebFlutterLocalNotificationsPlugin? get _web =>
      _plugin.resolvePlatformSpecificImplementation<WebFlutterLocalNotificationsPlugin>();

  bool get isSupported {
    if (kIsWeb) return WebFlutterLocalNotificationsPlugin.isSupported;
    return true; // Android, iOS, macOS, Windows, Linux
  }

  AlertStatus get status {
    if (!isSupported) return AlertStatus.unsupported;
    if (_enabled) return AlertStatus.on;
    if (_denied) return AlertStatus.blocked;
    if (kIsWeb) {
      try {
        if (_web?.permissionStatus == WebNotificationPermission.denied) return AlertStatus.blocked;
      } catch (_) {
        return AlertStatus.unsupported;
      }
    }
    return AlertStatus.off;
  }

  Future<bool> _initialize() async {
    if (_initialized) return true;
    _initialized = await _plugin.initialize(
          settings: _settings,
          onDidReceiveNotificationResponse: (details) {
            final id = int.tryParse(details.payload ?? '');
            onTap?.call(id);
          },
        ) ??
        false;
    if (_initialized && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(const AndroidNotificationChannel(
            'marks_reminders',
            'Marks reminders',
            description: 'Class Teacher reminders and Result Date alerts',
            importance: Importance.high,
          ));
    }
    return _initialized;
  }

  // At startup on Android: create notification channel, sync OS permission state,
  // and capture a launch tap from a local alert if the app started from one.
  Future<void> ensureInitializedForAndroid() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _initialize();
      await _syncAndroidPermissionState();
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        final id = int.tryParse(launch?.notificationResponse?.payload ?? '');
        if (id != null) {
          onTap?.call(id);
        }
      }
    } catch (_) {
      // Never block startup if notification initialization fails.
    }
  }

  Future<void> _syncAndroidPermissionState() async {
    final android =
        _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final allowed = await android?.areNotificationsEnabled() ?? false;
    _enabled = allowed && _initialized;
    if (_enabled) _denied = false;
  }

  /// Marks pop-up alerts as blocked when the Android runtime permission prompt
  /// is denied at login, leaving the in-app inbox functional.
  void markBlockedFromPush() {
    if (!_enabled) {
      _denied = true;
    }
  }

  // At login: switch alerts on WITHOUT asking, if the browser / phone already allowed them.
  Future<void> enableIfAlreadyAllowed() async {
    if (!isSupported) return;
    try {
      if (kIsWeb) {
        if (_enabled) return;
        if (_web?.permissionStatus == WebNotificationPermission.granted) {
          _enabled = await _initialize();
          if (_enabled) _denied = false;
        }
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        await _initialize();
        await _syncAndroidPermissionState();
      }
    } catch (_) {
      _enabled = false; // the in-app bell still works
    }
  }

  // Called ONLY from the "Enable ... Alerts" button (a real user click).
  // Returns true when pop-ups are now allowed.
  Future<bool> enable() async {
    if (permissionOverrideForTest != null) {
      final allowed = permissionOverrideForTest!;
      _enabled = allowed;
      _denied = !allowed;
      return allowed;
    }
    if (!isSupported) return false;
    try {
      if (kIsWeb) {
        // Ask first (still inside the click), then register the notification service worker
        final allowed = await _web?.requestNotificationsPermission() ?? false;
        _enabled = allowed && await _initialize();
      } else {
        await _initialize();
        bool allowed = true;
        if (defaultTargetPlatform == TargetPlatform.android) {
          allowed = await _plugin
                  .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
                  ?.requestNotificationsPermission() ??
              false;
        } else if (defaultTargetPlatform == TargetPlatform.iOS) {
          allowed = await _plugin
                  .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
                  ?.requestPermissions(alert: true, sound: true, badge: true) ??
              false;
        } else if (defaultTargetPlatform == TargetPlatform.macOS) {
          allowed = await _plugin
                  .resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()
                  ?.requestPermissions(alert: true, sound: true, badge: true) ??
              false;
        }
        _enabled = allowed && _initialized;
        _denied = !allowed;
      }
    } catch (_) {
      _enabled = false;
    }
    return _enabled;
  }

  /// Returns notification IDs currently displayed by Android (via FCM or local alerts).
  Future<Set<int>> getActiveNotificationIds() async {
    if (activeIdsOverrideForTest != null) {
      return await activeIdsOverrideForTest!();
    }
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const {};
    try {
      final active = await _plugin.getActiveNotifications();
      final ids = <int>{};
      for (final n in active) {
        final fromTag = parseAndroidNotificationId(n.tag);
        if (fromTag != null) {
          ids.add(fromTag);
        } else if (n.tag == null && (n.id ?? 0) > 0) {
          ids.add(n.id!);
        }
      }
      return ids;
    } catch (_) {
      return const {};
    }
  }

  /// Clears displayed local alerts for this app (best-effort on logout).
  Future<void> cancelAll() async {
    if (kIsWeb) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {
      // Never block logout if notifications cannot be cleared.
    }
  }

  // Shows ONE pop-up straight away (never scheduled). Does nothing if alerts are off.
  Future<void> show({required int id, required String title, required String body, bool urgent = false}) async {
    onShowForTest?.call(id: id, title: title, body: body, urgent: urgent);
    if (!_enabled) return;
    final useAndroidFcmSlot = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    try {
      await _plugin.show(
        id: useAndroidFcmSlot ? 0 : id,
        title: title,
        body: body,
        payload: '$id',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'marks_reminders',
            'Marks reminders',
            channelDescription: 'Class Teacher reminders and Result Date alerts',
            importance: urgent ? Importance.max : Importance.high,
            priority: Priority.high,
            tag: useAndroidFcmSlot ? androidTagFor(id) : null,
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
          linux: const LinuxNotificationDetails(),
          windows: const WindowsNotificationDetails(),
          web: WebNotificationDetails(requireInteraction: urgent),
        ),
      );
    } catch (_) {
      // blocked / unsupported: the in-app bell and message are enough
    }
  }
}
