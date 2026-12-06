import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/home_screen.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home plus button opens the create menu', (tester) async {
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

    await tester.tap(find.byTooltip('Create'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 300));

    final menu = find.byWidgetPredicate(
      (widget) => widget is Material && widget.color == const Color(0xFF181A1E),
    );
    Finder menuText(String label) =>
        find.descendant(of: menu, matching: find.text(label));

    expect(menuText('Start a match'), findsOneWidget);
    expect(menuText('Go live'), findsOneWidget);
    expect(menuText('Add a tournament / series'), findsOneWidget);
    expect(menuText('Add team'), findsOneWidget);
    expect(menuText('Looking for'), findsOneWidget);
    expect(menuText('Get help'), findsOneWidget);

    await tester.tap(find.text('Get help'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('support@crikapp.app'), findsOneWidget);
    expect(find.text('Scoring a match'), findsOneWidget);
  });
}
