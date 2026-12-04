/// Centralized Material 3 design system and semantic color tokens.
///
/// Responsibility: Isolates light/dark [ThemeData] definitions and citator
/// status colors from screen widgets so visual styling stays consistent and
/// maintainable across the entire app.
library;

import 'package:flutter/material.dart';

import '../models/legal_case.dart';

/// Material 3 light and dark theme factory tuned for long-form legal reading.
class AppTheme {
  static const Color judicialNavy = Color(0xFF1B365D);
  static const Color antiqueGold = Color(0xFFC59B27);
  static const Color parchmentSurface = Color(0xFFF8F7F4);

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: judicialNavy,
      secondary: antiqueGold,
      brightness: Brightness.light,
      surface: parchmentSurface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: parchmentSurface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: parchmentSurface,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.65)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4F7AC7),
      secondary: antiqueGold,
      brightness: Brightness.dark,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  /// Returns a semantic badge color for [status] adapted to [brightness].
  static Color statusColor(GoodLawStatus status, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return switch (status) {
      GoodLawStatus.goodLaw =>
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
      GoodLawStatus.modified =>
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      GoodLawStatus.abandoned =>
        isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
      GoodLawStatus.caution =>
        isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C),
    };
  }
}
