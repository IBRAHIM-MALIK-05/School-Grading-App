// lib/main.dart
// Staff entrypoint (Teachers, Class Teachers, and Principal / Vice Principal).
// Built without any Admin login or Admin dashboard screens.

import 'package:flutter/material.dart';

import 'app_portal.dart';
import 'models/app_user.dart';
import 'screens/auth/staff_login_screen.dart';
import 'screens/teacher/teacher_dashboard.dart';
import 'screens/vp/vp_dashboard.dart';
import 'services/current_service.dart';
import 'widgets/app_theme.dart';

void main() {
  runApp(const StaffApp());
}

typedef MyApp = StaffApp;

Widget _staffHomeFor(AppUser user) {
  if (user.isAdmin) {
    dataService.logout();
    return const StaffLoginScreen(
      initialError: 'This is an Admin account. Please use the Admin Dashboard.',
    );
  }
  if (user.isVp) return const VpDashboard();
  return const TeacherDashboard();
}

class StaffApp extends StatelessWidget {
  const StaffApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPortalScope(
      portal: AppPortal.staff,
      loginBuilder: (_) => const StaffLoginScreen(),
      homeBuilder: _staffHomeFor,
      child: MaterialApp(
        title: 'School Grading App',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute(builder: (_) => const StaffLoginScreen()),
        ],
        onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const StaffLoginScreen()),
        onUnknownRoute: (_) => MaterialPageRoute(builder: (_) => const StaffLoginScreen()),
      ),
    );
  }
}
