import 'package:material_ui/material_ui.dart';

/// Typography scale for Ting strictly matching docs/DESIGN.md.
/// Uses locally bundled `PlusJakartaSans` and `JetBrainsMono` (100% offline).
class TingTypography {
  const TingTypography._();

  static const String uiFont = 'PlusJakartaSans';
  static const String monoFont = 'JetBrainsMono';

  static const List<FontFeature> tabularNums = [FontFeature.tabularFigures()];

  static TextStyle heroAmount(Color color) => TextStyle(
        fontFamily: uiFont,
        fontSize: 36,
        height: 42 / 36,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.08,
        fontFeatures: tabularNums,
        color: color,
      );

  static TextStyle heroPrefix(Color color) => TextStyle(
        fontFamily: uiFont,
        fontSize: 20,
        height: 24 / 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        fontFeatures: tabularNums,
        color: color,
      );

  static TextStyle screenTitle(Color color) => TextStyle(
        fontFamily: uiFont,
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.44,
        color: color,
      );

  static TextStyle sectionTitle(Color color) => TextStyle(
        fontFamily: uiFont,
        fontSize: 15,
        height: 20 / 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: color,
      );

  static TextStyle rowAmount(Color color) => TextStyle(
        fontFamily: uiFont,
        fontSize: 15,
        height: 20 / 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        fontFeatures: tabularNums,
        color: color,
      );

  static TextStyle body(Color color, {FontWeight weight = FontWeight.w500}) =>
      TextStyle(
        fontFamily: uiFont,
        fontSize: 14,
        height: 20 / 14,
        fontWeight: weight,
        letterSpacing: 0,
        color: color,
      );

  static TextStyle caption(Color color, {FontWeight weight = FontWeight.w500}) =>
      TextStyle(
        fontFamily: uiFont,
        fontSize: 12,
        height: 16 / 12,
        fontWeight: weight,
        letterSpacing: 0.12,
        fontFeatures: tabularNums,
        color: color,
      );

  static TextStyle monoLog(Color color) => TextStyle(
        fontFamily: monoFont,
        fontSize: 12,
        height: 18 / 12,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        color: color,
      );
}
