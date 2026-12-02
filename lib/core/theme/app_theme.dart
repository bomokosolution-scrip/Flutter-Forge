import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';

class AppTheme {
  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final isLight = b == Brightness.light;
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.primary, brightness: b)
        .copyWith(
            secondary: AppColors.accent,
            primary: isLight ? AppColors.primary : null);
    final base = ThemeData(brightness: b, useMaterial3: true, colorScheme: scheme);
    final body = GoogleFonts.interTextTheme(base.textTheme);
    // Poppins pour les titres, Inter pour le corps
    TextStyle? h(TextStyle? s, FontWeight w) =>
        GoogleFonts.poppins(textStyle: s, fontWeight: w);
    final text = body.copyWith(
      headlineMedium: h(body.headlineMedium, FontWeight.w700),
      headlineSmall: h(body.headlineSmall, FontWeight.w700),
      titleLarge: h(body.titleLarge, FontWeight.w600),
      titleMedium: h(body.titleMedium, FontWeight.w600),
    );
    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: isLight ? AppColors.lightBg : AppColors.darkBg,
      appBarTheme: AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface)),
      inputDecorationTheme: InputDecorationTheme(
          filled: true,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              minimumSize: const Size(48, 52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
      navigationBarTheme: NavigationBarThemeData(
          height: 68,
          indicatorColor: AppColors.accent.withOpacity(0.2),
          labelTextStyle: WidgetStatePropertyAll(text.labelMedium)),
    );
  }
}
