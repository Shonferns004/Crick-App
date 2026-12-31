import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/go_live_chooser.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpLauncher(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(430, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    AppScope(
      state: AppState(CricketRepository()),
      child: MaterialApp(
        theme: AppTheme.build(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showGoLive(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('Go live offers phone, camera and capture', (tester) async {
    await _pumpLauncher(tester);

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(tester.takeException(), isNull);
    expect(find.text('How do you plan to live stream?'), findsOneWidget);
    expect(find.text('Via Mobile Phone'), findsOneWidget);
    expect(find.text('Via Professional Camera'), findsOneWidget);
    await tester.ensureVisible(find.text('Via Capture', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.text('Via Capture'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.text('Features that matter'), findsOneWidget);
    expect(find.text('Start streaming'), findsOneWidget);
  });

  testWidgets('OBS option opens the OBS operator screen', (tester) async {
    await _pumpLauncher(tester);

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Via Professional Camera'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('ActiScore Ticker'), findsOneWidget);

    await tester.tap(find.text('Start streaming'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 2));

    expect(tester.takeException(), isNull);
    expect(find.text('OBS Operator'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsNothing);
  });

  testWidgets('Phone option opens the match picker', (tester) async {
    await _pumpLauncher(tester);

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Via Mobile Phone'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Your guide to going live'), findsOneWidget);

    await tester.tap(find.text('Record video'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 2));

    expect(tester.takeException(), isNull);
    expect(find.text('No matches found'), findsOneWidget);
  });
}
