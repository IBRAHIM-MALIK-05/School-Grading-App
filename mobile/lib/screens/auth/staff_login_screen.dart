// lib/screens/auth/staff_login_screen.dart
// Staff entrypoint login (main.dart): Teachers and Principal / Vice Principal only.

import 'package:material_ui/material_ui.dart';

import '../../app_portal.dart';
import '../../widgets/app_theme.dart';
import 'portal_login_form.dart';

class StaffLoginScreen extends StatelessWidget {
  final String? initialError;
  const StaffLoginScreen({super.key, this.initialError});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return PortalLoginForm(
      portal: AppPortal.staff,
      headerIcon: Icons.school,
      headerWidget: Center(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: semantic.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(19),
            child: Image.asset(
              'assets/icon/school_grading_staff_play_store_512.png',
              key: const Key('staffBrandLogo'),
              width: 88,
              height: 88,
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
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
