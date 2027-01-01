import 'dart:io';
import 'dart:math' as math;

import 'package:actiscore/ui/appearance_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_server.dart';

double _light(Color color) {
  double part(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * part(color.r) + 0.7152 * part(color.g) + 0.0722 * part(color.b);
}

double _contrast(Color a, Color b) {
  final (x, y) = (_light(a), _light(b));
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// A widget that is const and so never rebuilt by its parent.
class _Const extends StatelessWidget {
  const _Const();

  @override
  Widget build(BuildContext context) =>
      ColoredBox(key: const Key('box'), color: AppColors.limeVolt);
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() async {
    await Appearance.choose(mode: ThemeMode.dark, accent: AppAccent.volt);
  });

  test('text can be read in every colour, light and dark', () async {
    for (final accent in AppAccent.values) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await Appearance.choose(mode: mode, accent: accent);
        final p = Appearance.palette;
        final pairs = {
          'text on page': (p.text, p.bg),
          'text on card': (p.text, p.card),
          'text on raised card': (p.text, p.elevated),
          'muted text on page': (p.muted, p.bg),
          'muted text on card': (p.muted, p.card),
          'accent on page': (p.accent, p.bg),
          'accent on card': (p.accent, p.card),
          'text on neon': (p.onNeon, p.neon),
          'accent on raised card': (p.accent, p.elevated),
          'text of forms on their buttons': (AppTheme.onPrimary, p.accent),
          'text on soft amber': (p.onAmberSoft, p.amberSoft),
          'white on a header': (Colors.white, AppColors.hero.first),
          'green on card': (p.green, p.card),
          'text on soft green': (p.onGreenSoft, p.greenSoft),
          'text on soft red': (p.onRedSoft, p.redSoft),
          'white on red': (Colors.white, p.redDark),
          'chosen on soft': (AppColors.teal, AppColors.tealSoft),
          'chosen on card': (AppColors.teal, p.card),
          'text on soft': (p.text, AppColors.tealSoft),
        };
        for (final MapEntry(key: what, value: (front, back)) in pairs.entries) {
          expect(
            _contrast(front, back),
            greaterThanOrEqualTo(4.5),
            reason: '$what in ${accent.label}, ${mode.name}',
          );
        }
      }
    }
  });

  test('light and dark have the same neon, and it is really bright', () {
    for (final accent in AppAccent.values) {
      final dark = AppPalette.of(accent, Brightness.dark);
      final light = AppPalette.of(accent, Brightness.light);
      expect(light.neon, dark.neon, reason: accent.label);
      expect(dark.accent, dark.neon, reason: accent.label);
      final hsv = HSVColor.fromColor(light.neon);
      expect(hsv.value, greaterThan(0.9), reason: accent.label);
      expect(hsv.saturation, greaterThan(0.5), reason: accent.label);
    }
  });

  test('the choice is kept, also when the settings are cleared', () async {
    final state = await FakeServer({'/api/state': sampleState('Cup')})
        .run(() => startApp(signedIn: true));
    await Appearance.choose(mode: ThemeMode.light, accent: AppAccent.violet);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('unsaved_matches', '{"m1":[1]}');
    await prefs.setString('cricket_city', 'Pune');
    await state.clearLocalData(keepSession: true);
    expect(prefs.getString('cricket_city'), isNull);
    // Balls that have not reached the server must never be lost.
    expect(prefs.getString('unsaved_matches'), '{"m1":[1]}');
    await Appearance.load();
    expect((Appearance.mode, Appearance.accent), (
      ThemeMode.light,
      AppAccent.violet,
    ));
    await state.clearLocalData();
    expect(prefs.getString('unsaved_matches'), isNull);
    expect(prefs.getString('appearance_accent'), 'violet');
  });

  testWidgets('a choice shows at once, in const widgets too', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.build(), home: const _Const()),
    );
    Color shown() =>
        tester.widget<ColoredBox>(find.byKey(const Key('box'))).color;
    expect(shown(), AppPalette.of(AppAccent.volt, Brightness.dark).neon);
    await Appearance.choose(accent: AppAccent.blue);
    await tester.pump();
    expect(shown(), AppPalette.of(AppAccent.blue, Brightness.dark).accent);
  });

  testWidgets('"Same as phone" follows the phone', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await Appearance.choose(mode: ThemeMode.system);
    expect(Appearance.palette.isDark, isFalse);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    Appearance.followPhone();
    expect(Appearance.palette.isDark, isTrue);
  });

  for (final (size, scale) in [
    (const Size(320, 640), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(844, 390), 1.2),
  ]) {
    testWidgets('the page works at $size, text x$scale', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
            child: const AppearanceScreen(),
          ),
        ),
      );
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(Appearance.mode, ThemeMode.light);
      expect(appearanceLabel(), 'Light · Lime');
      await tester.scrollUntilVisible(find.text('Violet'), 120);
      // Only the names of the colours.
      expect(find.textContaining('Neon'), findsNothing);
      expect(find.textContaining('neon'), findsNothing);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Violet'));
      await tester.pumpAndSettle();
      expect(Appearance.accent, AppAccent.violet);
      // "Same as phone" is marked even when it shows the same colours.
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.scrollUntilVisible(find.text('Same as phone'), -120);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Same as phone'));
      await tester.pumpAndSettle();
      expect(appearanceLabel(), 'Same as phone · Violet');
      expect(tester.takeException(), isNull);
    });
  }

  test('no widget keeps a colour of the theme in a const', () {
    // It would stay when somebody chooses another theme. These are the same in
    // every theme on purpose: team colours, a video and a dark picture.
    const meant = [
      'cricketer_avatar.dart',
      'palette.dart',
      'team_picker_screen.dart',
      'watch_screen.dart',
      'your_tournaments_tab.dart',
    ];
    final wrong = <String>[];
    for (final file in Directory('lib/ui').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (meant.any(file.path.endsWith)) continue;
      final text = file.readAsStringSync();
      if (text.contains(RegExp(r'0x66?38383A|0xFF1C1C1E|0xFF2C2C2E|0xFFC8F92E|0xFFC6FF1F'))) {
        wrong.add(file.path);
      }
    }
    expect(wrong, isEmpty);
  });
}
