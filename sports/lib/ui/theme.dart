import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppColors {
  static const red = Color(0xFFE21C28);
  static const redDark = Color(0xFFB3141E);
  static const redSoft = Color(0xFFFDECEE);
  static const teal = Color(0xFF18958F);
  static const tealSoft = Color(0xFFE7F4F3);
  static const black = Color(0xFF0B0B0B);
  static const grey = Color(0xFF8E8E93);
  static const grey2 = Color(0xFFAEAEB2);
  static const grey4 = Color(0xFFD1D1D6);
  static const grey5 = Color(0xFFE5E5EA);
  static const grey6 = Color(0xFFF2F2F7);
  static const white = Color(0xFFFEFFFF);
  static const green = Color(0xFF1B9C4A);
  static const amber = Color(0xFFE8A317);
  static const pitch = Color(0xFF13221A);

  static const darkBg = Color(0xFF1A1A1A);
  static const darkCard = Color(0xFF2C2C2C);
  static const darkLine = Color(0xFF3F3F3F);
  static const lime = Color(0xFFC8FF1F);
}

class AppLayout {
  /// Space the floating nav bar occupies, so scroll views can clear it.
  static const navClearance = 112.0;
}

/// Single app theme, matched to the Movie-Booking admin app:
/// dark graphite surfaces, warm off-white type, lime primary and pill controls.
class AppTheme {
  static const bg = Color(0xFF1A1A1A);
  static const containerLow = Color(0xFF202020);
  static const container = Color(0xFF2C2C2C);
  static const containerHigh = Color(0xFF363636);
  static const containerHighest = Color(0xFF414141);
  static const onSurface = Color(0xFFF2F0EC);
  static const onSurfaceVariant = Color(0xFFB5AFA6);
  static const primary = Color(0xFFC8FF1F);
  static const onPrimary = Color(0xFF171B1F);
  static const border = Color(0xFF3F3F3F);
  static const outlineVariant = Color(0xFF4D4D4D);
  static const error = Color(0xFFF08A80);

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
          secondary: onSurfaceVariant,
          onSecondary: onPrimary,
          secondaryContainer: containerHigh,
          onSecondaryContainer: onSurface,
          surface: container,
          onSurface: onSurface,
          onSurfaceVariant: onSurfaceVariant,
          error: error,
          onError: onPrimary,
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

    final textTheme = ThemeData(brightness: Brightness.dark).textTheme
        .apply(bodyColor: onSurface, displayColor: onSurface);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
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
        titleTextStyle: const TextStyle(
          color: onSurface,
          fontSize: 19,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: container,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: const StadiumBorder(),
          backgroundColor: primary,
          foregroundColor: onPrimary,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: primary,
          side: BorderSide.none,
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: containerLow,
        hintStyle: const TextStyle(color: onSurfaceVariant, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: containerLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: primary.withValues(alpha: 0.18),
        height: 66,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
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
        selectedColor: primary.withValues(alpha: 0.18),
        labelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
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
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: containerHigh,
        contentTextStyle: const TextStyle(color: onSurface),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
