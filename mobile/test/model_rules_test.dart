// test/model_rules_test.dart
// The rules the app reads from the API JSON:
//  - a result card is complete only when every subject has a mark AND was submitted
//  - "Publish results" needs at least one subject, one student and every subject submitted
// Run:  flutter test test/model_rules_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/models/app_notification.dart';
import 'package:school_grading_app/models/assignment.dart';
import 'package:school_grading_app/models/class_tracker.dart';
import 'package:school_grading_app/models/marks_draft.dart';
import 'package:school_grading_app/models/report_card.dart';
import 'package:school_grading_app/models/submission_state.dart';

Map<String, dynamic> cardJson(List<Map<String, dynamic>> lines, {required bool isComplete}) => {
      'schoolName': 'SLS Montessori School and College',
      'classId': 2,
      'studentName': 'Sarah',
      'rollNo': '01',
      'className': 'Class 8 - B',
      'classTeacherName': 'Teacher Sania',
      'lines': lines,
      'totalObtained': 0,
      'totalMax': 380,
      'percentage': null,
      'grade': null,
      'isComplete': isComplete,
      'isPublished': false,
      'canPrint': true,
    };

Map<String, dynamic> trackerJson({required int subjects, required int students, required bool submitted}) => {
      'schoolClass': {
        'id': 2,
        'gradeName': 'Class 8',
        'section': 'B',
        'classTeacherId': 3,
        'classTeacherName': 'Teacher Sania',
        'studentCount': students,
        'isPublished': false,
        'subjects': [],
      },
      'subjects': [
        for (var i = 1; i <= subjects; i++)
          {
            'assignmentId': i,
            'teacherId': 3,
            'subjectName': 'Subject $i',
            'maxMarks': 100,
            'teacherName': 'Teacher Sania',
            'enteredCount': students,
            'studentCount': students,
            'submittedAt': submitted ? '2026-12-06T10:00:00Z' : null,
          },
      ],
      'students': [
        for (var i = 1; i <= students; i++) {'id': i, 'fullName': 'Student $i', 'rollNo': '0$i', 'classId': 2},
      ],
      'readiness': [],
    };

void main() {
  test('a saved but NOT submitted mark is a draft: card incomplete', () {
    final card = ReportCard.fromJson(cardJson([
      {'subjectName': 'English', 'maxMarks': 100, 'obtained': 85, 'isSubmitted': true},
      {'subjectName': 'Physics', 'maxMarks': 60, 'obtained': 55, 'isSubmitted': false},
      {'subjectName': 'Chemistry', 'maxMarks': 60, 'obtained': null, 'isSubmitted': false},
    ], isComplete: false));

    expect(card.isComplete, isFalse);
    expect(card.lines[0].isDraft, isFalse);
    expect(card.lines[1].isDraft, isTrue); // has a mark, not submitted
    expect(card.lines[2].isDraft, isFalse); // no mark at all = pending, not draft
    expect(card.pendingSubjects, 1);
    expect(card.draftSubjects, 1);
    expect(card.waitingMessage,
        'Incomplete: 1 subject(s) still waiting for marks, 1 subject(s) not submitted yet by the teacher.');
  });

  test('older API without isSubmitted: lines count as submitted', () {
    final card = ReportCard.fromJson(cardJson([
      {'subjectName': 'English', 'maxMarks': 100, 'obtained': null},
    ], isComplete: false));
    expect(card.lines.single.isSubmitted, isTrue);
    expect(card.waitingMessage, 'Incomplete: 1 subject(s) still waiting for marks.');
  });

  test('a class with no subjects has its own message', () {
    final card = ReportCard.fromJson(cardJson([], isComplete: false));
    expect(card.waitingMessage, 'Incomplete: no subjects are assigned to this class yet.');
  });

  test('publish needs subjects, students and every subject submitted', () {
    final ready = ClassTracker.fromJson(trackerJson(subjects: 2, students: 3, submitted: true));
    expect(ready.canPublish, isTrue);

    final noSubjects = ClassTracker.fromJson(trackerJson(subjects: 0, students: 3, submitted: true));
    expect(noSubjects.canPublish, isFalse);
    expect(noSubjects.publishHint, contains('adds subjects'));

    final noStudents = ClassTracker.fromJson(trackerJson(subjects: 2, students: 0, submitted: true));
    expect(noStudents.canPublish, isFalse);
    expect(noStudents.publishHint, contains('students are added'));

    final pending = ClassTracker.fromJson(trackerJson(subjects: 2, students: 3, submitted: false));
    expect(pending.canPublish, isFalse);
    expect(pending.publishHint, 'You can publish when every subject is submitted.');
  });

  // ---------- subject teacher: marks status ----------
  const physics = TeacherAssignment(
      id: 8, classId: 2, className: 'Class 8 - B', subjectName: 'Physics', maxMarks: 60,
      studentCount: 3, enteredCount: 0, isClassPublished: false);

  test('unsaved changes compare the boxes with the last SAVED marks', () {
    final saved = {1: 45, 2: null, 3: 7};
    expect(hasUnsavedChanges(saved, {1: '45', 2: '', 3: '07'}), isFalse); // '07' == 7
    expect(hasUnsavedChanges(saved, {1: '45', 2: '', 3: ' 7 '}), isFalse);
    expect(hasUnsavedChanges(saved, {1: '46', 2: '', 3: '7'}), isTrue);
    expect(hasUnsavedChanges(saved, {1: '45', 2: '0', 3: '7'}), isTrue); // empty -> 0
    expect(hasUnsavedChanges(saved, {1: '', 2: '', 3: '7'}), isTrue); // mark cleared
  });

  test('badge: published > unsaved > the saved state', () {
    expect(physics.marksStatus(), MarksStatus.notStarted);
    expect(physics.marksStatus(unsaved: true), MarksStatus.unsaved);
    final draft = physics.afterSave({1: 40, 2: null, 3: null}, submit: false);
    expect(draft.marksStatus(), MarksStatus.savedDraft);
    final done = physics.afterSave({1: 40, 2: 50, 3: 0}, submit: true);
    expect(done.marksStatus(), MarksStatus.finalSubmitted);
    expect(done.marksStatus(unsaved: true), MarksStatus.unsaved);
    const locked = TeacherAssignment(
        id: 8, classId: 2, className: 'Class 8 - B', subjectName: 'Physics', maxMarks: 60,
        studentCount: 3, enteredCount: 3, isClassPublished: true);
    expect(locked.marksStatus(unsaved: true), MarksStatus.published);
  });

  test('after a confirmed save: same submitted rule as the API', () {
    final when = DateTime(2026, 12, 6);
    final submitted = physics.afterSave({1: 1, 2: 2, 3: 3}, submit: true, now: when);
    expect(submitted.submittedAt, when);
    expect(submitted.enteredCount, 3);
    // a full progress save keeps the final submit
    expect(submitted.afterSave({1: 5, 2: 2, 3: 3}, submit: false).submittedAt, when);
    // clearing one box un-submits it
    final cleared = submitted.afterSave({1: 5, 2: null, 3: 3}, submit: false);
    expect(cleared.submittedAt, isNull);
    expect(cleared.marksStatus(), MarksStatus.savedDraft);
  });

  test('where a notification leads, and only to MY assignment', () {
    AppNotification n(String type, int? assignmentId) => AppNotification(
        id: 1, type: type, title: 't', message: 'm', isUrgent: false, isRead: false,
        createdAt: DateTime(2026, 12, 6), assignmentId: assignmentId);
    expect(n('class_teacher_reminder', 8).target, NotificationTarget.marksEntry);
    expect(n('class_teacher_reminder', null).target, NotificationTarget.mySubjects);
    expect(n('deadline_daily', null).target, NotificationTarget.mySubjects);
    expect(n('deadline_urgent', null).target, NotificationTarget.mySubjects);
    expect(assignmentById([physics], 8), same(physics));
    expect(assignmentById([physics], 9), isNull);
    expect(assignmentById([physics], null), isNull);
  });
}
