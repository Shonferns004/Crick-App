import 'package:flutter/material.dart';

/// Brand tokens from the reference app's resource table.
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

  static const darkBg = Color(0xFF0E1013);
  static const darkCard = Color(0xFF171A1F);
  static const darkLine = Color(0xFF262B33);
}

enum AppThemeVariant {
  classic('Classic', 'The default red and white', Color(0xFFE21C28), Color(0xFFF2F2F7)),
  retro('Retro', 'Warm paper, burnt orange, serif', Color(0xFFC1440E), Color(0xFFF6EFE3)),
  heritage('Heritage', 'Deep green, gold, old-school', Color(0xFF0F3D2E), Color(0xFFF7F3E8)),
  dot('Classic Dot', 'Monochrome, tight and quiet', Color(0xFF111111), Color(0xFFFAFAFA)),
  blueEdge('Blue Edge', 'Navy with electric blue', Color(0xFF0B2A4A), Color(0xFFF4F7FB));

  const AppThemeVariant(this.label, this.description, this.seed, this.background);
  final String label;
  final String description;
  final Color seed;
  final Color background;
}

class _Palette {
  const _Palette({
    required this.primary,
    required this.secondary,
    required this.bg,
    required this.card,
    required this.ink,
    required this.muted,
    required this.line,
    required this.radius,
    this.serif = false,
  });

  final Color primary;
  final Color secondary;
  final Color bg;
  final Color card;
  final Color ink;
  final Color muted;
  final Color line;
  final double radius;
  final bool serif;
}

class AppTheme {
  static _Palette _light(AppThemeVariant v) => switch (v) {
        AppThemeVariant.classic => const _Palette(
            primary: AppColors.red,
            secondary: AppColors.teal,
            bg: AppColors.grey6,
            card: AppColors.white,
            ink: AppColors.black,
            muted: AppColors.grey,
            line: AppColors.grey5,
            radius: 14,
          ),
        AppThemeVariant.retro => const _Palette(
            primary: Color(0xFFC1440E),
            secondary: Color(0xFF2F6B5E),
            bg: Color(0xFFF6EFE3),
            card: Color(0xFFFFFBF2),
            ink: Color(0xFF241C15),
            muted: Color(0xFF8A7A66),
            line: Color(0xFFE3D6C2),
            radius: 8,
            serif: true,
          ),
        AppThemeVariant.heritage => const _Palette(
            primary: Color(0xFF0F3D2E),
            secondary: Color(0xFFC8A34A),
            bg: Color(0xFFF7F3E8),
            card: Color(0xFFFFFFFB),
            ink: Color(0xFF14231C),
            muted: Color(0xFF6E7C72),
            line: Color(0xFFDCD6C4),
            radius: 10,
            serif: true,
          ),
        AppThemeVariant.dot => const _Palette(
            primary: Color(0xFF111111),
            secondary: Color(0xFF6B7280),
            bg: Color(0xFFFAFAFA),
            card: Color(0xFFFFFFFF),
            ink: Color(0xFF0A0A0A),
            muted: Color(0xFF71717A),
            line: Color(0xFFE4E4E7),
            radius: 6,
          ),
        AppThemeVariant.blueEdge => const _Palette(
            primary: Color(0xFF0B2A4A),
            secondary: Color(0xFF1E6FFF),
            bg: Color(0xFFF4F7FB),
            card: Color(0xFFFFFFFF),
            ink: Color(0xFF0A1622),
            muted: Color(0xFF5B7186),
            line: Color(0xFFDCE5F0),
            radius: 12,
          ),
      };

  static _Palette _dark(AppThemeVariant v) {
    final light = _light(v);
    return _Palette(
      primary: Color.lerp(light.primary, Colors.white, 0.55)!,
      secondary: Color.lerp(light.secondary, Colors.white, 0.35)!,
      bg: Color.lerp(light.bg, Colors.black, 0.93)!,
      card: Color.lerp(light.card, Colors.black, 0.88)!,
      ink: const Color(0xFFF4F5F7),
      muted: const Color(0xFF9AA1AB),
      line: Color.lerp(light.line, Colors.black, 0.78)!,
      radius: light.radius,
      serif: light.serif,
    );
  }

  static ThemeData build(AppThemeVariant variant, Brightness brightness) {
    final p = brightness == Brightness.dark ? _dark(variant) : _light(variant);
    final scheme = ColorScheme.fromSeed(seedColor: p.primary, brightness: brightness).copyWith(
      primary: p.primary,
      secondary: p.secondary,
      surface: p.bg,
      onSurface: p.ink,
      onSurfaceVariant: p.muted,
      surfaceContainerLow: p.card,
      outline: Color.lerp(p.muted, p.bg, 0.35),
      outlineVariant: p.line,
      primaryContainer: Color.lerp(p.primary, p.bg, 0.88),
      onPrimaryContainer: p.primary,
      secondaryContainer: Color.lerp(p.secondary, p.bg, 0.86),
      onSecondaryContainer: Color.lerp(p.secondary, Colors.black, 0.35)!,
    );

    final family = p.serif ? 'serif' : null;
    final textTheme = ThemeData(brightness: brightness, fontFamily: family).textTheme;
    final radius = BorderRadius.circular(p.radius);

    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: family,
      textTheme: textTheme,
      scaffoldBackgroundColor: p.bg,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: family,
          color: p.ink,
          fontSize: 19,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: p.line.withValues(alpha: brightness == Brightness.dark ? 0.7 : 1)),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.line, space: 1, thickness: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          backgroundColor: p.primary,
          foregroundColor: _onColor(p.primary),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radius * 0.85)),
          textStyle: TextStyle(fontFamily: family, fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: p.ink,
          side: BorderSide(color: p.line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radius * 0.85)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          textStyle: TextStyle(fontFamily: family, fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        hintStyle: TextStyle(color: p.muted, fontSize: 14, fontFamily: family),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(p.radius), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(p.radius), borderSide: BorderSide(color: p.line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(p.radius), borderSide: BorderSide(color: p.primary, width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.primary.withValues(alpha: 0.10),
        height: 66,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontFamily: family,
              fontSize: 11,
              fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
              color: states.contains(WidgetState.selected) ? p.primary : p.muted,
            )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              size: 24,
              color: states.contains(WidgetState.selected) ? p.primary : p.muted,
            )),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.card,
        selectedColor: p.primary.withValues(alpha: 0.10),
        labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.ink, fontFamily: family),
        side: BorderSide(color: p.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radius)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radius * 0.7)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(p.radius * 1.4))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radius * 1.2)),
      ),
    );
  }

  static Color _onColor(Color c) {
    final luminance = c.computeLuminance();
    return luminance > 0.55 ? Colors.black : Colors.white;
  }

  static ThemeData light(AppThemeVariant v) => build(v, Brightness.light);
  static ThemeData dark(AppThemeVariant v) => build(v, Brightness.dark);
}
