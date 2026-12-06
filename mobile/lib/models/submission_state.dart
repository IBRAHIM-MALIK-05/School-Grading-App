// lib/models/submission_state.dart
// The 3 states a subject's marks can be in for one class (as the API stores them),
// and the 5 words a SUBJECT TEACHER sees on a badge.

enum SubmissionState { notUploaded, inProgress, submitted }

// Works out the state from simple numbers.
SubmissionState submissionStateFrom({
  required int enteredCount,
  required int studentCount,
  required DateTime? submittedAt,
}) {
  if (submittedAt != null) return SubmissionState.submitted;
  if (enteredCount == 0) return SubmissionState.notUploaded;
  return SubmissionState.inProgress;
}

// The subject teacher's badge. Each one has its own word AND icon (not only a colour):
//   notStarted     - no mark saved yet
//   unsaved        - marks were typed on this screen but not saved yet (Marks Entry only)
//   savedDraft     - some marks saved, not final submitted
//   finalSubmitted - final submitted, the Class Teacher can see the marks
//   published      - the Class Teacher published the results: marks are locked
enum MarksStatus { notStarted, unsaved, savedDraft, finalSubmitted, published }
