import 'package:actiscore/data/cricket_career.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/player_performance_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CareerInnings _innings({
  required String id,
  required int runs,
  required int balls,
  String dismissal = 'Caught (f1)',
  bool out = true,
  int fours = 0,
  int sixes = 0,
}) => CareerInnings(
  matchId: 'm_$id',
  inningsId: 'i_$id',
  matchLabel: 'ActiScore League',
  date: DateTime(2026, 12, 4),
  tournament: 'ActiScore League',
  venue: 'Mumbai',
  teamId: 't1',
  teamName: 'Mumbai',
  opponentId: 't2',
  opponentName: 'Delhi',
  runs: runs,
  balls: balls,
  fours: fours,
  sixes: sixes,
  isOut: out,
  dismissal: out ? dismissal : '',
  matchOvers: 20,
  resultText: 'Mumbai won',
  isWin: true,
  isLoss: false,
);

final _career = CricketCareer(
  linkedPlayerId: 'p1',
  linkedPlayerName: 'Ankit Shah',
  matches: 6,
  innings: 6,
  runs: 214,
  balls: 132,
  fours: 18,
  sixes: 9,
  notOuts: 1,
  dismissals: 5,
  highestScore: 72,
  highestNotOut: false,
  thirties: 1,
  fifties: 1,
  hundreds: 0,
  twoHundreds: 0,
  ducks: 0,
  wins: 4,
  losses: 2,
  recent: [
    _innings(id: '1', runs: 43, balls: 27, fours: 4, sixes: 2),
    _innings(id: '2', runs: 12, balls: 14, dismissal: 'Bowled'),
    _innings(id: '3', runs: 58, balls: 31, fours: 5, sixes: 3, out: false),
    _innings(id: '4', runs: 0, balls: 2, dismissal: 'LBW'),
    _innings(id: '5', runs: 72, balls: 40, fours: 7, sixes: 3),
    _innings(id: '6', runs: 29, balls: 18, dismissal: 'Run out'),
  ],
  matchIds: {'m_1', 'm_2', 'm_3', 'm_4', 'm_5', 'm_6'},
  winners: {'m_1': 't1', 'm_2': 't2'},
  bowling: const BowlingCareer(
    innings: 3,
    balls: 66,
    runs: 58,
    wickets: 5,
    maidens: 1,
    dotBalls: 30,
    fours: 6,
    sixes: 2,
    caught: 3,
    bowled: 1,
    lbw: 1,
    stumped: 0,
    bestWickets: 3,
    bestRuns: 14,
    recent: [
      BowlingInnings(
        matchId: 'm_1',
        matchLabel: 'ActiScore League',
        date: null,
        teamName: 'Mumbai',
        opponentName: 'Delhi',
        balls: 24,
        runs: 18,
        wickets: 3,
        maidens: 1,
        fours: 2,
        sixes: 0,
        dotBalls: 12,
        resultText: 'Mumbai won',
      ),
    ],
  ),
);

Widget _harness({CricketCareer? career}) => AppScope(
  state: AppState(CricketRepository()),
  child: MaterialApp(
    theme: AppTheme.build(),
    home: PlayerPerformanceScreen(
      initialCareer: career,
      initialProfile: const {
        'name': 'Ankit Shah',
        'avatarUrl': '',
        'battingStyle': 'Right-handed',
        'bowlingStyle': 'Right-arm medium',
        'role': 'Wicket-keeper batter',
        'playerId': 'p1',
      },
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  double width, {
  double textScale = 1.0,
  CricketCareer? career,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(Size(width, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(_harness(career: career));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('batting tab renders form, aggregates and sections', (
    tester,
  ) async {
    await _pump(tester, 390, career: _career);

    expect(tester.takeException(), isNull);
    expect(find.text('Current form'), findsOneWidget);
    expect(find.text('Score'), findsOneWidget);
    expect(find.text('Total runs in last 5 innings'), findsOneWidget);
    expect(find.text('Strike rate'), findsOneWidget);
    expect(find.text('Playing style'), findsNothing);
    expect(find.text('Shots analysis'), findsOneWidget);
    expect(find.text('Wagon wheel'), findsNothing);
  });

  testWidgets('bowling tab renders figures and career card', (tester) async {
    await _pump(tester, 390, career: _career);

    await tester.tap(find.text('Bowling'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.text('O-M-R-W'), findsOneWidget);
    expect(find.text('Career bowling'), findsOneWidget);
    expect(find.text('Economy'), findsOneWidget);
  });

  testWidgets('compare and face off prompt for a player', (tester) async {
    await _pump(tester, 390, career: _career);

    await tester.tap(find.text('Compare'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Select player'), findsWidgets);

    await tester.tap(find.text('Face off'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(
      find.text('Select a player to see how the two did in the same matches.'),
      findsOneWidget,
    );
  });

  testWidgets('tabs hold up on a narrow phone with large text', (tester) async {
    await _pump(tester, 320, textScale: 1.4, career: _career);

    for (final label in ['Bowling', 'Compare', 'Face off']) {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: '$label overflowed');
    }
  });

  testWidgets('unlinked player sees the link prompt', (tester) async {
    await _pump(tester, 390);

    expect(find.text('No player linked'), findsOneWidget);
  });
}
