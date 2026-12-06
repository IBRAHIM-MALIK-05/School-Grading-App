// lib/services/leave_page_warning.dart
// The browser's own "Leave site? Changes you made may not be saved." question.
//
// The app's "Leave without saving?" dialog covers the app bar Back button, Android Back,
// back gestures and a press of the browser's Back button. It cannot see the whole PAGE
// being left: jumping several pages back from the browser's history list, reloading, or
// closing the tab. While `leavePageWarning.enabled` is true, the browser asks first in
// those cases. On phones and in tests there is no page to leave, so only the flag is kept.

export 'leave_page_warning_stub.dart' if (dart.library.js_interop) 'leave_page_warning_web.dart';
