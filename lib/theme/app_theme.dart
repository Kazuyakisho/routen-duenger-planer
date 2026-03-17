import 'package:flutter/material.dart';

class AppColors {
  static const background = Color(0xFF0C0F14);
  static const card = Color(0xFF111520);
  static const cardAlt = Color(0xFF151A26);
  static const border = Color(0xFF1E2536);
  static const borderLight = Color(0xFF2A3040);
  static const muted = Color(0xFF5A6274);
  static const textSecondary = Color(0xFF7A8294);
  static const text = Color(0xFFC8CDD8);
  static const bright = Color(0xFFF0F2F5);

  static const primary = Color(0xFFE63946);
  static const secondary = Color(0xFFF4A261);
  static const success = Color(0xFF2A9D8F);
  static const info = Color(0xFF457B9D);
  static const warning = Color(0xFFF4A261);
  static const danger = Color(0xFFE63946);

  static const tourColors = [
    Color(0xFFE63946), Color(0xFF457B9D), Color(0xFF2A9D8F),
    Color(0xFFE9C46A), Color(0xFFF4A261), Color(0xFF6A4C93),
    Color(0xFF1982C4), Color(0xFF8AC926), Color(0xFFFF595E),
    Color(0xFF6A994E), Color(0xFFBC4749), Color(0xFF5F0F40),
    Color(0xFF0B6E4F), Color(0xFFFA8334), Color(0xFF3D5A80),
    Color(0xFFEE6C4D), Color(0xFF293241), Color(0xFF06D6A0),
    Color(0xFF118AB2), Color(0xFF073B4C),
  ];

  static const dayColors = [
    Color(0xFFF4A261), Color(0xFFE63946), Color(0xFF457B9D),
    Color(0xFF2A9D8F), Color(0xFF6A4C93), Color(0xFF1982C4),
    Color(0xFF8AC926), Color(0xFFFF595E), Color(0xFF6A994E),
    Color(0xFFBC4749),
  ];

  static Color tourColor(int index) => tourColors[index % tourColors.length];
  static Color dayColor(int index) => dayColors[index % dayColors.length];
}

class AppTheme {
  static ThemeData get darkTheme => ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.primary,
      secondary: AppColors.secondary,
      surface: AppColors.card,
      error: AppColors.danger,
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      elevation: 0,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.card,
      foregroundColor: AppColors.bright,
      elevation: 0,
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: Color(0xFF0D1017),
      selectedItemColor: AppColors.primary,
      unselectedItemColor: AppColors.muted,
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: AppColors.primary,
      inactiveTrackColor: AppColors.border,
      thumbColor: AppColors.primary,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? AppColors.success : AppColors.muted),
      trackColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? AppColors.success.withValues(alpha: 0.3) : AppColors.border),
    ),
    textTheme: const TextTheme(
      headlineMedium: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.bright),
      titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.bright),
      titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text),
      bodyMedium: TextStyle(fontSize: 14, color: AppColors.text),
      bodySmall: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      labelSmall: TextStyle(fontSize: 10, color: AppColors.muted, letterSpacing: 1.5),
    ),
  );
}

String fmtKg(double value) {
  if (value >= 1000) {
    final tons = value / 1000;
    return value % 1000 == 0 ? '${tons.toInt()} t' : '${tons.toStringAsFixed(1)} t';
  }
  return '${value.toInt()} kg';
}
