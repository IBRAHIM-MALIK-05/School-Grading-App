// lib/models/report_card.dart

import 'app_notification.dart' show dayFromJson, examNameFromJson;
import 'json_helpers.dart';

class ReportLine {
  final String subjectName;
  final int maxMarks;
  final int? obtained; // null = teacher has not entered it yet
  final bool isSubmitted; // false = mark saved as a draft, teacher has not made the final submit

  const ReportLine({
    required this.subjectName,
    required this.maxMarks,
    this.obtained,
    this.isSubmitted = true,
  });

  // A mark that is saved but not submitted yet (the teacher can still change it)
  bool get isDraft => obtained != null && !isSubmitted;

  factory ReportLine.fromJson(Map<String, dynamic> json) => ReportLine(
        subjectName: json['subjectName'],
        maxMarks: json['maxMarks'],
        obtained: json['obtained'],
        isSubmitted: json['isSubmitted'] ?? true,
      );
}

class ReportCard {
  final String schoolName;
  final int classId;
  final String studentName;
  final String rollNo;
  final String className;
  final String? classTeacherName;
  final List<ReportLine> lines;
  final int totalObtained;
  final int totalMax;
  final double? percentage; // null while incomplete
  final String? grade; // null while incomplete
  final bool isComplete; // every subject has a mark AND was submitted by its teacher
  final bool isPublished; // class results published by the Class Teacher
  final bool canPrint; // only the Class Teacher of this class may print / save PDF
  final String? examName; // the active exam set by the VP (null = older API)
  final DateTime? resultDate; // the Result Date set by the VP (null = not set)

  const ReportCard({
    required this.schoolName,
    required this.classId,
    required this.studentName,
    required this.rollNo,
    required this.className,
    this.classTeacherName,
    required this.lines,
    required this.totalObtained,
    required this.totalMax,
    this.percentage,
    this.grade,
    required this.isComplete,
    required this.isPublished,
    this.canPrint = false,
    this.examName,
    this.resultDate,
  });

  factory ReportCard.fromJson(Map<String, dynamic> json) => ReportCard(
        schoolName: json['schoolName'],
        classId: json['classId'],
        studentName: json['studentName'],
        rollNo: json['rollNo'],
        className: json['className'],
        classTeacherName: json['classTeacherName'],
        lines: listFromJson(json['lines'], ReportLine.fromJson),
        totalObtained: json['totalObtained'],
        totalMax: json['totalMax'],
        // JSON numbers like 85 arrive as int, so convert to double
        percentage: (json['percentage'] as num?)?.toDouble(),
        grade: json['grade'],
        isComplete: json['isComplete'],
        isPublished: json['isPublished'],
        canPrint: json['canPrint'] ?? false,
        examName: examNameFromJson(json['examName']),
        resultDate: dayFromJson(json['resultDate']),
      );

  // "PRE-BOARD EXAMS - RESULT CARD"; just "RESULT CARD" if the API sent no exam name
  String get examTitle => examName == null ? 'RESULT CARD' : '${examName!.toUpperCase()} - RESULT CARD';

  // Subjects with no mark yet
  int get pendingSubjects => lines.where((l) => l.obtained == null).length;

  // Subjects with a mark that is not submitted yet
  int get draftSubjects => lines.where((l) => l.isDraft).length;

  // Why the card is not complete yet (shown on screen and on the PDF)
  String get waitingMessage {
    if (lines.isEmpty) return 'Incomplete: no subjects are assigned to this class yet.';
    final parts = <String>[
      if (pendingSubjects > 0) '$pendingSubjects subject(s) still waiting for marks',
      if (draftSubjects > 0) '$draftSubjects subject(s) not submitted yet by the teacher',
    ];
    if (parts.isEmpty) return 'Incomplete.';
    return 'Incomplete: ${parts.join(', ')}.';
  }
}
