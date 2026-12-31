import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'palette.dart';

export 'palette.dart';

/// Font families loaded from `assets/fonts` (see `pubspec.yaml`).
///
/// Wix Madefor Display carries every display/headline, Instrument Sans carries
/// all UI and body copy, and Spline Sans Mono is used for scores and overs.
class AppFonts {
  static const display = 'WixMadeforDisplay';
  static const body = 'InstrumentSans';
  static const mono = 'SplineSansMono';
}

/// The colours of the chosen theme. They change while the app runs, so they
/// cannot be used in const widgets.
class AppColors {
  static AppPalette get _p => Appearance.palette;

  /// The chosen colour for text, icons and lines.
  static Color get limeVolt => _p.accent;

  /// The chosen neon, for what lies behind [onNeon]: buttons, badges, ticks.
  static Color get neon => _p.neon;
  static Color get onNeon => _p.onNeon;

  /// Behind chosen chips and small icons.
  static Color get neonSoft => _p.soft;

  /// From neon to near black, behind white text in every look: headers without
  /// a picture of their own.
  static List<Color> get hero => [
    for (final part in const [0.40, 0.17, 0.0])
      Color.lerp(const Color(0xFF0C0F13), _p.neon, part)!,
  ];

  /// Black or white, whichever can be read on [back].
  static Color textOn(Color back) =>
      ThemeData.estimateBrightnessForColor(back) == Brightness.light
      ? const Color(0xFF101418)
      : Colors.white;

  /// Light around the few things that matter most on a page.
  static List<BoxShadow> get glow => [
    BoxShadow(
      color: _p.neon.withValues(alpha: _p.isDark ? 0.30 : 0.38),
      blurRadius: _p.isDark ? 26 : 20,
      offset: Offset(0, _p.isDark ? 2 : 7),
    ),
  ];
  static Color get liveRed => _p.red;
  static Color get liveRedContainer => _p.redSoft;
  static Color get onLiveRedContainer => _p.onRedSoft;
  static Color get resultTeal => _p.green;
  static Color get resultTealContainer => _p.greenSoft;
  static Color get onResultTealContainer => _p.onGreenSoft;
  static const teamOrange = Color(0xFFFF7A00);
  static const teamBlue = Color(0xFF2563EB);
  static Color get iosBg => _p.bg;
  static Color get iosCard => _p.card;
  static Color get iosCardElevated => _p.elevated;
  static Color get iosHairline => _p.hairline;
  static Color get textPrimary => _p.text;
  static Color get textMuted => _p.muted;

  // Other names for the same colours, used across the older screens.
  static Color get red => liveRed;
  static Color get redDark => _p.redDark;
  static Color get grey => _p.grey;
  static Color get grey2 => _p.grey2;
  static Color get grey4 => _p.grey4;
  static Color get green => resultTeal;
  static Color get amber => _p.amber;
  static Color get amberSoft => _p.amberSoft;
  static Color get onAmberSoft => _p.onAmberSoft;

  /// Other names for the chosen colour, used across the older screens.
  static Color get teal => limeVolt;
  static Color get tealSoft => neonSoft;
}

class AppRadii {
  static const sm = 6.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 22.0;
  static const full = 9999.0;
}

/// Reusable text styles that follow the design tokens exactly.
class AppText {
  static const displayLg = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 34,
    height: 41 / 34,
    letterSpacing: -0.4,
    fontWeight: FontWeight.w700,
  );
  static const displayLgMobile = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 28,
    height: 34 / 28,
    letterSpacing: -0.3,
    fontWeight: FontWeight.w700,
  );
  static const headlineLg = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 24,
    height: 30 / 24,
    letterSpacing: -0.25,
    fontWeight: FontWeight.w700,
  );
  static const headlineMd = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 20,
    height: 25 / 20,
    letterSpacing: -0.2,
    fontWeight: FontWeight.w600,
  );
  static const titleMd = TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 17,
    height: 22 / 17,
    letterSpacing: -0.15,
    fontWeight: FontWeight.w600,
  );
  static const bodyMd = TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 15,
    height: 21 / 15,
    fontWeight: FontWeight.w400,
  );
  static const bodySm = TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w400,
  );
  static const labelLg = TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 15,
    height: 20 / 15,
    fontWeight: FontWeight.w600,
  );
  static const labelMd = TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 12,
    height: 16 / 12,
    letterSpacing: 0.2,
    fontWeight: FontWeight.w600,
  );
  static const labelSm = TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 10,
    height: 12 / 10,
    letterSpacing: 0.3,
    fontWeight: FontWeight.w600,
  );
  static const monoSm = TextStyle(
    fontFamily: AppFonts.mono,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w500,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

class AppLayout {
  /// Space the floating nav bar occupies, so scroll views can clear it.
  static const navClearance = 118.0;
  static const pageMargin = 16.0;
}

/// Single app theme, matched to the provided iOS cricket design:
/// near-black surfaces, lime primary, rounded cards and pill controls.
class AppTheme {
  static Color get bg => AppColors.iosBg;
  static Color get containerLow => AppColors.iosCard;
  static Color get container => AppColors.iosCard;
  static Color get containerHigh => AppColors.iosCardElevated;
  static Color get containerHighest => AppColors.iosHairline;
  static Color get onSurface => AppColors.textPrimary;
  static Color get onSurfaceVariant => AppColors.textMuted;
  static Color get primary => AppColors.limeVolt;
  static Color get onPrimary =>
      Appearance.palette.isDark ? AppColors.onNeon : Colors.white;
  static Color get border => AppColors.iosHairline;
  static Color get outlineVariant => AppColors.iosHairline;
  static Color get error => AppColors.liveRed;

  static ThemeData build() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: Appearance.palette.brightness,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
          primaryContainer: containerHigh,
          onPrimaryContainer: primary,
          secondary: primary,
          onSecondary: onPrimary,
          secondaryContainer: AppColors.neonSoft,
          onSecondaryContainer: primary,
          tertiary: AppColors.liveRed,
          onTertiary: Colors.white,
          tertiaryContainer: AppColors.liveRedContainer,
          onTertiaryContainer: AppColors.onLiveRedContainer,
          surface: container,
          onSurface: onSurface,
          onSurfaceVariant: onSurfaceVariant,
          error: error,
          onError: onPrimary,
          errorContainer: AppColors.liveRedContainer,
          onErrorContainer: AppColors.onLiveRedContainer,
          outline: border,
          outlineVariant: outlineVariant,
          surfaceContainerLowest: bg,
          surfaceContainerLow: containerLow,
          surfaceContainer: container,
          surfaceContainerHigh: containerHigh,
          surfaceContainerHighest: containerHighest,
          surfaceDim: bg,
          surfaceBright: containerHigh,
          inverseSurface: onSurface,
          onInverseSurface: bg,
        );

    final baseText = ThemeData(brightness: Appearance.palette.brightness).textTheme;
    final textTheme = baseText
        .apply(
          fontFamily: AppFonts.body,
          bodyColor: onSurface,
          displayColor: onSurface,
        )
        .copyWith(
          displayLarge: AppText.displayLg.copyWith(color: onSurface),
          displayMedium: AppText.displayLgMobile.copyWith(color: onSurface),
          displaySmall: AppText.headlineLg.copyWith(color: onSurface),
          headlineLarge: AppText.headlineLg.copyWith(color: onSurface),
          headlineMedium: AppText.headlineMd.copyWith(color: onSurface),
          headlineSmall: AppText.titleMd.copyWith(
            fontFamily: AppFonts.display,
            color: onSurface,
          ),
          // Titles of the bars at the top; there the bar's own colour is used.
          titleLarge: AppText.titleMd.copyWith(
            fontFamily: AppFonts.display,
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: onSurface,
          ),
          titleMedium: AppText.titleMd.copyWith(color: onSurface),
          titleSmall: AppText.labelLg.copyWith(color: onSurface),
          bodyLarge: AppText.bodyMd.copyWith(fontSize: 17, color: onSurface),
          bodyMedium: AppText.bodyMd.copyWith(color: onSurface),
          bodySmall: AppText.bodySm.copyWith(color: onSurfaceVariant),
          labelLarge: AppText.labelLg.copyWith(color: onSurface),
          labelMedium: AppText.labelMd.copyWith(color: onSurfaceVariant),
          labelSmall: AppText.labelSm.copyWith(color: onSurfaceVariant),
        );

    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: Appearance.palette.brightness,
      fontFamily: AppFonts.body,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      textTheme: textTheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: Appearance.palette.isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        color: container,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.xl),
          side: BorderSide(color: border),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: border,
        space: 1,
        thickness: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          backgroundColor: AppColors.neon,
          foregroundColor: AppColors.onNeon,
          shape: const StadiumBorder(),
          textStyle: AppText.labelLg.copyWith(
            fontFamily: AppFonts.body,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: const StadiumBorder(),
          backgroundColor: AppColors.neon,
          foregroundColor: AppColors.onNeon,
          textStyle: AppText.labelLg.copyWith(fontFamily: AppFonts.body),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: primary,
          side: BorderSide(color: primary.withValues(alpha: 0.45)),
          shape: const StadiumBorder(),
          textStyle: AppText.labelLg.copyWith(fontFamily: AppFonts.body),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: AppText.labelMd.copyWith(
            fontFamily: AppFonts.body,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: containerHigh,
        hintStyle: AppText.bodyMd.copyWith(
          fontFamily: AppFonts.body,
          color: onSurfaceVariant,
        ),
        border: inputBorder(border),
        enabledBorder: inputBorder(border),
        focusedBorder: inputBorder(primary, 1.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: container,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.neonSoft,
        height: 68,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => AppText.labelMd.copyWith(
            fontFamily: AppFonts.body,
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? primary
                : onSurfaceVariant,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected)
                ? primary
                : onSurfaceVariant,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: container,
        selectedColor: AppColors.neonSoft,
        checkmarkColor: primary,
        labelStyle: AppText.labelMd.copyWith(
          fontFamily: AppFonts.body,
          color: onSurface,
        ),
        side: BorderSide.none,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: const WidgetStatePropertyAll(BorderSide.none),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColors.neonSoft
                : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? primary
                : onSurfaceVariant,
          ),
          textStyle: WidgetStatePropertyAll(
            AppText.labelMd.copyWith(fontFamily: AppFonts.body),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? null
              : states.contains(WidgetState.selected)
              ? AppColors.onNeon
              // The standard knob of a switch that is off has the colour of
              // its track.
              : onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? AppColors.neon
              : null,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? AppColors.neon
              : null,
        ),
        checkColor: WidgetStatePropertyAll(AppColors.onNeon),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: primary,
        selectionHandleColor: primary,
        selectionColor: primary.withValues(alpha: 0.28),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: containerHigh,
        contentTextStyle: AppText.bodySm.copyWith(color: onSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: container,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: container,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.xl),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.neon,
        foregroundColor: AppColors.onNeon,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _SoftPageTransitionsBuilder(),
          TargetPlatform.windows: _SoftPageTransitionsBuilder(),
          TargetPlatform.linux: _SoftPageTransitionsBuilder(),
          TargetPlatform.macOS: _SoftPageTransitionsBuilder(),
        },
      ),
    );
  }
}

class _SoftPageTransitionsBuilder extends PageTransitionsBuilder {
  const _SoftPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.03, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
