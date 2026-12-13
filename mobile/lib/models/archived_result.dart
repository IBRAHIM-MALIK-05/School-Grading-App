// lib/models/archived_result.dart

import 'json_helpers.dart';

class ArchivedResultSummary {
  final int id;
  final String examName;
  final DateTime? archivedAt;
  final int archivedYear;
  final int archivedMonth;
  final String className;
  final String studentName;
  final String rollNo;
  final String? classTeacherName;
  final int totalObtained;
  final int totalMax;
  final double percentage;
  final String grade;

  const ArchivedResultSummary({
    required this.id,
    required this.examName,
    this.archivedAt,
    int? archivedYear,
    int? archivedMonth,
    required this.className,
    required this.studentName,
    required this.rollNo,
    this.classTeacherName,
    required this.totalObtained,
    required this.totalMax,
    required this.percentage,
    required this.grade,
  })  : archivedYear = archivedYear ?? 0,
        archivedMonth = archivedMonth ?? 0;

  factory ArchivedResultSummary.fromJson(Map<String, dynamic> json) {
    final dt = dateFromJson(json['archivedAt']);
    return ArchivedResultSummary(
      id: json['id'],
      examName: json['examName'] ?? '',
      archivedAt: dt,
      archivedYear: (json['archivedYear'] as num?)?.toInt() ?? dt?.year ?? 0,
      archivedMonth: (json['archivedMonth'] as num?)?.toInt() ?? dt?.month ?? 0,
      className: json['className'] ?? '',
      studentName: json['studentName'] ?? '',
      rollNo: json['rollNo'] ?? '',
      classTeacherName: json['classTeacherName'],
      totalObtained: json['totalObtained'] ?? 0,
      totalMax: json['totalMax'] ?? 0,
      percentage: (json['percentage'] as num?)?.toDouble() ?? 0.0,
      grade: json['grade'] ?? '',
    );
  }
}

class ArchivedResultMark {
  final String subjectName;
  final int maxMarks;
  final int obtained;

  const ArchivedResultMark({
    required this.subjectName,
    required this.maxMarks,
    required this.obtained,
  });

  factory ArchivedResultMark.fromJson(Map<String, dynamic> json) => ArchivedResultMark(
        subjectName: json['subjectName'] ?? '',
        maxMarks: json['maxMarks'] ?? 0,
        obtained: json['obtained'] ?? 0,
      );
}

class ArchivedResultDetail extends ArchivedResultSummary {
  final String? remarks;
  final List<ArchivedResultMark> marks;

  const ArchivedResultDetail({
    required super.id,
    required super.examName,
    super.archivedAt,
    super.archivedYear,
    super.archivedMonth,
    required super.className,
    required super.studentName,
    required super.rollNo,
    super.classTeacherName,
    required super.totalObtained,
    required super.totalMax,
    required super.percentage,
    required super.grade,
    this.remarks,
    required this.marks,
  });

  factory ArchivedResultDetail.fromJson(Map<String, dynamic> json) {
    final dt = dateFromJson(json['archivedAt']);
    return ArchivedResultDetail(
      id: json['id'],
      examName: json['examName'] ?? '',
      archivedAt: dt,
      archivedYear: (json['archivedYear'] as num?)?.toInt() ?? dt?.year ?? 0,
      archivedMonth: (json['archivedMonth'] as num?)?.toInt() ?? dt?.month ?? 0,
      className: json['className'] ?? '',
      studentName: json['studentName'] ?? '',
      rollNo: json['rollNo'] ?? '',
      classTeacherName: json['classTeacherName'],
      totalObtained: json['totalObtained'] ?? 0,
      totalMax: json['totalMax'] ?? 0,
      percentage: (json['percentage'] as num?)?.toDouble() ?? 0.0,
      grade: json['grade'] ?? '',
      remarks: json['remarks'],
      marks: listFromJson(json['marks'], ArchivedResultMark.fromJson),
    );
  }
}

class ArchivedResultsResponse {
  final List<int> years;
  final List<int> months;
  final List<String> exams;
  final List<String> classes;
  final List<ArchivedResultSummary> results;

  const ArchivedResultsResponse({
    this.years = const [],
    this.months = const [],
    required this.exams,
    required this.classes,
    required this.results,
  });

  factory ArchivedResultsResponse.fromJson(Map<String, dynamic> json) => ArchivedResultsResponse(
        years: (json['years'] as List? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        months: (json['months'] as List? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        exams: (json['exams'] as List? ?? const []).map((e) => e.toString()).toList(),
        classes: (json['classes'] as List? ?? const []).map((e) => e.toString()).toList(),
        results: listFromJson(json['results'], ArchivedResultSummary.fromJson),
      );
}
