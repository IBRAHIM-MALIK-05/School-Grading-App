// lib/app_portal.dart
// Defines which separate build is running (Staff app vs Admin Dashboard) without
// importing any role-specific dashboard screen, so the Staff and Admin entrypoints
// never pull each other's code into compiled release bundles.

import 'package:material_ui/material_ui.dart';

import 'models/app_user.dart';
import 'screens/auth/change_password_screen.dart';
import 'services/current_service.dart';

enum AppPortal { staff, admin }

class AppPortalScope extends InheritedWidget {
  final AppPortal portal;
  final WidgetBuilder loginBuilder;
  final Widget Function(AppUser user) homeBuilder;

  const AppPortalScope({
    super.key,
    required this.portal,
    required this.loginBuilder,
    required this.homeBuilder,
    required super.child,
  });

  static AppPortalScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppPortalScope>();

  static AppPortalScope of(BuildContext context) {
    final scope = maybeOf(context);
    if (scope == null) {
      throw StateError('AppPortalScope must wrap the application.');
    }
    return scope;
  }

  @override
  bool updateShouldNotify(AppPortalScope oldWidget) => portal != oldWidget.portal;
}

void goToPortalLogin(BuildContext context) {
  final scope = AppPortalScope.of(context);
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: scope.loginBuilder),
    (_) => false,
  );
}

void goToPortalHome(BuildContext context, AppUser user) {
  final scope = AppPortalScope.of(context);
  final wrongRole =
      (scope.portal == AppPortal.staff && user.isAdmin) ||
      (scope.portal == AppPortal.admin && !user.isAdmin);
  if (wrongRole) {
    dataService.logout();
    goToPortalLogin(context);
    return;
  }

  final Widget next = user.mustChangePassword
      ? const ChangePasswordScreen(forced: true)
      : scope.homeBuilder(user);

  // pushAndRemoveUntil = Back button cannot return to Login or Forced Change Password
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: (_) => next),
    (_) => false,
  );
}
