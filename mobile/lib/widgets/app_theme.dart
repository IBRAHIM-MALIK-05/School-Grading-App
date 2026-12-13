// lib/widgets/app_theme.dart
// Light & dark themes and semantic surface/text colors in one place.

import 'package:material_ui/material_ui.dart';

class AppColors {
  static const primary = Color(0xFF142D4E); // navy (brand primary)
  static const background = Color(0xFFF2F5F9); // light grey-blue
  static const success = Color(0xFF2E7D32); // green
  static const warning = Color(0xFFEF6C00); // orange
  static const danger = Color(0xFFC62828); // red
  static const unsaved = Color(0xFF6A1B9A); // purple: marks typed but not saved yet
  static const muted = Colors.black54;
}

@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  final Color accent;
  final Color surfaceCard;
  final Color surfaceSubtle;
  final Color border;
  final Color muted;
  final Color success;
  final Color warning;
  final Color danger;
  final Color unsaved;
  final Color infoSurface;
  final Color successSurface;
  final Color warningSurface;
  final Color dangerSurface;
  final Color unsavedSurface;
  final Color noteSurface;

  const AppSemanticColors({
    required this.accent,
    required this.surfaceCard,
    required this.surfaceSubtle,
    required this.border,
    required this.muted,
    required this.success,
    required this.warning,
    required this.danger,
    required this.unsaved,
    required this.infoSurface,
    required this.successSurface,
    required this.warningSurface,
    required this.dangerSurface,
    required this.unsavedSurface,
    required this.noteSurface,
  });

  static const light = AppSemanticColors(
    accent: Color(0xFF142D4E),
    surfaceCard: Colors.white,
    surfaceSubtle: Color(0xFFF2F5F9),
    border: Color(0xFFE1E7EF),
    muted: Color(0xFF5A6577),
    success: Color(0xFF2E7D32),
    warning: Color(0xFFEF6C00),
    danger: Color(0xFFC62828),
    unsaved: Color(0xFF6A1B9A),
    infoSurface: Color(0xFFEAF2FC),
    successSurface: Color(0xFFE8F5E9),
    warningSurface: Color(0xFFFFF3E0),
    dangerSurface: Color(0xFFFFEBEE),
    unsavedSurface: Color(0xFFF3E5F5),
    noteSurface: Color(0xFFEEF3FA),
  );

  static const dark = AppSemanticColors(
    accent: Color(0xFF7EB3FF),
    surfaceCard: Color(0xFF161D27),
    surfaceSubtle: Color(0xFF1B2431),
    border: Color(0xFF283344),
    muted: Color(0xFFA4B0C2),
    success: Color(0xFF66BB6A),
    warning: Color(0xFFFFB74D),
    danger: Color(0xFFEF5350),
    unsaved: Color(0xFFCE93D8),
    infoSurface: Color(0xFF18273A),
    successSurface: Color(0xFF162B1D),
    warningSurface: Color(0xFF2F2415),
    dangerSurface: Color(0xFF341B1E),
    unsavedSurface: Color(0xFF2A1C33),
    noteSurface: Color(0xFF1D2634),
  );

  static AppSemanticColors of(BuildContext context) {
    final ext = Theme.of(context).extension<AppSemanticColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Resolves a legacy [AppColors] constant into the active theme's readable color.
  Color resolveStatus(Color rawColor) {
    if (rawColor == AppColors.primary) return accent;
    if (rawColor == AppColors.success) return success;
    if (rawColor == AppColors.warning) return warning;
    if (rawColor == AppColors.danger) return danger;
    if (rawColor == AppColors.unsaved) return unsaved;
    if (rawColor == AppColors.muted) return muted;
    return rawColor;
  }

  @override
  AppSemanticColors copyWith({
    Color? accent,
    Color? surfaceCard,
    Color? surfaceSubtle,
    Color? border,
    Color? muted,
    Color? success,
    Color? warning,
    Color? danger,
    Color? unsaved,
    Color? infoSurface,
    Color? successSurface,
    Color? warningSurface,
    Color? dangerSurface,
    Color? unsavedSurface,
    Color? noteSurface,
  }) {
    return AppSemanticColors(
      accent: accent ?? this.accent,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      muted: muted ?? this.muted,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      unsaved: unsaved ?? this.unsaved,
      infoSurface: infoSurface ?? this.infoSurface,
      successSurface: successSurface ?? this.successSurface,
      warningSurface: warningSurface ?? this.warningSurface,
      dangerSurface: dangerSurface ?? this.dangerSurface,
      unsavedSurface: unsavedSurface ?? this.unsavedSurface,
      noteSurface: noteSurface ?? this.noteSurface,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      accent: Color.lerp(accent, other.accent, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      unsaved: Color.lerp(unsaved, other.unsaved, t)!,
      infoSurface: Color.lerp(infoSurface, other.infoSurface, t)!,
      successSurface: Color.lerp(successSurface, other.successSurface, t)!,
      warningSurface: Color.lerp(warningSurface, other.warningSurface, t)!,
      dangerSurface: Color.lerp(dangerSurface, other.dangerSurface, t)!,
      unsavedSurface: Color.lerp(unsavedSurface, other.unsavedSurface, t)!,
      noteSurface: Color.lerp(noteSurface, other.noteSurface, t)!,
    );
  }
}

ThemeData buildAppTheme() {
  const s = AppSemanticColors.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    surface: s.surfaceCard,
    onSurface: const Color(0xFF17202E),
    outlineVariant: s.border,
  );

  return _buildTheme(
    scheme: scheme,
    semantic: s,
    scaffoldBackground: AppColors.background,
    appBarBackground: AppColors.primary,
    appBarForeground: Colors.white,
  );
}

ThemeData buildDarkAppTheme() {
  const s = AppSemanticColors.dark;
  const scaffold = Color(0xFF0E131B);
  const appBar = Color(0xFF121B28);
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.dark,
  ).copyWith(
    primary: s.accent,
    onPrimary: const Color(0xFF0A192F),
    surface: s.surfaceCard,
    onSurface: const Color(0xFFE9EEF6),
    surfaceContainerLow: s.surfaceCard,
    surfaceContainer: s.surfaceSubtle,
    outlineVariant: s.border,
  );

  return _buildTheme(
    scheme: scheme,
    semantic: s,
    scaffoldBackground: scaffold,
    appBarBackground: appBar,
    appBarForeground: const Color(0xFFF3F6FB),
  );
}

ThemeData _buildTheme({
  required ColorScheme scheme,
  required AppSemanticColors semantic,
  required Color scaffoldBackground,
  required Color appBarBackground,
  required Color appBarForeground,
}) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffoldBackground,
    appBarTheme: AppBarTheme(
      backgroundColor: appBarBackground,
      foregroundColor: appBarForeground,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
    cardTheme: CardThemeData(
      color: semantic.surfaceCard,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: semantic.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: semantic.surfaceCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: semantic.surfaceCard,
      surfaceTintColor: Colors.transparent,
    ),
    dividerTheme: DividerThemeData(
      color: semantic.border,
      thickness: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: semantic.surfaceSubtle,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: semantic.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        side: BorderSide(color: semantic.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    extensions: <ThemeExtension<dynamic>>[semantic],
  );
}
