import 'package:cricket_app/data/api_client.dart';
import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/obs_overlay_screen.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _match = RemoteMatchOption(
  matchId: 'm-ticker',
  status: 'live',
  venue: 'Mumbai',
  overs: 20,
  tournament: 'CrikApp League',
  overlaySlug: 'builtin',
  overlayName: 'CrikApp built-in',
  teamAName: 'Shon11',
  teamAShort: 'SHO',
  teamBName: 'Ucs 12 A',
  teamBShort: 'UCS',
);

const _tickerLines = <RemoteTicker>[
  RemoteTicker(
    id: 't-score',
    text: 'Riverside XI 27/0 (1.5) — Sudipta 18*',
    kind: 'score',
  ),
  RemoteTicker(
    id: 't-news',
    text: 'Monsoon T20 league registration is open',
    kind: 'news',
  ),
];

Future<AppState> _pump(WidgetTester tester, {bool pro = false}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(430, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final state = AppState(CricketRepository());
  if (pro) await state.setPro(true);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        theme: AppTheme.build(),
        home: const ObsOverlayScreen(
          match: _match,
          packages: <RemoteOverlayPackage>[],
          tickers: _tickerLines,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return state;
}

Future<void> _revealDropdown(WidgetTester tester) async {
  final finder = find.text('Auto · all active lines');
  await tester.scrollUntilVisible(
    finder,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('ticker dropdown asks for PRO first', (tester) async {
    await _pump(tester);
    await _revealDropdown(tester);

    await tester.tap(find.text('Auto · all active lines'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Changing the ticker is PRO'), findsOneWidget);
    expect(find.text('Unlock PRO'), findsOneWidget);
  });

  testWidgets('PRO ticker dropdown offers score package lines', (tester) async {
    await _pump(tester, pro: true);
    await _revealDropdown(tester);

    await tester.tap(find.text('Auto · all active lines'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Custom line…'), findsWidgets);
    expect(find.textContaining('Riverside XI 27/0'), findsWidgets);
    expect(find.textContaining('Monsoon T20'), findsWidgets);

    await tester.tap(find.text('Custom line…').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    expect(find.text('e.g. Final starts in 10 minutes'), findsOneWidget);
  });
}
