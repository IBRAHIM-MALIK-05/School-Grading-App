// lib/screens/auth/admin_login_screen.dart
// Dedicated Admin Dashboard login (main_admin.dart): Admins only.

import 'package:material_ui/material_ui.dart';

import '../../app_portal.dart';
import '../../widgets/app_theme.dart';
import 'portal_login_form.dart';

class AdminLoginScreen extends StatelessWidget {
  final String? initialError;
  const AdminLoginScreen({super.key, this.initialError});

  @override
  Widget build(BuildContext context) {
    return PortalLoginForm(
      portal: AppPortal.admin,
      headerIcon: Icons.admin_panel_settings,
      headerWidget: Center(
        child: Image.asset(
          'assets/icon/admin/school_grading_admin_192.png',
          key: const Key('adminBrandLogo'),
          width: 92,
          height: 92,
          fit: BoxFit.contain,
        ),
      ),
      badgeIcon: Icons.shield_outlined,
      badgeText: 'Admin Login',
      accentColor: AppColors.primary,
      idLabel: 'Admin Login ID',
      idHint: 'e.g. admin@school.com',
      buttonLabel: 'Login to Admin Dashboard',
      buttonIcon: Icons.admin_panel_settings,
      subtitle: 'School office administration',
      desktopCard: true,
      showForgotPassword: false,
      autofocusId: true,
      initialError: initialError,
    );
  }
}
