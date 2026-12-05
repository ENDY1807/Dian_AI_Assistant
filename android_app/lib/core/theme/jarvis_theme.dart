import 'package:flutter/material.dart';

/// Semantic color palette for the JARVIS dark futuristic interface.
class JarvisColors {
  JarvisColors._();

  static const Color background = Color(0xFF05080F);
  static const Color surface = Color(0xFF0B1220);
  static const Color surfaceElevated = Color(0xFF111B2E);
  static const Color border = Color(0xFF1E2D4A);

  static const Color cyan = Color(0xFF00E5FF);
  static const Color cyanDim = Color(0xFF0097A7);
  static const Color electricBlue = Color(0xFF1E88E5);

  static const Color textPrimary = Color(0xFFE8F1FA);
  static const Color textSecondary = Color(0xFF8FA6C4);
  static const Color textMuted = Color(0xFF5A708F);

  static const Color online = Color(0xFF00E676);
  static const Color warning = Color(0xFFFFB300);
  static const Color offline = Color(0xFFFF5252);
  static const Color unconfigured = Color(0xFF64748B);
}

/// Builds the Material 3 futuristic dark theme, optimized for low-RAM devices.
class JarvisTheme {
  JarvisTheme._();

  static ThemeData build({bool lowRamMode = false}) {
    final colorScheme = const ColorScheme.dark(
      primary: JarvisColors.cyan,
      onPrimary: JarvisColors.background,
      secondary: JarvisColors.electricBlue,
      onSecondary: JarvisColors.textPrimary,
      surface: JarvisColors.surface,
      onSurface: JarvisColors.textPrimary,
      error: JarvisColors.offline,
      onError: JarvisColors.textPrimary,
      outline: JarvisColors.border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: JarvisColors.background,
      cardTheme: CardThemeData(
        color: JarvisColors.surfaceElevated,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: JarvisColors.border, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: JarvisColors.background,
        foregroundColor: JarvisColors.textPrimary,
        elevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: JarvisColors.surface,
        indicatorColor: JarvisColors.cyan.withValues(alpha: 0.16),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? JarvisColors.cyan : JarvisColors.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? JarvisColors.cyan : JarvisColors.textSecondary,
            size: 22,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: JarvisColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: JarvisColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: JarvisColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: JarvisColors.cyan, width: 1.5),
        ),
        labelStyle: const TextStyle(color: JarvisColors.textSecondary),
        hintStyle: const TextStyle(color: JarvisColors.textMuted),
      ),
      // Disable splash/page transition overhead when lowRamMode is enabled.
      pageTransitionsTheme: lowRamMode
          ? const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
              },
            )
          : null,
    );
  }
}
