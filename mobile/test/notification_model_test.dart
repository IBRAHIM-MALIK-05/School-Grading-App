// test/notification_model_test.dart
// Reads the JSON of GET /api/notifications and GET /api/settings/result-date into the models.
// Run:  flutter test test/notification_model_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/models/app_notification.dart';
import 'package:school_grading_app/services/firebase_push_bridge.dart';
import 'package:school_grading_app/services/local_alerts.dart';

void main() {
  test('notification inbox is read from the API JSON', () {
    final inbox = NotificationInbox.fromJson({
      'unreadCount': 2,
      'resultDate': '2026-11-28',
      'daysRemaining': 2,
      'items': [
        {
          'id': 3,
          'type': 'deadline_urgent',
          'title': 'URGENT: Result Date in 2 days',
          'message': 'URGENT: Only 2 days remaining until Result Date (28 Nov 2026)!',
          'isUrgent': true,
          'isRead': false,
          'createdAt': '2026-11-26T06:58:22.98',
          'notificationDate': '2026-11-26',
          'senderName': null,
          'assignmentId': null,
        },
        {
          'id': 4,
          'type': 'class_teacher_reminder',
          'title': 'Marks Reminder — Class 8 - B (Physics)',
          'message': 'Teacher Sania, the Class Teacher of Class 8 - B, is waiting for your Physics marks.',
          'isUrgent': false,
          'isRead': true,
          'createdAt': '2026-11-26T07:00:00Z',
          'notificationDate': '2026-11-26',
          'senderName': 'Teacher Sania',
          'assignmentId': 8,
        },
      ],
    });

    expect(inbox.unreadCount, 2);
    expect(inbox.resultDate, DateTime(2026, 11, 28)); // a calendar day, no time zone shift
    expect(inbox.items.first.isUrgent, isTrue);
    expect(inbox.items.first.isDeadline, isTrue);
    expect(inbox.items.last.isClassTeacherReminder, isTrue);
    expect(inbox.items.last.senderName, 'Teacher Sania');
    expect(inbox.items.first.markedRead().isRead, isTrue);
  });

  test('result date helpers', () {
    final info = ResultDateInfo.fromJson(
        {'resultDate': null, 'daysRemaining': null, 'today': '2026-11-26', 'updatedByName': null});
    expect(info.isSet, isFalse);
    expect(dayToJson(DateTime(2026, 12, 3)), '2026-12-03');
    expect(formatDay(DateTime(2026, 11, 28)), 'Sat 28 Nov 2026');
    expect(daysLeftText(7), '7 days left');
    expect(daysLeftText(1), '1 day left');
    expect(daysLeftText(0), 'Today');
    expect(daysLeftText(-1), 'Passed');
  });

  test('result date banner text depends on pending marks', () {
    expect(resultDateBannerText(2, allSubmitted: false), '2 days left - please submit all your marks now.');
    expect(resultDateBannerText(5, allSubmitted: false), '5 days left - set by the Principal / VP.');
    expect(resultDateBannerText(2, allSubmitted: true), '2 days left - all your marks are submitted.');
    expect(resultDateBannerText(0, allSubmitted: true), 'Today - all your marks are submitted.');
  });

  test('SentReminder and read receipt use Marked read wording, never Seen', () {
    final waiting = SentReminder.fromJson({
      'notificationId': 1,
      'assignmentId': 8,
      'classId': 2,
      'className': 'Class 8 - B',
      'subjectName': 'Physics',
      'recipientUserId': 6,
      'recipientName': 'Teacher Usman',
      'sentAt': '2026-12-08T10:00:00Z',
      'readAt': null,
      'isRead': false,
      'status': 'waiting',
    });
    expect(waiting.statusText, 'Waiting to be marked read');

    final read = SentReminder.fromJson({
      'notificationId': 2,
      'assignmentId': 8,
      'classId': 2,
      'className': 'Class 8 - B',
      'subjectName': 'Physics',
      'recipientUserId': 6,
      'recipientName': 'Teacher Usman',
      'sentAt': '2026-12-08T10:00:00Z',
      'readAt': '2026-12-08T10:05:00Z',
      'isRead': true,
      'status': 'marked_read',
    });
    expect(read.statusText, startsWith('Marked read '));
    expect(read.statusText.toLowerCase(), isNot(contains('seen')));

    final submitted = SentReminder.fromJson({
      'notificationId': 3,
      'assignmentId': 8,
      'recipientUserId': 6,
      'recipientName': 'Teacher Usman',
      'sentAt': '2026-12-08T10:00:00Z',
      'isRead': true,
      'status': 'marks_submitted',
    });
    expect(submitted.statusText, 'Marks submitted — reminder no longer needed');

    final unknown = SentReminder.fromJson({
      'notificationId': 4,
      'assignmentId': 8,
      'recipientUserId': 6,
      'recipientName': 'Teacher Usman',
      'sentAt': '2026-12-08T10:00:00Z',
      'isRead': true,
      'status': 'unknown',
    });
    expect(unknown.statusText, 'Cleared (read status unknown)');
  });

  test('firebase push payload parsing helpers handle valid, urgent, and fallback data', () {
    expect(parsePushNotificationId({'notificationId': '42'}), 42);
    expect(parsePushNotificationId({'notificationId': ' 7 '}), 7);
    expect(parsePushNotificationId({'notificationId': '0'}), isNull);
    expect(parsePushNotificationId({'notificationId': '-3'}), isNull);
    expect(parsePushNotificationId({'notificationId': 'abc'}), isNull);
    expect(parsePushNotificationId({}), isNull);

    final urgent = incomingMessageFromData({
      'notificationId': '15',
      'title': 'URGENT Reminder',
      'body': 'Submit marks today',
      'urgent': 'true',
    });
    expect(urgent.notificationId, 15);
    expect(urgent.title, 'URGENT Reminder');
    expect(urgent.body, 'Submit marks today');
    expect(urgent.isUrgent, isTrue);

    final fallback = incomingMessageFromData({'body': 'Plain body'});
    expect(fallback.notificationId, isNull);
    expect(fallback.title, 'School Grading Staff');
    expect(fallback.body, 'Plain body');
    expect(fallback.isUrgent, isFalse);

    final overridden = incomingMessageFromData(
      {'notificationId': '9', 'title': 'Data title', 'body': 'Data body'},
      notificationTitle: 'Notification title',
      notificationBody: 'Notification body',
    );
    expect(overridden.notificationId, 9);
    expect(overridden.title, 'Notification title');
    expect(overridden.body, 'Notification body');
  });

  test('LocalAlerts tag helpers match FCM notif_<id> convention', () {
    expect(LocalAlerts.androidTagFor(42), 'notif_42');
    expect(LocalAlerts.parseAndroidNotificationId('notif_42'), 42);
    expect(LocalAlerts.parseAndroidNotificationId('notif_7'), 7);
    expect(LocalAlerts.parseAndroidNotificationId(null), isNull);
    expect(LocalAlerts.parseAndroidNotificationId(''), isNull);
    expect(LocalAlerts.parseAndroidNotificationId('other_42'), isNull);
    expect(LocalAlerts.parseAndroidNotificationId('notif_0'), isNull);
    expect(LocalAlerts.parseAndroidNotificationId('notif_-1'), isNull);
    expect(LocalAlerts.parseAndroidNotificationId('notif_abc'), isNull);
  });
}
