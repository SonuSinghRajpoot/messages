import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';

/// Expenses theme (explicit colour schemes, Inter, flat bordered cards), with an optional
/// wallpaper seed for Material You colours.
class AppTheme {
  AppTheme._();

  /// Built once per seed. A fresh ThemeData on every rebuild never compares equal (its
  /// state-based borders are new closures), so MaterialApp would animate a "theme change" each
  /// time the app's data updates, briefly giving every chip the unselected border.
  static final Map<(ColorScheme?, Brightness, double), ThemeData> _cache = {};

  /// [wallpaper]: a scheme from [wallpaperScheme], or null for the app's blue. [contrast] is
  /// Android's Colour contrast setting (0, 0.5 or 1); wallpaper schemes already include it.
  static ThemeData light({ColorScheme? wallpaper, double contrast = 0}) => _cache.putIfAbsent((
    wallpaper,
    Brightness.light,
    contrast,
  ), () => wallpaper != null ? _build(wallpaper, seeded: true) : _light(contrast));

  static ThemeData dark({ColorScheme? wallpaper, double contrast = 0}) => _cache.putIfAbsent((
    wallpaper,
    Brightness.dark,
    contrast,
  ), () => wallpaper != null ? _build(wallpaper, seeded: true) : _dark(contrast));

  /// Wallpaper colours: Android's own colour roles ([roles], Android 14+), so the app matches the
  /// system exactly, including the Wallpaper & style palette and Colour contrast. Roles Android
  /// doesn't give are filled from the wallpaper's [seed]. Null when neither is known.
  static ColorScheme? wallpaperScheme(
    Brightness brightness, {
    Map<String, Object?>? roles,
    int? seed,
    double contrast = 0,
  }) {
    final primary = roles?['primary'] as int?;
    if (primary == null && seed == null) return null;
    final base = ColorScheme.fromSeed(
      seedColor: Color(seed ?? primary!),
      brightness: brightness,
      contrastLevel: contrast.clamp(-1.0, 1.0),
    );
    if (primary == null) return base;
    Color? c(String role) => switch (roles![role]) {
      final int v => Color(v),
      _ => null,
    };
    return base.copyWith(
      primary: c('primary'),
      onPrimary: c('onPrimary'),
      primaryContainer: c('primaryContainer'),
      onPrimaryContainer: c('onPrimaryContainer'),
      secondary: c('secondary'),
      onSecondary: c('onSecondary'),
      secondaryContainer: c('secondaryContainer'),
      onSecondaryContainer: c('onSecondaryContainer'),
      tertiary: c('tertiary'),
      onTertiary: c('onTertiary'),
      tertiaryContainer: c('tertiaryContainer'),
      onTertiaryContainer: c('onTertiaryContainer'),
      error: c('error'),
      onError: c('onError'),
      errorContainer: c('errorContainer'),
      onErrorContainer: c('onErrorContainer'),
      surface: c('surface'),
      onSurface: c('onSurface'),
      onSurfaceVariant: c('onSurfaceVariant'),
      surfaceDim: c('surfaceDim'),
      surfaceBright: c('surfaceBright'),
      surfaceContainerLowest: c('surfaceContainerLowest'),
      surfaceContainerLow: c('surfaceContainerLow'),
      surfaceContainer: c('surfaceContainer'),
      surfaceContainerHigh: c('surfaceContainerHigh'),
      surfaceContainerHighest: c('surfaceContainerHighest'),
      outline: c('outline'),
      outlineVariant: c('outlineVariant'),
    );
  }

  /// The app's blue at Android's medium (0.5) or high (1) Colour contrast: secondary text and
  /// outlines step up to near the main text colour, and at high contrast the blue darkens.
  static ColorScheme _contrasted(ColorScheme s, double contrast) {
    if (contrast < 0.25) return s;
    final dark = s.brightness == Brightness.dark;
    final high = contrast >= 0.75;
    return s.copyWith(
      onSurfaceVariant: dark
          ? (high ? const Color(0xFFE0E0E0) : const Color(0xFFC4C4C4))
          : (high ? const Color(0xFF1E293B) : const Color(0xFF334155)),
      outline: dark ? const Color(0xFFA0A0A0) : const Color(0xFF475569),
      outlineVariant: dark ? const Color(0xFF707070) : const Color(0xFF94A3B8),
      primary: high ? (dark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8)) : null,
      onPrimary: high && dark ? Colors.black : null,
    );
  }

  static ThemeData _light(double contrast) => _build(
    contrast: contrast,
    _contrasted(
      const ColorScheme(
        brightness: Brightness.light,
        primary: AppDesign.primary,
        onPrimary: Colors.white,
        primaryContainer: Color(0xFFDBEAFE),
        onPrimaryContainer: Color(0xFF1E3A8A),
        secondary: AppDesign.secondary,
        onSecondary: Colors.white,
        secondaryContainer: Color(0xFFE0E7FF),
        onSecondaryContainer: Color(0xFF312E81),
        tertiary: AppDesign.success,
        onTertiary: Colors.white,
        error: AppDesign.error,
        onError: Colors.white,
        errorContainer: Color(0xFFFEE2E2),
        onErrorContainer: Color(0xFF7F1D1D),
        surface: AppDesign.surface,
        onSurface: AppDesign.textPrimary,
        onSurfaceVariant: AppDesign.textSecondary,
        surfaceContainerLowest: AppDesign.surfaceElevated,
        surfaceContainerLow: Colors.white,
        surfaceContainer: Color(0xFFF1F5F9),
        surfaceContainerHigh: Color(0xFFF1F5F9),
        surfaceContainerHighest: Color(0xFFE2E8F0),
        outline: AppDesign.outlineLight,
        outlineVariant: Color(0xFFCBD5E1),
        inverseSurface: Color(0xFF1E293B),
        onInverseSurface: Color(0xFFF8FAFC),
        inversePrimary: Color(0xFF93C5FD),
        shadow: Colors.black,
        scrim: Colors.black,
      ),
      contrast,
    ),
  );

  static ThemeData _dark(double contrast) => _build(
    contrast: contrast,
    _contrasted(
      const ColorScheme(
        brightness: Brightness.dark,
        primary: AppDesign.primaryDark,
        onPrimary: Colors.white,
        primaryContainer: Color(0xFF1E3A8A),
        onPrimaryContainer: Color(0xFFDBEAFE),
        secondary: AppDesign.secondaryDark,
        onSecondary: Colors.black,
        secondaryContainer: Color(0xFF312E81),
        onSecondaryContainer: Color(0xFFE0E7FF),
        tertiary: AppDesign.successDark,
        onTertiary: Colors.black,
        error: AppDesign.errorDark,
        onError: Colors.black,
        errorContainer: Color(0xFF7F1D1D),
        onErrorContainer: Color(0xFFFEE2E2),
        surface: AppDesign.darkSurface,
        onSurface: AppDesign.darkTextPrimary,
        onSurfaceVariant: AppDesign.darkTextSecondary,
        surfaceContainerLowest: AppDesign.darkSurfaceElevated,
        surfaceContainerLow: Color(0xFF1A1A1A),
        surfaceContainer: Color(0xFF1E1E1E),
        surfaceContainerHigh: AppDesign.darkContainerHigh,
        surfaceContainerHighest: Color(0xFF333333),
        outline: AppDesign.outlineDark,
        outlineVariant: AppDesign.darkBorder,
        inverseSurface: Color(0xFFF3F3F3),
        onInverseSurface: Color(0xFF121212),
        inversePrimary: AppDesign.primary,
        shadow: Colors.black,
        scrim: Colors.black,
      ),
      contrast,
    ),
  );

  static ThemeData _build(ColorScheme s, {bool seeded = false, double contrast = 0}) {
    final dark = s.brightness == Brightness.dark;
    // With wallpaper colours (or raised contrast), greys come from the scheme so they share its
    // tint and contrast.
    final tokens = seeded || contrast >= 0.25
        ? AppTokens(textSecondary: s.onSurfaceVariant, textTertiary: s.onSurfaceVariant, border: s.outlineVariant)
        : AppTokens(
            textSecondary: dark ? AppDesign.darkTextSecondary : AppDesign.textSecondary,
            textTertiary: dark ? AppDesign.darkTextTertiary : AppDesign.textTertiary,
            border: dark ? AppDesign.darkBorder : AppDesign.border,
          );
    final border = tokens.border;
    final base = ThemeData(useMaterial3: true, colorScheme: s, fontFamily: AppDesign.font);
    // Inter: slightly tighter tracking from 20 sp up, as its designer recommends for large sizes.
    TextStyle t(double size, FontWeight w, [Color? c]) => TextStyle(
      fontFamily: AppDesign.font,
      fontSize: size,
      fontWeight: w,
      letterSpacing: size >= 20 ? size * -0.02 : 0,
      color: c ?? s.onSurface,
    );
    final textTheme = base.textTheme.copyWith(
      displaySmall: t(32, FontWeight.w700),
      headlineLarge: t(28, FontWeight.w700),
      headlineMedium: t(24, FontWeight.w700),
      headlineSmall: t(20, FontWeight.w600),
      titleLarge: t(20, FontWeight.w600),
      titleMedium: t(16, FontWeight.w600),
      titleSmall: t(14, FontWeight.w600),
      bodyLarge: t(16, FontWeight.w400),
      bodyMedium: t(14, FontWeight.w400),
      bodySmall: t(12, FontWeight.w400, s.onSurfaceVariant),
      labelLarge: t(14, FontWeight.w500),
      labelMedium: t(12, FontWeight.w500),
      labelSmall: t(11, FontWeight.w500),
    );
    return base.copyWith(
      extensions: [tokens],
      scaffoldBackgroundColor: s.surface,
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      // Same as Expenses: Android's predictive back (the page shrinks and follows your back swipe),
      // and fade-forwards for taps. The theme background sits behind pages, so nothing black shows through.
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {TargetPlatform.android: PredictiveBackPageTransitionsBuilder(fallbackColor: s.surface)},
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: s.surface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: s.onSurface,
        titleTextStyle: t(20, FontWeight.w600),
        systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: s.primary,
        foregroundColor: s.onPrimary,
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppDesign.buttonRadius + 4)),
        extendedTextStyle: t(15, FontWeight.w600, s.onPrimary),
      ),
      // Buttons: pills, as current Android draws them. Pressed, the corners tighten a little and
      // spring back (Material 3 Expressive's shape morph); Material animates between the two.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          textStyle: t(15, FontWeight.w600),
        ).copyWith(shape: _pillMorph),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          side: BorderSide(color: border),
          textStyle: t(15, FontWeight.w600),
        ).copyWith(shape: _pillMorph),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(textStyle: t(14, FontWeight.w600)).copyWith(shape: _pillMorph),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: s.surfaceContainerLowest,
        selectedColor: s.primaryContainer,
        side: WidgetStateBorderSide.resolveWith(
          (st) => st.contains(WidgetState.selected) ? BorderSide.none : BorderSide(color: border),
        ),
        labelStyle: t(13, FontWeight.w600),
        secondaryLabelStyle: t(13, FontWeight.w600, s.onPrimaryContainer),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppDesign.buttonRadius)),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: s.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDesign.buttonRadius),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDesign.buttonRadius),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDesign.buttonRadius),
          borderSide: BorderSide(color: s.primary, width: 2),
        ),
        hintStyle: t(15, FontWeight.w500, tokens.textTertiary),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? s.onPrimary : s.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? s.primary : s.surfaceContainerHighest,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? Colors.transparent : s.outline,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: s.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppDesign.sheetRadius)),
        titleTextStyle: t(20, FontWeight.w600),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: s.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: s.outlineVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppDesign.sheetRadius)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: s.inverseSurface,
        contentTextStyle: t(14, FontWeight.w500, s.onInverseSurface),
        actionTextColor: s.inversePrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppDesign.buttonRadius)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64, // M3 flexible nav bar height, as in Expenses
        backgroundColor: s.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        indicatorColor: s.primaryContainer,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (st) => t(
            12,
            st.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600,
            st.contains(WidgetState.selected) ? s.onSurface : s.onSurfaceVariant,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (st) => IconThemeData(
            size: 24,
            color: st.contains(WidgetState.selected) ? s.onPrimaryContainer : s.onSurfaceVariant,
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        titleTextStyle: t(16, FontWeight.w500),
        subtitleTextStyle: t(13, FontWeight.w500, s.onSurfaceVariant),
        iconColor: s.onSurfaceVariant,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: s.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppDesign.itemRadius)),
        textStyle: t(15, FontWeight.w500),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: s.primary,
        linearTrackColor: s.surfaceContainerHighest,
        // ignore: deprecated_member_use
        year2023: false,
      ),
    );
  }
}

/// Pill at rest; slightly squarer while pressed.
final WidgetStateProperty<OutlinedBorder> _pillMorph = WidgetStateProperty.resolveWith(
  (states) => states.contains(WidgetState.pressed)
      ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppDesign.buttonRadius))
      : const StadiumBorder(),
);
