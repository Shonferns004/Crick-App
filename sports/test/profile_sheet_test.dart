import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/home_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('profile modal shows the full account menu', (tester) async {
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

    await tester.tap(find.byTooltip('Profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    for (final label in [
      "What's New",
      'Your Cricket Profile',
      'My Performance',
      'Leaderboards',
      'Awards',
      'Teams',
      'Appearance',
      'Support',
      'Others',
      'Account Settings',
    ]) {
      expect(find.text(label), findsWidgets, reason: '$label missing');
    }
    // Nothing stands behind these yet.
    for (final label in ['ActiScore Store', 'Associations']) {
      expect(find.text(label), findsNothing, reason: label);
    }
  });
}
