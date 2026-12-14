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
      'Start a Match',
      'Create Tournament',
      'Add a Team',
      'Go Live',
      'Post Update',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '$label missing');
    }

    // The popover sits 240px wide under the plus button.
    final menu = find.text('Start a Match');
    expect(menu, findsOneWidget);
    expect(tester.getRect(menu).right, lessThanOrEqualTo(520));
  });
}
