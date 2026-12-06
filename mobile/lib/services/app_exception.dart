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

  AppException(this.statusCode, this.message);

  @override
  String toString() => message;
}

// 409 from a FINAL marks submission: the active exam is no longer the one the teacher reviewed
// (the Principal / VP renamed it). The API saved nothing. currentExamName = the active exam now.
class ExamChangedException extends AppException {
  final String currentExamName;

  ExamChangedException(String message, this.currentExamName) : super(409, message);

  // The API's answer { "message": ..., "code": "examChanged", "examName": "<current>" } with 409;
  // null for any other answer (e.g. the 409 "Marks are locked" or "saved at the same moment")
  static ExamChangedException? fromResponse(int statusCode, Object? body, String message) {
    if (statusCode != 409 || body is! Map) return null;
    final current = body['examName'];
    if (body['code'] != 'examChanged' || current is! String || current.trim().isEmpty) return null;
    return ExamChangedException(message, current.trim());
  }
}
