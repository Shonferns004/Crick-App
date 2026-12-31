import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/home_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home plus button opens the iOS create menu', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(520, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 0.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = AppState(CricketRepository());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: AppTheme.build(), home: const HomeScreen()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Start new match'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));

    for (final label in [
      'Start a match',
      'Go live',
      'Add a tournament / series',
      'Add team',
      'Looking for',
      'Get help',
    ]) {
      // Home itself has a "Start a match" button too, below the menu.
      expect(find.text(label), findsWidgets, reason: '$label missing');
    }

    // Four sections, with a line between them.
    double top(String label) => tester.getTopLeft(find.text(label).last).dy;
    final lines = [
      for (var i = 0; i < find.byType(Divider).evaluate().length; i++)
        tester.getCenter(find.byType(Divider).at(i)).dy,
    ];
    bool lineBetween(String a, String b) =>
        lines.any((line) => line > top(a) && line < top(b));
    expect(lineBetween('Start a match', 'Go live'), isFalse);
    expect(lineBetween('Go live', 'Add a tournament / series'), isTrue);
    expect(lineBetween('Add a tournament / series', 'Add team'), isFalse);
    expect(lineBetween('Add team', 'Looking for'), isTrue);
    expect(lineBetween('Looking for', 'Get help'), isTrue);

    // The popover sits 240px wide under the plus button.
    final menu = find.text('Start a match').last;
    expect(menu, findsOneWidget);
    expect(tester.getRect(menu).right, lessThanOrEqualTo(520));
  });

  testWidgets('"Add team" and "Get help" open their pages', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (label, title) in [
      ('Add team', 'Create your team'),
      ('Get help', 'Help / FAQs'),
    ]) {
      await tester.pumpWidget(
        AppScope(
          key: UniqueKey(),
          state: AppState(CricketRepository()),
          child: MaterialApp(theme: AppTheme.build(), home: const HomeScreen()),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Start new match'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.widgetWithText(AppBar, title), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
