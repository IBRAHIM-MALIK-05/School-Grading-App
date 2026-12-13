// lib/main.dart
// Staff entrypoint (Teachers, Class Teachers, and Principal / Vice Principal).
// Built without any Admin login or Admin dashboard screens.

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_portal.dart';
import 'models/app_user.dart';
import 'screens/auth/staff_login_screen.dart';
import 'screens/teacher/teacher_dashboard.dart';
import 'screens/vp/vp_dashboard.dart';
import 'services/current_service.dart';
import 'services/firebase_push_bridge.dart';
import 'services/local_alerts.dart';
import 'services/push_service.dart';
import 'services/theme_controller.dart';
import 'widgets/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await themeController.load();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      LocalAlerts.instance.onTap = pushService.handleAlertTap;
      await LocalAlerts.instance.ensureInitializedForAndroid();
      pushService.setBridge(
        FirebasePushBridge(),
        autoRequestPermissionOnLogin: true,
      );
      await pushService.initializeListeners();
    } catch (_) {
      // Never crash app startup if Firebase/Play Services are unavailable; inbox still works.
    }
  }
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
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, mode, _) {
        return AppPortalScope(
          portal: AppPortal.staff,
          loginBuilder: (_) => const StaffLoginScreen(),
          homeBuilder: _staffHomeFor,
          child: MaterialApp(
            title: 'School Grading App',
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(),
            darkTheme: buildDarkAppTheme(),
            themeMode: mode,
            onGenerateInitialRoutes: (_) => [
              MaterialPageRoute(builder: (_) => const StaffLoginScreen()),
            ],
            onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const StaffLoginScreen()),
            onUnknownRoute: (_) => MaterialPageRoute(builder: (_) => const StaffLoginScreen()),
          ),
        );
      },
    );
  }
}
