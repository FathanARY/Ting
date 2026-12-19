import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'ting_colors.dart';
import 'ting_typography.dart';

/// Builds Material 3 themes for Ting (OLED Dark default + Light parity).
class TingTheme {
  const TingTheme._();

  static ThemeData dark() => _build(Brightness.dark, TingColors.dark);
  static ThemeData light() => _build(Brightness.light, TingColors.light);

  static ThemeData _build(Brightness brightness, TingColors c) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      secondary: c.surfaceElevated,
      onSecondary: c.textPrimary,
      error: c.semanticDanger,
      onError: c.onPrimary,
      surface: c.surface,
      onSurface: c.textPrimary,
      outline: c.borderSubtle,
      outlineVariant: c.borderStrong,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: TingTypography.uiFont,
      scaffoldBackgroundColor: c.background,
      colorScheme: colorScheme,
      extensions: [c],
      splashFactory: NoSplash.splashFactory,
      highlightColor: c.surfaceElevated.withValues(alpha: 0.45),
      dividerColor: c.borderSubtle,
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: c.background,
              )
            : SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: c.background,
              ),
        titleTextStyle: TingTypography.screenTitle(c.textPrimary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Colors.black.withValues(alpha: 0.65),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          side: BorderSide(color: c.borderSubtle, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceElevated,
        hintStyle: TingTypography.body(c.textMuted),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.borderSubtle, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.borderSubtle, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.borderStrong, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceElevated,
        contentTextStyle: TingTypography.body(c.textPrimary),
        actionTextColor: c.semanticSafe,
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.borderSubtle, width: 1),
        ),
      ),
    );
  }
}
