import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/home_screen.dart';
import 'package:cricket_app/ui/theme.dart';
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
      'CricHeroes Store',
      'Leaderboards',
      'CricHeroes Awards',
      'Associations',
      'Clubs',
      'Appearance',
      'Support',
      'Others',
      'Account Settings',
    ]) {
      expect(find.text(label), findsWidgets, reason: '$label missing');
    }
  });
}
