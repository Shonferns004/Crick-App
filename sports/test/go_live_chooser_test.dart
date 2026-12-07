import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/go_live_chooser.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('go live chooser offers mobile and OBS', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 900));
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
                  onPressed: () => showGoLiveChooser(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.text('Go live on mobile'), findsOneWidget);
    expect(find.text('Go live on OBS'), findsOneWidget);
    expect(find.text('PRO'), findsOneWidget);
  });

  testWidgets('OBS without PRO shows the upsell', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 900));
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
                  onPressed: () => showGoLiveChooser(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Go live on OBS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('PRO required for OBS'), findsOneWidget);
    expect(find.text('Unlock PRO'), findsOneWidget);
  });
}
