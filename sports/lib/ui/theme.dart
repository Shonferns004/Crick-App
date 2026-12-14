import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Font families loaded from `assets/fonts` (see `pubspec.yaml`).
///
/// Wix Madefor Display carries every display/headline, Instrument Sans carries
/// all UI and body copy, and Spline Sans Mono is used for scores and overs.
class AppFonts {
  static const display = 'WixMadeforDisplay';
  static const body = 'InstrumentSans';
  static const mono = 'SplineSansMono';
}

class AppColors {
  // iOS dark cricket palette.
  static const limeVolt = Color(0xFFC8F92E);
  static const onLimeVolt = Color(0xFF161F00);
  static const liveRed = Color(0xFFFF453A);
  static const liveRedContainer = Color(0xFF3A1518);
  static const onLiveRedContainer = Color(0xFFFFB4AB);
  static const resultTeal = Color(0xFF30D158);
  static const resultTealContainer = Color(0xFF162E22);
  static const onResultTealContainer = Color(0xFF6EE7B7);
  static const teamOrange = Color(0xFFFF7A00);
  static const teamBlue = Color(0xFF2563EB);
  static const iosBg = Color(0xFF0B0B0D);
  static const iosCard = Color(0xFF1C1C1E);
  static const iosCardElevated = Color(0xFF2C2C2E);
  static const iosHairline = Color(0xFF38383A);
  static const textPrimary = Color(0xFFFFFFFF);
  static const textMuted = Color(0xFFC4C9AE);

  // Legacy aliases used across the existing screens.
  static const red = liveRed;
  static const redDark = Color(0xFFD93025);
  static const redSoft = liveRedContainer;
  static const teal = resultTeal;
  static const tealSoft = resultTealContainer;
  static const black = iosBg;
  static const grey = Color(0xFF8E8E93);
  static const grey2 = Color(0xFFAEAEB2);
  static const grey4 = Color(0xFF636366);
  static const grey5 = iosHairline;
  static const grey6 = iosCard;
  static const white = textPrimary;
  static const green = resultTeal;
  static const amber = Color(0xFFFFB020);
  static const pitch = Color(0xFF13221A);

  static const darkBg = iosBg;
  static const darkCard = iosCard;
  static const darkLine = iosHairline;
  static const lime = limeVolt;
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
  static const bg = AppColors.iosBg;
  static const containerLow = AppColors.iosCard;
  static const container = AppColors.iosCard;
  static const containerHigh = AppColors.iosCardElevated;
  static const containerHighest = AppColors.iosHairline;
  static const onSurface = AppColors.textPrimary;
  static const onSurfaceVariant = AppColors.textMuted;
  static const primary = AppColors.limeVolt;
  static const onPrimary = AppColors.onLimeVolt;
  static const border = AppColors.iosHairline;
  static const outlineVariant = AppColors.iosHairline;
  static const error = AppColors.liveRed;

  static ThemeData build() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: Brightness.dark,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
          primaryContainer: containerHigh,
          onPrimaryContainer: primary,
          secondary: AppColors.resultTeal,
          onSecondary: onPrimary,
          secondaryContainer: AppColors.resultTealContainer,
          onSecondaryContainer: AppColors.onResultTealContainer,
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

    final baseText = ThemeData(brightness: Brightness.dark).textTheme;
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
          titleLarge: AppText.headlineMd.copyWith(color: onSurface),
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
      brightness: Brightness.dark,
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
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleTextStyle: AppText.titleMd.copyWith(
          fontFamily: AppFonts.display,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: container,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.xl),
          side: const BorderSide(color: border),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: border,
        space: 1,
        thickness: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          backgroundColor: primary,
          foregroundColor: onPrimary,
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
          backgroundColor: primary,
          foregroundColor: onPrimary,
          textStyle: AppText.labelLg.copyWith(fontFamily: AppFonts.body),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: primary,
          side: BorderSide.none,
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
        indicatorColor: primary.withValues(alpha: 0.15),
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
        selectedColor: primary.withValues(alpha: 0.15),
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
                ? containerHigh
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
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: containerHigh,
        contentTextStyle: AppText.bodySm.copyWith(color: onSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: container,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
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
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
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
