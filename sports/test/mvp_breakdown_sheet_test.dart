import 'package:cricket_app/data/mvp_api.dart';
import 'package:cricket_app/ui/mvp_breakdown_sheet.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _player = MvpPlayer(
  playerId: 'p1',
  name: 'Ankit Shah',
  batting: 6.48,
  bowling: 1.8,
  fielding: 0.36,
  total: 8.64,
  runs: 60,
  balls: 40,
  wickets: 1,
  catches: 1,
  items: [
    MvpItem(
      section: 'Batting',
      label: '60 runs',
      detail: '60 Ã· 10 (40 balls)',
      points: 6,
    ),
    MvpItem(
      section: 'Batting',
      label: 'Strike-rate bonus',
      detail: 'SR 150 vs team 120 Â· 8%',
      points: 0.48,
    ),
    MvpItem(
      section: 'Bowling',
      label: 'Wicket #1',
      detail: 'bowled Â· 18 base runs Â· 100%',
      points: 1.8,
    ),
    MvpItem(
      section: 'Fielding',
      label: 'Catch',
      detail: '20% of the wicket points',
      points: 0.36,
    ),
  ],
);

const _aggregate = MvpPlayer(
  playerId: 'p1',
  name: 'Ankit Shah',
  batting: 120,
  bowling: 40,
  fielding: 6,
  total: 166,
  runs: 1200,
  balls: 0,
  wickets: 8,
  catches: 3,
  matches: 6,
  breakdown: MvpBreakdown(
    battingBase: 120,
    battingSrBonus: 6,
    wicketBase: 30,
    milestoneBonus: 4,
    maidenBonus: 2,
    bowlingSrBonus: 0,
    fieldingPoints: 4,
    batting: 126,
    bowling: 36,
    fielding: 4,
  ),
);

Future<void> _show(WidgetTester tester, MvpPlayer player) async {
  await tester.binding.setSurfaceSize(const Size(390, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showMvpBreakdownSheet(context, player),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('match MVP sheet lists every scoring line', (tester) async {
    await _show(tester, _player);

    expect(tester.takeException(), isNull);
    expect(find.text('Ankit Shah'), findsOneWidget);
    expect(find.text('8.640'), findsOneWidget);
    expect(find.text('60 runs'), findsOneWidget);
    expect(find.text('Strike-rate bonus'), findsOneWidget);
    expect(find.text('Wicket #1'), findsOneWidget);
    expect(find.text('Catch'), findsOneWidget);
    expect(find.text('+6.00'), findsOneWidget);
    expect(find.text('+0.48'), findsOneWidget);
    expect(find.textContaining('10 runs = 1 point'), findsOneWidget);
  });

  testWidgets('tournament sheet summarises components and matches', (
    tester,
  ) async {
    await _show(tester, _aggregate);

    expect(tester.takeException(), isNull);
    expect(find.text('6 matches counted'), findsOneWidget);
    expect(find.text('166.000'), findsOneWidget);
    expect(find.text('Runs'), findsOneWidget);
    expect(find.text('Wickets'), findsOneWidget);
    expect(find.text('Wicket milestone bonus'), findsOneWidget);
    expect(find.text('Maidens'), findsOneWidget);
  });

  testWidgets('sheet fits a narrow screen with large text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showMvpBreakdownSheet(context, _player),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.text('Ankit Shah'), findsOneWidget);
  });
}
