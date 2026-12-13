// lib/main_admin.dart
// Dedicated Admin Dashboard entrypoint (school PC).
// Built without Teacher or Vice Principal dashboards.

import 'package:material_ui/material_ui.dart';

import 'app_portal.dart';
import 'models/app_user.dart';
import 'screens/admin/admin_home_screen.dart';
import 'screens/auth/admin_login_screen.dart';
import 'services/current_service.dart';
import 'widgets/app_theme.dart';

void main() {
  runApp(const AdminApp());
}

Widget _adminHomeFor(AppUser user) {
  if (!user.isAdmin) {
    dataService.logout();
    return const AdminLoginScreen(
      initialError: 'This dashboard is for Admins only. Please use the Staff app.',
    );
  }
  return const AdminHomeScreen();
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPortalScope(
      portal: AppPortal.admin,
      loginBuilder: (_) => const AdminLoginScreen(),
      homeBuilder: _adminHomeFor,
      child: MaterialApp(
        title: 'School Grading Admin',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
        ],
        onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
        onUnknownRoute: (_) => MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
      ),
    );
  }
}
