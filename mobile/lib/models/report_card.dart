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

// The saved Performance Review of a result card (POST /api/students/{id}/ai-review writes it,
// GET /api/students/{id}/report-card returns it). source: "ai" = written by the external AI model
// (synthetic demo data only), "fallback" = the school's own automated summary.
class PerformanceReview {
  static const int currentVersion = 2;

  final String text;
  final String source;
  final DateTime? updatedAt; // local time
  final String? fallbackReason; // only in the POST answer: why the automated summary was used
  final int? version; // null = older API or unversioned, 1 = pre-v2 saved review, 2 = current format
  final bool needsRefresh; // true when a saved review was written with an earlier or unknown format

  const PerformanceReview({
    required this.text,
    required this.source,
    this.updatedAt,
    this.fallbackReason,
    this.version,
    this.needsRefresh = false,
  });

  bool get isAi => source == 'ai';

  // Only reviews explicitly confirmed at currentVersion (and not flagged for refresh) may print in an official PDF.
  bool get isCurrentFormat => !needsRefresh && (version ?? 0) >= currentVersion;

  // The badge: only a real AI answer is called "AI Review"
  String get sourceLabel => isAi ? 'AI Review' : 'Automated Summary';

  factory PerformanceReview.fromJson(Map<String, dynamic> json) {
    final version = (json['aiReviewVersion'] as num?)?.toInt();
    final hasFlag = json.containsKey('aiReviewNeedsRefresh');
    // Missing both version and refresh flag (older API) = unknown format, not current.
    final needsRefresh = hasFlag
        ? json['aiReviewNeedsRefresh'] == true
        : (version == null || version < currentVersion);
    return PerformanceReview(
      text: json['aiReview'],
      source: json['aiReviewSource'] ?? 'fallback',
      updatedAt: dateFromJson(json['aiReviewUpdatedAt']),
      fallbackReason: json['fallbackReason'],
      version: version,
      needsRefresh: needsRefresh,
    );
  }

  // From a result card's JSON; null = no review saved (or an older API without the fields)
  static PerformanceReview? fromCardJson(Map<String, dynamic> json) {
    final text = json['aiReview'];
    if (text is! String || text.trim().isEmpty) return null;
    return PerformanceReview.fromJson(json);
  }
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
  final bool canWriteReview; // Class Teacher of this class, Principal / VP, Admin (false = older API)
  final String? examName; // the active exam set by the VP (null = older API)
  final DateTime? resultDate; // the Result Date set by the VP (null = not set)
  final PerformanceReview? review; // the saved Performance Review (null = none yet)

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
    this.canWriteReview = false,
    this.examName,
    this.resultDate,
    this.review,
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
        canWriteReview: json['canWriteReview'] ?? false,
        examName: examNameFromJson(json['examName']),
        resultDate: dayFromJson(json['resultDate']),
        review: PerformanceReview.fromCardJson(json),
      );

  // The same card with a newly written review
  ReportCard withReview(PerformanceReview newReview) => ReportCard(
        schoolName: schoolName,
        classId: classId,
        studentName: studentName,
        rollNo: rollNo,
        className: className,
        classTeacherName: classTeacherName,
        lines: lines,
        totalObtained: totalObtained,
        totalMax: totalMax,
        percentage: percentage,
        grade: grade,
        isComplete: isComplete,
        isPublished: isPublished,
        canPrint: canPrint,
        canWriteReview: canWriteReview,
        examName: examName,
        resultDate: resultDate,
        review: newReview,
      );

  // The same card without performance remarks (used when printing while a saved review still needs refreshing)
  ReportCard withoutReview() => ReportCard(
        schoolName: schoolName,
        classId: classId,
        studentName: studentName,
        rollNo: rollNo,
        className: className,
        classTeacherName: classTeacherName,
        lines: lines,
        totalObtained: totalObtained,
        totalMax: totalMax,
        percentage: percentage,
        grade: grade,
        isComplete: isComplete,
        isPublished: isPublished,
        canPrint: canPrint,
        canWriteReview: canWriteReview,
        examName: examName,
        resultDate: resultDate,
        review: null,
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
