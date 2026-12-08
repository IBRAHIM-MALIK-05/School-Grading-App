// lib/services/firebase_push_bridge.dart
// Android Firebase Cloud Messaging (FCM) implementation of PushBridge plus
// pure payload parsers and top-level background message handler.

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'push_service.dart';

/// Parses a positive integer notification ID from an FCM data map.
int? parsePushNotificationId(Map<String, dynamic> data) {
  final raw = data['notificationId']?.toString().trim();
  if (raw == null || raw.isEmpty) return null;
  final parsed = int.tryParse(raw);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

/// Converts an FCM payload into [IncomingPushMessage] with safe fallbacks.
IncomingPushMessage incomingMessageFromData(
  Map<String, dynamic> data, {
  String? notificationTitle,
  String? notificationBody,
}) {
  final rawTitle = notificationTitle ?? data['title']?.toString();
  final rawBody = notificationBody ?? data['body']?.toString();
  final urgentRaw = data['urgent']?.toString().trim().toLowerCase();
  return IncomingPushMessage(
    notificationId: parsePushNotificationId(data),
    title: (rawTitle == null || rawTitle.trim().isEmpty) ? 'School Grading Staff' : rawTitle,
    body: rawBody ?? '',
    isUrgent: urgentRaw == 'true',
  );
}

/// Handles FCM messages delivered while the Android app process is backgrounded
/// or woken from a terminated (non-force-stopped) state.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp();
  }
}

/// Live Android FCM bridge backed by [FirebaseMessaging.instance].
class FirebasePushBridge implements PushBridge {
  @override
  Future<bool> requestPermission() async {
    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<String?> getToken() {
    // Backend sends to FCM HTTP v1 message.token (registration token), not message.fid.
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.getToken();
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => FirebaseMessaging.instance.onTokenRefresh;

  @override
  Stream<IncomingPushMessage> get onForegroundMessage =>
      FirebaseMessaging.onMessage.map((m) => incomingMessageFromData(
            m.data,
            notificationTitle: m.notification?.title,
            notificationBody: m.notification?.body,
          ));

  @override
  Stream<int?> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp.map((m) => parsePushNotificationId(m.data));

  @override
  Future<int?> getInitialNotificationId() async {
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    return initial == null ? null : parsePushNotificationId(initial.data);
  }
}
