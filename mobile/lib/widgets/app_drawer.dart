// lib/widgets/app_drawer.dart
// The side menu. It shows different options for each role:
//   Admin   : Admin Panel (tabs: Users, Classes, Subjects), Manage Students
//   Teacher : My Subjects, My Class + Manage Students (only if Class Teacher)
//   VP      : School Overview
// Everyone : Change Password, Logout

import 'package:material_ui/material_ui.dart';

import '../app_portal.dart';
import '../screens/admin/previous_results_screen.dart';
import '../screens/auth/change_password_screen.dart';
import '../screens/shared/class_tracker_screen.dart';
import '../screens/shared/manage_students_screen.dart';
import '../services/current_service.dart';
import '../services/notification_center.dart';
import '../services/push_service.dart';
import '../services/theme_controller.dart';
import 'app_theme.dart';
import 'privacy_policy_dialog.dart';

class AppDrawer extends StatelessWidget {
  // Called when the user comes back from a screen opened in the menu,
  // so the home screen can reload its data (e.g. show a new user).
  final VoidCallback? onReturn;
  final String? adminHomeTitle;
  const AppDrawer({super.key, this.onReturn, this.adminHomeTitle});

  // Close the drawer, then open the screen on top of the home screen
  Future<void> _open(BuildContext context, Widget screen) async {
    Navigator.pop(context);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    onReturn?.call();
  }

  Future<void> _logout(BuildContext context) async {
    await pushService.unregisterBeforeLogout();
    notificationCenter.stop(); // no more polling for notifications
    dataService.logout();
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      goToPortalLogin(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = dataService.currentUser;
    if (user == null) return const Drawer();
    final portal = AppPortalScope.maybeOf(context)?.portal;
    final showAdminMenu = user.isAdmin && portal != AppPortal.staff && adminHomeTitle != null;
    final semantic = AppSemanticColors.of(context);

    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Header: avatar, name, Login ID and role (each on its own line)
          Container(
            color: AppColors.primary,
            padding: EdgeInsets.fromLTRB(
                16, MediaQuery.of(context).padding.top + 20, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Colors.white,
                  child: Text(
                    user.fullName.isNotEmpty ? user.fullName[0] : '?',
                    style: const TextStyle(fontSize: 24, color: AppColors.primary),
                  ),
                ),
                const SizedBox(height: 12),
                Text(user.fullName,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  user.isClassTeacher
                      ? 'Teacher • Class Teacher of ${user.classTeacherOfClassName}'
                      : user.roleLabel,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.home_outlined),
            title: Text(showAdminMenu
                ? adminHomeTitle!
                : user.isVp
                    ? 'School Overview'
                    : 'My Subjects'),
            onTap: () => Navigator.pop(context), // home is already open
          ),
          if (user.isClassTeacher)
            ListTile(
              leading: const Icon(Icons.groups_outlined),
              title: Text('My Class (${user.classTeacherOfClassName})'),
              onTap: () => _open(
                context,
                ClassTrackerScreen(
                    classId: user.classTeacherOfClassId!, isClassTeacher: true),
              ),
            ),
          // Only the Admin or a Class Teacher (for their own class) can add / delete students
          if (showAdminMenu || user.isClassTeacher)
            ListTile(
              leading: const Icon(Icons.manage_accounts_outlined),
              title: const Text('Manage Students'),
              onTap: () => _open(context, const ManageStudentsScreen()),
            ),
          if (showAdminMenu)
            ListTile(
              leading: const Icon(Icons.history_edu_outlined),
              title: const Text('Previous Results'),
              onTap: () => _open(context, const PreviousResultsTab(embedded: false)),
            ),
          if (!showAdminMenu) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Appearance',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: semantic.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: themeController,
                    builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                      key: const Key('themeModeSelector'),
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('System', maxLines: 1),
                          ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Light', maxLines: 1),
                          ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Dark', maxLines: 1),
                          ),
                        ),
                      ],
                      selected: {mode},
                      onSelectionChanged: (values) => themeController.setMode(values.first),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.password),
            title: const Text('Change Password'),
            onTap: () =>
                _open(context, const ChangePasswordScreen(forced: false)),
          ),
          if (!showAdminMenu)
            ListTile(
              key: const Key('drawerPrivacyPolicyTile'),
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Privacy Policy'),
              onTap: () {
                final parentContext = Navigator.of(context).context;
                Navigator.pop(context);
                showPrivacyPolicyDialog(parentContext);
              },
            ),
          ListTile(
            leading: Icon(Icons.logout, color: semantic.muted),
            title: const Text('Logout'),
            onTap: () => _logout(context),
          ),
        ],
      ),
    );
  }
}
