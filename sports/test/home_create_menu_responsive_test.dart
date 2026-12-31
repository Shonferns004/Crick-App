import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/home_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openCreateMenu(
  WidgetTester tester,
  double width, {
  double textScale = 1.0,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(Size(width, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    AppScope(
      state: AppState(CricketRepository()),
      child: MaterialApp(theme: AppTheme.build(), home: const HomeScreen()),
    ),
  );
  await tester.pump();
  await tester.tap(find.byTooltip('Start new match'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 420));
}

void main() {
  for (final width in <double>[320, 360, 390, 430]) {
    for (final scale in <double>[1.0, 1.3, 1.6]) {
      testWidgets('create menu never ellipsizes the tournament label '
          '(${width.toInt()}px / ${scale}x)', (tester) async {
        await _openCreateMenu(tester, width, textScale: scale);

        final label = find.text('Add a tournament / series');
        expect(label, findsOneWidget);

        final text = tester.widget<Text>(label);
        expect(
          text.overflow,
          isNot(TextOverflow.ellipsis),
          reason: 'the label must never show a dot-dot ellipsis',
        );

        // Two lines is the worst case when the popover is genuinely too
        // narrow for the full sentence at this text size.
        final size = tester.getSize(label);
        expect(size.height, lessThanOrEqualTo(48 * scale));

        final rect = tester.getRect(label);
        expect(rect.right, lessThanOrEqualTo(width + 2));
        expect(rect.left, greaterThanOrEqualTo(0));
      });
    }
  }

  testWidgets('menu popover stays inside a 320px screen', (tester) async {
    await _openCreateMenu(tester, 320, textScale: 1.6);

    final rect = tester.getRect(find.text('Start a match').last);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(320));
  });
}
