import 'package:material_ui/material_ui.dart';

/// Theme "أخضر النخلة" (palm green).
class AppColors {
  AppColors._();

  static const primary = Color(0xFF2F5D3A);
  static const background = Color(0xFFEEF3EC);
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1F2D22);
  static const muted = Color(0xFF6C7C6E);
  static const accent = Color(0xFFC9962B);
  static const positive = Color(0xFF2F7D45);
  static const negative = Color(0xFFB5452F);
}

const String appFontFamily = 'Cairo';

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    secondary: AppColors.accent,
    onSecondary: Colors.white,
    surface: AppColors.card,
    onSurface: AppColors.ink,
    error: AppColors.negative,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: appFontFamily,
    scaffoldBackgroundColor: AppColors.background,
  );

  final radius = BorderRadius.circular(16);

  return base.copyWith(
    textTheme: base.textTheme
        .apply(
          fontFamily: appFontFamily,
          bodyColor: AppColors.ink,
          displayColor: AppColors.ink,
        )
        .copyWith(
          // TextField/TextFormField input text reads bodyLarge (M3) or
          // titleMedium (older); both are 20sp bold.
          bodyLarge: inputTextStyle,
          titleMedium: inputTextStyle,
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontFamily: appFontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 1,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.card,
      labelStyle: const TextStyle(
        fontFamily: appFontFamily,
        fontSize: 16,
        color: AppColors.muted,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: radius),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: AppColors.muted),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.primary,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 52),
        textStyle: const TextStyle(
          fontFamily: appFontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.accent,
      foregroundColor: Colors.white,
    ),
  );
}

/// Style for text typed into fields: 20sp bold. Wired into the theme via
/// textTheme.bodyLarge/titleMedium in [buildTheme].
const TextStyle inputTextStyle = TextStyle(
  fontFamily: appFontFamily,
  fontSize: 20,
  fontWeight: FontWeight.w700,
  color: AppColors.ink,
);
