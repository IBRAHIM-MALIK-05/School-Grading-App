// lib/services/theme_controller.dart
// Persists the Staff app's Light / Dark / System theme preference.

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeController extends ValueNotifier<ThemeMode> {
  static const storageKey = 'staff_theme_mode';

  ThemeController([super.initial = ThemeMode.system]);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      value = _decode(prefs.getString(storageKey));
    } catch (_) {
      // Keep default ThemeMode.system if storage is unavailable.
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (value != mode) {
      value = mode;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, _encode(mode));
    } catch (_) {
      // UI still updates in memory even if persistence fails.
    }
  }

  @visibleForTesting
  void resetForTest([ThemeMode mode = ThemeMode.system]) {
    value = mode;
  }

  static ThemeMode _decode(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  static String _encode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
}

final themeController = ThemeController();
