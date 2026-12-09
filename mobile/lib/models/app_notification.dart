// lib/models/app_notification.dart
// The Notification Bell (our own backend, no Firebase):
//  - AppNotification   : one message (Class Teacher reminder or automatic Result Date reminder)
//  - NotificationInbox : GET /api/notifications  { unreadCount, resultDate, daysRemaining, items }
//  - ResultDateInfo    : GET /api/settings/result-date (set by the Principal / VP)
//  - examNameFromJson  : the active exam name ("Final Term", ...); null from an older API

import 'json_helpers.dart';

// The API sends a DateOnly as "2026-12-03" (a calendar day, no time and no time zone)
DateTime? dayFromJson(dynamic value) => value == null ? null : DateTime.parse(value as String);

// 2026-12-03 -> "2026-12-03" (what the API expects)
String dayToJson(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

// The active exam name from the API. An older API (during a deployment) does not send it,
// and a blank name is treated the same way: null = do not show an exam label.
String? examNameFromJson(dynamic value) {
  if (value is! String) return null;
  final name = value.trim();
  return name.isEmpty ? null : name;
}

// "Pre-Board Exams • Result Date: Sat 28 Nov 2026"  (just the date if there is no exam name)
String examAndResultDateText(String? examName, DateTime resultDate) => examName == null
    ? 'Result Date: ${formatDay(resultDate)}'
    : '$examName • Result Date: ${formatDay(resultDate)}';

// "Sat 28 Nov 2026"
String formatDay(DateTime day) =>
    '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]} ${day.year}';

// "26 Nov, 11:58"
String formatTimestamp(DateTime t) =>
    '${t.day} ${_months[t.month - 1]}, ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

// "7 days left" / "1 day left" / "Today" / "Passed"
String daysLeftText(int? days) {
  if (days == null) return '';
  if (days < 0) return 'Passed';
  if (days == 0) return 'Today';
  return days == 1 ? '1 day left' : '$days days left';
}

// Second line of the teacher's Result Date banner.
// allSubmitted = the teacher has subjects and every one of them is submitted.
String resultDateBannerText(int days, {required bool allSubmitted}) {
  if (allSubmitted) return '${daysLeftText(days)} - all your marks are submitted.';
  if (days <= 2) return '${daysLeftText(days)} - please submit all your marks now.';
  return '${daysLeftText(days)} - set by the Principal / VP.';
}

// Where the button on a notification card takes the teacher
enum NotificationTarget {
  marksEntry, // the marks screen of the subject + class the Class Teacher asked about
  mySubjects, // the teacher home = the list of all my subjects (Result Date reminders)
  myClass, // the Class Teacher's My Class tracker (read receipts)
}

class AppNotification {
  static const classTeacherReminder = 'class_teacher_reminder';
  static const reminderReadReceipt = 'reminder_read_receipt';
  static const deadlineOneWeek = 'deadline_one_week';
  static const deadlineDaily = 'deadline_daily';
  static const deadlineUrgent = 'deadline_urgent';

  final int id;
  final String type; // class_teacher_reminder / reminder_read_receipt / deadline_*
  final String title;
  final String message;
  final bool isUrgent;
  final bool isRead;
  final DateTime? readAt;
  final DateTime createdAt;
  final String? senderName; // null = automatic reminder
  final int? assignmentId;

  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.isUrgent,
    required this.isRead,
    this.readAt,
    required this.createdAt,
    this.senderName,
    this.assignmentId,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) => AppNotification(
        id: json['id'],
        type: json['type'],
        title: json['title'],
        message: json['message'],
        isUrgent: json['isUrgent'] ?? false,
        isRead: json['isRead'] ?? false,
        readAt: dateFromJson(json['readAt']),
        createdAt: dateFromJson(json['createdAt'])!,
        senderName: json['senderName'],
        assignmentId: json['assignmentId'],
      );

  bool get isClassTeacherReminder => type == classTeacherReminder;
  bool get isReadReceipt => type == reminderReadReceipt;
  bool get isDeadline => type.startsWith('deadline_');
  bool get isRetiredDailyReminder => type == deadlineDaily;

  // A Class Teacher reminder opens its marks screen; a read receipt opens My Class;
  // everything else (Result Date reminders or removed subjects) opens My Subjects.
  NotificationTarget get target {
    if (isClassTeacherReminder && assignmentId != null) return NotificationTarget.marksEntry;
    if (isReadReceipt) return NotificationTarget.myClass;
    return NotificationTarget.mySubjects;
  }

  AppNotification markedRead({DateTime? readAt}) => AppNotification(
        id: id,
        type: type,
        title: title,
        message: message,
        isUrgent: isUrgent,
        isRead: true,
        readAt: readAt ?? this.readAt,
        createdAt: createdAt,
        senderName: senderName,
        assignmentId: assignmentId,
      );
}

// Sender-only summary of the latest reminder sent for one assignment (GET /api/notifications/sent).
class SentReminder {
  final int notificationId;
  final int? assignmentId;
  final int? classId;
  final String className;
  final String subjectName;
  final int recipientUserId;
  final String recipientName;
  final DateTime sentAt;
  final DateTime? readAt;
  final bool isRead;
  final String status; // waiting | marked_read | marks_submitted | no_longer_relevant | unknown

  const SentReminder({
    required this.notificationId,
    this.assignmentId,
    this.classId,
    required this.className,
    required this.subjectName,
    required this.recipientUserId,
    required this.recipientName,
    required this.sentAt,
    this.readAt,
    required this.isRead,
    required this.status,
  });

  factory SentReminder.fromJson(Map<String, dynamic> json) => SentReminder(
        notificationId: json['notificationId'],
        assignmentId: json['assignmentId'],
        classId: json['classId'],
        className: json['className'] ?? '',
        subjectName: json['subjectName'] ?? '',
        recipientUserId: json['recipientUserId'] ?? 0,
        recipientName: json['recipientName'] ?? '',
        sentAt: dateFromJson(json['sentAt'])!,
        readAt: dateFromJson(json['readAt']),
        isRead: json['isRead'] ?? false,
        status: json['status'] ?? 'unknown',
      );

  bool get isMarkedRead => status == 'marked_read' && readAt != null;
  bool get isWaiting => status == 'waiting';

  String get statusText {
    if (status == 'marked_read' && readAt != null) {
      return 'Marked read ${formatTimestamp(readAt!.toLocal())}';
    }
    switch (status) {
      case 'waiting':
        return 'Waiting to be marked read';
      case 'marks_submitted':
        return 'Marks submitted — reminder no longer needed';
      case 'no_longer_relevant':
        return 'Reminder no longer relevant';
      default:
        return 'Cleared (read status unknown)';
    }
  }
}

class NotificationInbox {
  final int unreadCount;
  final DateTime? resultDate;
  final int? daysRemaining;
  final String? examName; // the active exam (null = older API)
  final List<AppNotification> items;

  const NotificationInbox({
    required this.unreadCount,
    this.resultDate,
    this.daysRemaining,
    this.examName,
    required this.items,
  });

  static const empty = NotificationInbox(unreadCount: 0, items: []);

  factory NotificationInbox.fromJson(Map<String, dynamic> json) => NotificationInbox(
        unreadCount: json['unreadCount'] ?? 0,
        resultDate: dayFromJson(json['resultDate']),
        daysRemaining: json['daysRemaining'],
        examName: examNameFromJson(json['examName']),
        items: listFromJson(json['items'], AppNotification.fromJson),
      );

  /// Hides retired `deadline_daily` records (for example when talking to an older
  /// server before backend deployment) and subtracts their unread rows once.
  NotificationInbox withoutRetiredDaily() {
    if (!items.any((n) => n.isRetiredDailyReminder)) return this;
    final visible = <AppNotification>[];
    var hiddenUnread = 0;
    for (final n in items) {
      if (n.isRetiredDailyReminder) {
        if (!n.isRead) hiddenUnread++;
      } else {
        visible.add(n);
      }
    }
    final adjustedUnread = unreadCount - hiddenUnread;
    return NotificationInbox(
      unreadCount: adjustedUnread < 0 ? 0 : adjustedUnread,
      resultDate: resultDate,
      daysRemaining: daysRemaining,
      examName: examName,
      items: visible,
    );
  }
}

class ResultDateInfo {
  final DateTime? resultDate; // null = not set yet
  final int? daysRemaining;
  final DateTime today; // the school's "today" (from the server)
  final String? updatedByName;
  final String? examName; // the active exam (null = older API)
  final int marksCount; // marks already entered (renaming the exam relabels them)
  final int publishedClassCount; // classes whose results are published

  const ResultDateInfo({
    this.resultDate,
    this.daysRemaining,
    required this.today,
    this.updatedByName,
    this.examName,
    this.marksCount = 0,
    this.publishedClassCount = 0,
  });

  factory ResultDateInfo.fromJson(Map<String, dynamic> json) => ResultDateInfo(
        resultDate: dayFromJson(json['resultDate']),
        daysRemaining: json['daysRemaining'],
        today: dayFromJson(json['today'])!,
        updatedByName: json['updatedByName'],
        examName: examNameFromJson(json['examName']),
        marksCount: json['marksCount'] ?? 0,
        publishedClassCount: json['publishedClassCount'] ?? 0,
      );

  bool get isSet => resultDate != null;

  // Renaming the exam changes the label of marks / result cards that already exist
  bool get renameRelabelsExisting => marksCount > 0 || publishedClassCount > 0;
}
