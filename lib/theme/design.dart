import 'package:flutter/material.dart';

/// Design tokens from the Expenses app (spacing, radii, brand and surface colours).
class AppDesign {
  AppDesign._();

  // Spacing
  static const double screenH = 12;
  static const double screenV = 16;
  static const double section = 24;
  static const double element = 16;
  static const double small = 8;
  static const double tiny = 4;
  static const double cardPadding = 16;

  // Radii
  static const double cardRadius = 24;
  static const double itemRadius = 16;

  /// Fully rounded search bars and the message composer.
  static const double pillRadius = 28;
  static const double buttonRadius = 12;
  static const double smallRadius = 8;
  static const double sheetRadius = 28;

  // Brand
  static const Color primary = Color(0xFF2563EB);
  static const Color primaryDark = Color(0xFF3B82F6);
  static const Color secondary = Color(0xFF6366F1);
  static const Color secondaryDark = Color(0xFF818CF8);

  // Light
  static const Color textPrimary = Color(0xFF1E293B);
  // 5.4:1 on the grey page behind grouped lists, 5.9:1 on white: WCAG AA (4.5:1) everywhere
  // secondary text sits, including straight on the page (group headings).
  static const Color textSecondary = Color(0xFF56657A);
  // Tertiary text (timestamps, hints) meets WCAG AA 4.5:1 on the surfaces. Lighter than this
  // fails, so in light mode it matches textSecondary. Borders keep the softer [outlineLight].
  static const Color textTertiary = Color(0xFF56657A);
  static const Color outlineLight = Color(0xFF94A3B8);
  static const Color surface = Color(0xFFF8FAFC);
  static const Color surfaceElevated = Colors.white;
  static const Color border = Color(0xFFE2E8F0);

  // Dark
  static const Color darkTextPrimary = Color(0xFFF3F3F3);
  static const Color darkTextSecondary = Color(0xFFA0A0A0);
  static const Color darkTextTertiary = Color(0xFF8A8A8A);
  static const Color outlineDark = Color(0xFF707070);
  static const Color darkSurface = Color(0xFF121212);
  static const Color darkSurfaceElevated = Color(0xFF1E1E1E);
  static const Color darkContainerHigh = Color(0xFF282828);
  static const Color darkBorder = Color(0xFF2E2E2E);

  // Semantic
  // Red 800: 5.6:1 on white, 5.1:1 on the grey page, so error lines ("Not sent · Tap to retry")
  // are readable. Red 500 was 3.8:1.
  static const Color error = Color(0xFFC62828);
  static const Color errorDark = Color(0xFFF87171);
  // Emerald 700: white on it is 5.5:1 (the "Paid" button); emerald 500 was 2.5:1.
  static const Color success = Color(0xFF047857);
  static const Color successDark = Color(0xFF34D399);
  // Amber 700: amber 500 (#F59E0B) is only ~2:1 on white, too faint for small text and the
  // date tiles; this is ~5:1 on white and ~5.7:1 on its own 14% tint.
  static const Color warning = Color(0xFFB45309);
  static const Color warningDark = Color(0xFFFBBF24);

  static const String font = 'Inter';
}

/// Text and border colours for the current theme: the Expenza values, or ones taken from the
/// wallpaper scheme when Material You colours are on (so greys match the tinted surfaces).
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({required this.textSecondary, required this.textTertiary, required this.border});
  final Color textSecondary, textTertiary, border;

  @override
  AppTokens copyWith({Color? textSecondary, Color? textTertiary, Color? border}) => AppTokens(
    textSecondary: textSecondary ?? this.textSecondary,
    textTertiary: textTertiary ?? this.textTertiary,
    border: border ?? this.border,
  );

  @override
  bool operator ==(Object other) =>
      other is AppTokens &&
      other.textSecondary == textSecondary &&
      other.textTertiary == textTertiary &&
      other.border == border;

  @override
  int get hashCode => Object.hash(textSecondary, textTertiary, border);

  @override
  AppTokens lerp(AppTokens? other, double t) => other == null
      ? this
      : AppTokens(
          textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
          textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
          border: Color.lerp(border, other.border, t)!,
        );
}

/// Colours that the Material scheme doesn't name.
extension AppColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  AppTokens? get _tokens => Theme.of(this).extension<AppTokens>();
  Color get textSecondary => _tokens?.textSecondary ?? (isDark ? AppDesign.darkTextSecondary : AppDesign.textSecondary);
  Color get textTertiary => _tokens?.textTertiary ?? (isDark ? AppDesign.darkTextTertiary : AppDesign.textTertiary);
  Color get border => _tokens?.border ?? (isDark ? AppDesign.darkBorder : AppDesign.border);
  Color get success => isDark ? AppDesign.successDark : AppDesign.success;
  Color get warning => isDark ? AppDesign.warningDark : AppDesign.warning;
  Color get danger => isDark ? AppDesign.errorDark : AppDesign.error;

  /// Text / icons on a solid [success] or [danger] fill: dark mode's pastel fills need black.
  Color get onSuccess => isDark ? Colors.black : Colors.white;
  Color get onDanger => isDark ? Colors.black : Colors.white;
  Color get card => colors.surfaceContainerLowest;

  /// Expenses card: elevated surface, 1 px border, radius 24.
  BoxDecoration cardDecoration({double radius = AppDesign.cardRadius, Color? color}) => BoxDecoration(
    color: color ?? card,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: border),
  );
}
