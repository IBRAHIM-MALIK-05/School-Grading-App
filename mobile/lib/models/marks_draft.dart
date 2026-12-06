// lib/models/marks_draft.dart
// "Unsaved changes" on the Marks Entry screen: compares what is typed in the boxes
// with the marks the API last CONFIRMED as saved.

// One box: '' = empty (null), '07' = 7. Anything that is not a whole number gives -1
// (it cannot be a saved mark, so it always counts as a change).
int? markFromText(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  return int.tryParse(t) ?? -1;
}

// saved: studentId -> last saved mark;  typed: studentId -> text in the box
bool hasUnsavedChanges(Map<int, int?> saved, Map<int, String> typed) {
  for (final entry in typed.entries) {
    if (markFromText(entry.value) != saved[entry.key]) return true;
  }
  return false;
}
