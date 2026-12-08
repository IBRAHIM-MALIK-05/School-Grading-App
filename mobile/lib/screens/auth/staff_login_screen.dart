// lib/screens/auth/staff_login_screen.dart
// Staff entrypoint login (main.dart): Teachers and Principal / Vice Principal only.

import 'package:flutter/material.dart';

import '../../app_portal.dart';
import '../../widgets/app_theme.dart';
import 'portal_login_form.dart';

class StaffLoginScreen extends StatelessWidget {
  final String? initialError;
  const StaffLoginScreen({super.key, this.initialError});

  @override
  Widget build(BuildContext context) {
    return PortalLoginForm(
      portal: AppPortal.staff,
      headerIcon: Icons.school,
      badgeIcon: Icons.groups_outlined,
      badgeText: 'Teacher / Vice Principal Login',
      accentColor: AppColors.primary,
      idLabel: 'Login ID',
      idHint: 'e.g. sania@school.com',
      buttonLabel: 'Login',
      buttonIcon: Icons.login,
      showForgotPassword: true,
      initialError: initialError,
    );
  }
}
