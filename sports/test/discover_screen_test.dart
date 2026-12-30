import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/discover_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('discover screen renders categories without a session', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(520, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 0.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = AppState(CricketRepository());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const DiscoverScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Find cricketers'), findsOneWidget);
    expect(find.text('Contacts'), findsOneWidget);
    expect(find.text('For You'), findsOneWidget);
    expect(find.text('May Know'), findsOneWidget);
    expect(find.text('Players'), findsOneWidget);
    expect(find.text('Creators'), findsOneWidget);
  });
}
