import 'package:material_ui/material_ui.dart';

/// Design tokens for Ting — OLED Monochromatic Calm (Dark-first + Light parity).
/// Source of truth: docs/DESIGN.md.
@immutable
class TingColors extends ThemeExtension<TingColors> {
  const TingColors({
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.borderSubtle,
    required this.borderStrong,
    required this.primary,
    required this.onPrimary,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.semanticSafe,
    required this.semanticSafeSurface,
    required this.semanticSafeBorder,
    required this.semanticWarning,
    required this.semanticWarningSurface,
    required this.semanticWarningBorder,
    required this.semanticDanger,
    required this.semanticDangerSurface,
    required this.semanticDangerBorder,
    required this.semanticInfo,
    required this.dockBackground,
    required this.chartBarInactive,
    required this.chartGridline,
  });

  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color borderSubtle;
  final Color borderStrong;
  final Color primary;
  final Color onPrimary;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color semanticSafe;
  final Color semanticSafeSurface;
  final Color semanticSafeBorder;
  final Color semanticWarning;
  final Color semanticWarningSurface;
  final Color semanticWarningBorder;
  final Color semanticDanger;
  final Color semanticDangerSurface;
  final Color semanticDangerBorder;
  final Color semanticInfo;
  final Color dockBackground;
  final Color chartBarInactive;
  final Color chartGridline;

  static const TingColors dark = TingColors(
    background: Color(0xFF0B0D0F),
    surface: Color(0xFF14171A),
    surfaceElevated: Color(0xFF1C2024),
    borderSubtle: Color(0xFF23282E),
    borderStrong: Color(0xFF323942),
    primary: Color(0xFFF4F6F8),
    onPrimary: Color(0xFF0B0D0F),
    textPrimary: Color(0xFFF4F6F8),
    textSecondary: Color(0xFF9CA3AF),
    textMuted: Color(0xFF7D8590),
    semanticSafe: Color(0xFF34D399),
    semanticSafeSurface: Color(0x1A34D399),
    semanticSafeBorder: Color(0x4234D399),
    semanticWarning: Color(0xFFFBBF24),
    semanticWarningSurface: Color(0x1AFBBF24),
    semanticWarningBorder: Color(0x47FBBF24),
    semanticDanger: Color(0xFFF87171),
    semanticDangerSurface: Color(0x1FF87171),
    semanticDangerBorder: Color(0x52F87171),
    semanticInfo: Color(0xFF94A3B8),
    dockBackground: Color(0xE014171A),
    chartBarInactive: Color(0xFF2B3138),
    chartGridline: Color(0xFF1F2429),
  );

  static const TingColors light = TingColors(
    background: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEEF0F4),
    borderSubtle: Color(0xFFE5E7EB),
    borderStrong: Color(0xFFD1D5DB),
    primary: Color(0xFF111315),
    onPrimary: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF111315),
    textSecondary: Color(0xFF525866),
    textMuted: Color(0xFF6E7685),
    semanticSafe: Color(0xFF059669),
    semanticSafeSurface: Color(0x14059669),
    semanticSafeBorder: Color(0x3D059669),
    semanticWarning: Color(0xFFD97706),
    semanticWarningSurface: Color(0x14D97706),
    semanticWarningBorder: Color(0x40D97706),
    semanticDanger: Color(0xFFDC2626),
    semanticDangerSurface: Color(0x17DC2626),
    semanticDangerBorder: Color(0x45DC2626),
    semanticInfo: Color(0xFF64748B),
    dockBackground: Color(0xEBFFFFFF),
    chartBarInactive: Color(0xFFD5DAE2),
    chartGridline: Color(0xFFECEEF2),
  );

  /// Default category accent palette (14% tinted squircle fill + 100% vector icon).
  static const Color catFoodDrink = Color(0xFFFB923C);
  static const Color catTransport = Color(0xFF38BDF8);
  static const Color catBillsUtilities = Color(0xFFFACC15);
  static const Color catSubscriptions = Color(0xFFA78BFA);
  static const Color catShopping = Color(0xFFF472B6);
  static const Color catTransferOther = Color(0xFF94A3B8);
  static const Color catIncome = Color(0xFF34D399);

  static Color fromHex(String hex) {
    final cleaned = hex.replaceFirst('#', '').trim();
    if (cleaned.length == 6) {
      return Color(int.parse('FF$cleaned', radix: 16));
    }
    if (cleaned.length == 8) {
      return Color(int.parse(cleaned, radix: 16));
    }
    return catTransferOther;
  }

  @override
  TingColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? borderSubtle,
    Color? borderStrong,
    Color? primary,
    Color? onPrimary,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? semanticSafe,
    Color? semanticSafeSurface,
    Color? semanticSafeBorder,
    Color? semanticWarning,
    Color? semanticWarningSurface,
    Color? semanticWarningBorder,
    Color? semanticDanger,
    Color? semanticDangerSurface,
    Color? semanticDangerBorder,
    Color? semanticInfo,
    Color? dockBackground,
    Color? chartBarInactive,
    Color? chartGridline,
  }) {
    return TingColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      semanticSafe: semanticSafe ?? this.semanticSafe,
      semanticSafeSurface: semanticSafeSurface ?? this.semanticSafeSurface,
      semanticSafeBorder: semanticSafeBorder ?? this.semanticSafeBorder,
      semanticWarning: semanticWarning ?? this.semanticWarning,
      semanticWarningSurface:
          semanticWarningSurface ?? this.semanticWarningSurface,
      semanticWarningBorder:
          semanticWarningBorder ?? this.semanticWarningBorder,
      semanticDanger: semanticDanger ?? this.semanticDanger,
      semanticDangerSurface:
          semanticDangerSurface ?? this.semanticDangerSurface,
      semanticDangerBorder: semanticDangerBorder ?? this.semanticDangerBorder,
      semanticInfo: semanticInfo ?? this.semanticInfo,
      dockBackground: dockBackground ?? this.dockBackground,
      chartBarInactive: chartBarInactive ?? this.chartBarInactive,
      chartGridline: chartGridline ?? this.chartGridline,
    );
  }

  @override
  TingColors lerp(ThemeExtension<TingColors>? other, double t) {
    if (other is! TingColors) return this;
    return TingColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      semanticSafe: Color.lerp(semanticSafe, other.semanticSafe, t)!,
      semanticSafeSurface:
          Color.lerp(semanticSafeSurface, other.semanticSafeSurface, t)!,
      semanticSafeBorder:
          Color.lerp(semanticSafeBorder, other.semanticSafeBorder, t)!,
      semanticWarning: Color.lerp(semanticWarning, other.semanticWarning, t)!,
      semanticWarningSurface: Color.lerp(
        semanticWarningSurface,
        other.semanticWarningSurface,
        t,
      )!,
      semanticWarningBorder:
          Color.lerp(semanticWarningBorder, other.semanticWarningBorder, t)!,
      semanticDanger: Color.lerp(semanticDanger, other.semanticDanger, t)!,
      semanticDangerSurface:
          Color.lerp(semanticDangerSurface, other.semanticDangerSurface, t)!,
      semanticDangerBorder:
          Color.lerp(semanticDangerBorder, other.semanticDangerBorder, t)!,
      semanticInfo: Color.lerp(semanticInfo, other.semanticInfo, t)!,
      dockBackground: Color.lerp(dockBackground, other.dockBackground, t)!,
      chartBarInactive:
          Color.lerp(chartBarInactive, other.chartBarInactive, t)!,
      chartGridline: Color.lerp(chartGridline, other.chartGridline, t)!,
    );
  }
}

extension TingThemeContext on BuildContext {
  TingColors get tingColors =>
      Theme.of(this).extension<TingColors>() ?? TingColors.dark;
}
