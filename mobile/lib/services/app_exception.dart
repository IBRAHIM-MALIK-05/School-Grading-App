// lib/services/app_exception.dart
// One error type for the whole app.
// statusCode follows HTTP: 400 bad input, 401 not logged in / wrong password,
// 403 not allowed, 404 not found, 409 conflict (e.g. class is locked).
// 0 = no answer from the server (API off / no internet / timeout).
// ApiDataService turns every failed request into one of these,
// so all screens show errors the same way.

class AppException implements Exception {
  final int statusCode;
  final String message;
  // The API's machine-readable reason, when it sends one, e.g. "reviewInputsChanged" or "examChanged"
  final String? code;

  AppException(this.statusCode, this.message, {this.code});

  @override
  String toString() => message;
}

// 409 "examChanged": the active exam is no longer the one the user saw. From a FINAL marks
// submission (the Principal / VP renamed it meanwhile) or from the VP's own rename (another VP
// session renamed it first). The API saved nothing. currentExamName = the active exam now.
class ExamChangedException extends AppException {
  final String currentExamName;

  ExamChangedException(String message, this.currentExamName) : super(409, message, code: 'examChanged');

  // The API's answer { "message": ..., "code": "examChanged", "examName": "<current>" } with 409;
  // null for any other answer (e.g. the 409 "Marks are locked" or "saved at the same moment")
  static ExamChangedException? fromResponse(int statusCode, Object? body, String message) {
    if (statusCode != 409 || body is! Map) return null;
    final current = body['examName'];
    if (body['code'] != 'examChanged' || current is! String || current.trim().isEmpty) return null;
    return ExamChangedException(message, current.trim());
  }
}

// 409 "resultDateChanged": another Principal / VP session changed the Result Date after this
// screen loaded it. The API saved nothing. currentDate = the Result Date now (null = not set).
class ResultDateChangedException extends AppException {
  final DateTime? currentDate;

  ResultDateChangedException(String message, this.currentDate) : super(409, message, code: 'resultDateChanged');

  // { "message": ..., "code": "resultDateChanged", "resultDate": "2026-12-21" | null } with 409; else null
  static ResultDateChangedException? fromResponse(int statusCode, Object? body, String message) {
    if (statusCode != 409 || body is! Map || body['code'] != 'resultDateChanged') return null;
    final current = body['resultDate'];
    if (current == null) return ResultDateChangedException(message, null);
    final day = current is String ? DateTime.tryParse(current) : null;
    return day == null ? null : ResultDateChangedException(message, day); // unreadable: a plain AppException
  }
}
