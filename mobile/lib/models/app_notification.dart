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
}

class AppNotification {
  static const classTeacherReminder = 'class_teacher_reminder';

  final int id;
  final String type; // class_teacher_reminder / deadline_one_week / deadline_daily / deadline_urgent
  final String title;
  final String message;
  final bool isUrgent;
  final bool isRead;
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
        createdAt: dateFromJson(json['createdAt'])!,
        senderName: json['senderName'],
        assignmentId: json['assignmentId'],
      );

  bool get isClassTeacherReminder => type == classTeacherReminder;
  bool get isDeadline => type.startsWith('deadline_');

  // A Class Teacher reminder opens its marks screen; everything else (Result Date reminders,
  // or a reminder whose subject + class was removed) opens the list of my subjects.
  NotificationTarget get target => isClassTeacherReminder && assignmentId != null
      ? NotificationTarget.marksEntry
      : NotificationTarget.mySubjects;

  AppNotification markedRead() => AppNotification(
        id: id,
        type: type,
        title: title,
        message: message,
        isUrgent: isUrgent,
        isRead: true,
        createdAt: createdAt,
        senderName: senderName,
        assignmentId: assignmentId,
      );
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
