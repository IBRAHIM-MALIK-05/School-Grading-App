// lib/services/leave_page_warning_web.dart
// Web: while enabled, a "beforeunload" listener makes the browser ask before the page
// is left (see leave_page_warning.dart). A press of the browser's Back button stays inside
// the page, so the app's own "Leave without saving?" dialog still handles that one.

import 'dart:js_interop';

@JS('addEventListener')
external void _addEventListener(JSString type, JSFunction listener);

@JS('removeEventListener')
external void _removeEventListener(JSString type, JSFunction listener);

extension type _BeforeUnloadEvent._(JSObject _) implements JSObject {
  external void preventDefault();
  external set returnValue(JSString value);
}

class LeavePageWarning {
  bool _enabled = false;

  // The same function must be given to add and to remove
  late final JSFunction _listener = ((_BeforeUnloadEvent event) {
    event.preventDefault(); // current browsers
    event.returnValue = 'You have unsaved marks.'.toJS; // older browsers (they show their own text)
  }).toJS;

  bool get enabled => _enabled;

  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    if (value) {
      _addEventListener('beforeunload'.toJS, _listener);
    } else {
      _removeEventListener('beforeunload'.toJS, _listener);
    }
  }
}

final leavePageWarning = LeavePageWarning();
