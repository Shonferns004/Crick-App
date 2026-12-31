import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The neon colour a person can choose for buttons, icons and marked things.
/// It is the same neon in the light and the dark theme.
enum AppAccent {
  volt('Volt Lime'),
  blue('Neon Blue'),
  violet('Neon Violet'),
  aqua('Neon Aqua'),
  amber('Neon Amber');

  const AppAccent(this.label);

  final String label;
}

/// Every colour of the app for one accent, dark or light.
@immutable
class AppPalette {
  const AppPalette._({
    required this.brightness,
    required this.accent,
    required this.neon,
    required this.onNeon,
    required this.softness,
    required this.bg,
    required this.card,
    required this.elevated,
    required this.hairline,
    required this.muted,
  });

  final Brightness brightness;

  /// For text, icons and lines. On dark pages this is the neon itself; on
  /// light pages, where neon text cannot be read, a deep shade of it.
  final Color accent;

  /// Behind buttons, badges and chosen things, always with [onNeon] on it.
  final Color neon;
  final Color onNeon;

  /// How much neon there is in [soft].
  final double softness;
  final Color bg;
  final Color card;
  final Color elevated;
  final Color hairline;
  final Color muted;

  bool get isDark => brightness == Brightness.dark;

  Color _pick(int dark, int light) => Color(isDark ? dark : light);

  /// A card with a touch of neon, behind [accent] or [text].
  Color get soft => Color.alphaBlend(neon.withValues(alpha: softness), card);

  Color get text => _pick(0xFFFFFFFF, 0xFF15181C);
  Color get grey => _pick(0xFF8E8E93, 0xFF666B73);
  Color get grey2 => _pick(0xFFAEAEB2, 0xFF565B63);
  Color get grey4 => _pick(0xFF636366, 0xFF8A8F97);
  Color get red => _pick(0xFFFF453A, 0xFFD92D20);
  Color get redDark => _pick(0xFFD93025, 0xFFB42318);
  Color get redSoft => _pick(0xFF3A1518, 0xFFFDE8E6);
  Color get onRedSoft => _pick(0xFFFFB4AB, 0xFF9B1C13);
  Color get green => _pick(0xFF30D158, 0xFF0F7F37);
  Color get greenSoft => _pick(0xFF162E22, 0xFFE6F7EB);
  Color get onGreenSoft => _pick(0xFF6EE7B7, 0xFF0B5D2A);
  Color get amber => _pick(0xFFFFB020, 0xFF9A5B00);
  Color get amberSoft => _pick(0xFF38290D, 0xFFFFF0D2);
  Color get onAmberSoft => _pick(0xFFFFCB66, 0xFF855200);

  static AppPalette of(AppAccent accent, Brightness brightness) =>
      (brightness == Brightness.dark ? _dark : _light)[accent]!;

  static const _dark = {
    AppAccent.volt: AppPalette._(
      brightness: Brightness.dark,
      accent: Color(0xFFC6FF1F),
      neon: Color(0xFFC6FF1F),
      onNeon: Color(0xFF141C00),
      softness: 0.15,
      bg: Color(0xFF0A0B0D),
      card: Color(0xFF17191C),
      elevated: Color(0xFF24272B),
      hairline: Color(0xFF34383D),
      muted: Color(0xFFB9BFC7),
    ),
    AppAccent.blue: AppPalette._(
      brightness: Brightness.dark,
      accent: Color(0xFF25B4FF),
      neon: Color(0xFF25B4FF),
      onNeon: Color(0xFF00131F),
      softness: 0.17,
      bg: Color(0xFF060A12),
      card: Color(0xFF111827),
      elevated: Color(0xFF1D273A),
      hairline: Color(0xFF2C3850),
      muted: Color(0xFFB0BDD4),
    ),
    AppAccent.violet: AppPalette._(
      brightness: Brightness.dark,
      accent: Color(0xFFB673FF),
      neon: Color(0xFFB673FF),
      onNeon: Color(0xFF14002B),
      softness: 0.16,
      bg: Color(0xFF0A0712),
      card: Color(0xFF181226),
      elevated: Color(0xFF261E39),
      hairline: Color(0xFF382E50),
      muted: Color(0xFFC2B8DA),
    ),
    AppAccent.aqua: AppPalette._(
      brightness: Brightness.dark,
      accent: Color(0xFF0FF0D0),
      neon: Color(0xFF0FF0D0),
      onNeon: Color(0xFF001C18),
      softness: 0.15,
      bg: Color(0xFF050C0D),
      card: Color(0xFF101C1E),
      elevated: Color(0xFF1B2A2D),
      hairline: Color(0xFF2A3C40),
      muted: Color(0xFFAFC6C8),
    ),
    AppAccent.amber: AppPalette._(
      brightness: Brightness.dark,
      accent: Color(0xFFFFB31A),
      neon: Color(0xFFFFB31A),
      onNeon: Color(0xFF211300),
      softness: 0.16,
      bg: Color(0xFF0D0A06),
      card: Color(0xFF1D1813),
      elevated: Color(0xFF2C251C),
      hairline: Color(0xFF3F3628),
      muted: Color(0xFFD0C5B3),
    ),
  };

  static const _light = {
    AppAccent.volt: AppPalette._(
      brightness: Brightness.light,
      accent: Color(0xFF3A7600),
      neon: Color(0xFFC6FF1F),
      onNeon: Color(0xFF141C00),
      softness: 0.34,
      bg: Color(0xFFF5F7F8),
      card: Color(0xFFFFFFFF),
      elevated: Color(0xFFEBEEF1),
      hairline: Color(0xFFDDE2E6),
      muted: Color(0xFF555C65),
    ),
    AppAccent.blue: AppPalette._(
      brightness: Brightness.light,
      accent: Color(0xFF0060D6),
      neon: Color(0xFF25B4FF),
      onNeon: Color(0xFF00131F),
      softness: 0.20,
      bg: Color(0xFFF3F7FC),
      card: Color(0xFFFFFFFF),
      elevated: Color(0xFFE7EEF7),
      hairline: Color(0xFFD6E0ED),
      muted: Color(0xFF515C6C),
    ),
    AppAccent.violet: AppPalette._(
      brightness: Brightness.light,
      accent: Color(0xFF7A22E6),
      neon: Color(0xFFB673FF),
      onNeon: Color(0xFF14002B),
      softness: 0.18,
      bg: Color(0xFFF8F6FD),
      card: Color(0xFFFFFFFF),
      elevated: Color(0xFFEEE9F8),
      hairline: Color(0xFFDFD8EF),
      muted: Color(0xFF5C5469),
    ),
    AppAccent.aqua: AppPalette._(
      brightness: Brightness.light,
      accent: Color(0xFF007267),
      neon: Color(0xFF0FF0D0),
      onNeon: Color(0xFF001C18),
      softness: 0.24,
      bg: Color(0xFFF2F9F8),
      card: Color(0xFFFFFFFF),
      elevated: Color(0xFFE4F0EF),
      hairline: Color(0xFFD0E1DF),
      muted: Color(0xFF4E5F5E),
    ),
    AppAccent.amber: AppPalette._(
      brightness: Brightness.light,
      accent: Color(0xFF9A5200),
      neon: Color(0xFFFFB31A),
      onNeon: Color(0xFF211300),
      softness: 0.24,
      bg: Color(0xFFFCF8F1),
      card: Color(0xFFFFFFFF),
      elevated: Color(0xFFF4EDE1),
      hairline: Color(0xFFE6DCCB),
      muted: Color(0xFF645A4B),
    ),
  };
}

/// What the person chose in Settings > Appearance. It is kept on the phone.
abstract final class Appearance {
  static const _modeKey = 'appearance_mode';
  static const _accentKey = 'appearance_accent';

  static ThemeMode _mode = ThemeMode.dark;
  static AppAccent _accent = AppAccent.volt;
  static AppPalette _palette = AppPalette.of(_accent, Brightness.dark);

  static ThemeMode get mode => _mode;
  static AppAccent get accent => _accent;

  /// The colours in use now.
  static AppPalette get palette => _palette;

  /// Goes up with every change, for the widget at the top of the app.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  /// Reads the choice; before the first frame, so that the app never starts in
  /// other colours.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _mode =
        ThemeMode.values.asNameMap()[prefs.getString(_modeKey)] ??
        ThemeMode.dark;
    _accent =
        AppAccent.values.asNameMap()[prefs.getString(_accentKey)] ??
        AppAccent.volt;
    _apply();
  }

  static Future<void> choose({ThemeMode? mode, AppAccent? accent}) async {
    _mode = mode ?? _mode;
    _accent = accent ?? _accent;
    _apply();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modeKey, _mode.name);
    await prefs.setString(_accentKey, _accent.name);
  }

  /// The phone changed between light and dark.
  static void followPhone() {
    if (_mode == ThemeMode.system) _apply();
  }

  static Brightness get _brightness => switch (_mode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
  };

  static void _apply() {
    final next = AppPalette.of(_accent, _brightness);
    if (identical(next, _palette)) return;
    _palette = next;
    changes.value++;
    _rebuildAll();
  }

  /// The colours are read while widgets are built, and many widgets are const:
  /// they would keep the old colours. So everything on screen is built again;
  /// open pages, typed text and scroll positions stay.
  static void _rebuildAll() {
    void visit(Element element) {
      element.markNeedsBuild();
      if (element is RenderObjectElement) element.renderObject.markNeedsPaint();
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
  }
}
