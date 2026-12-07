import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/home_screen.dart';
import 'package:cricket_app/ui/theme.dart';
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
  await tester.tap(find.byTooltip('Create'));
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

        // Two lines is the worst case when the screen is genuinely too
        // narrow for the full sentence at this text size.
        final size = tester.getSize(label);
        expect(size.height, lessThanOrEqualTo(34 * scale));

        final rect = tester.getRect(label);
        expect(rect.right, lessThanOrEqualTo(width + 0.5));
        expect(rect.left, greaterThanOrEqualTo(0));
      });
    }
  }

  for (final width in <double>[360, 390, 430]) {
    testWidgets('tournament label stays on one line at ${width.toInt()}px', (
      tester,
    ) async {
      await _openCreateMenu(tester, width);

      final size = tester.getSize(find.text('Add a tournament / series'));
      expect(
        size.height,
        lessThanOrEqualTo(20),
        reason: 'label wrapped on a normal phone width',
      );
    });
  }

  testWidgets('menu card grows with the system font size', (tester) async {
    await _openCreateMenu(tester, 360, textScale: 1.6);
    final card = tester.getSize(
      find.byWidgetPredicate(
        (w) => w is Material && w.color == const Color(0xFF181A1E),
      ),
    );
    expect(card.width, greaterThan(190));
    expect(card.width, lessThanOrEqualTo(420));
  });
}
