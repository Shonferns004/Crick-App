import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/cricket_profile_screen.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpProfile(
    WidgetTester tester,
    double width, {
    double textScale = 1.0,
  }) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(Size(width, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = AppState(CricketRepository());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const CricketProfileScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('cricket profile renders header and all eight tabs', (
    tester,
  ) async {
    await pumpProfile(tester, 390);

    expect(tester.takeException(), isNull);
    expect(find.text('Matches'), findsWidgets);
    expect(find.text('Stats'), findsOneWidget);
    expect(find.text('Trophies'), findsOneWidget);
    expect(find.text('Badges'), findsOneWidget);
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.text('Teams'), findsOneWidget);
    expect(find.text('Connections'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('early tabs switch without overflow on a narrow phone', (
    tester,
  ) async {
    await pumpProfile(tester, 320);

    for (final label in ['Stats', 'Trophies', 'Badges']) {
      await tester.tap(find.text(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.takeException(), isNull, reason: '$label tab threw');
    }
  });

  testWidgets('later tabs open after scrolling the tab bar', (tester) async {
    await pumpProfile(tester, 360);

    for (final label in ['Highlights', 'Teams', 'Connections', 'Profile']) {
      final tab = find.text(label).first;
      await tester.ensureVisible(tab);
      await tester.pump();
      await tester.tap(tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.takeException(), isNull, reason: '$label tab threw');
    }
  });

  testWidgets('stats tab shows the career grid', (tester) async {
    await pumpProfile(tester, 390);

    await tester.tap(find.text('Stats'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.text('Career stats'), findsOneWidget);
    expect(find.text('Mat'), findsOneWidget);
    expect(find.text('Runs'), findsOneWidget);
    expect(find.text('SR'), findsOneWidget);
  });

  testWidgets('header and tabs hold up at 1.6x text size', (tester) async {
    await pumpProfile(tester, 320, textScale: 1.6);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Stats'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(tester.takeException(), isNull);
  });
}
