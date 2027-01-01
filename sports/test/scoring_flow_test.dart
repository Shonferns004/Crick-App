import 'package:actiscore/data/match_api.dart';
import 'package:actiscore/data/match_details.dart';
import 'package:actiscore/data/scoring_lock.dart';
import 'package:actiscore/ui/bowler_part.dart';
import 'package:actiscore/ui/match_status_sheet.dart';
import 'package:actiscore/ui/out_sheet.dart';
import 'package:actiscore/ui/scorecard_screen.dart';
import 'package:actiscore/ui/scoring_drawer.dart';
import 'package:actiscore/ui/scoring_pad.dart';
import 'package:actiscore/ui/scoring_screen.dart';
import 'package:actiscore/ui/toss_coin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/scoring_server.dart';

/// Scores a match the way a scorer does: toss, players, balls, outs, breaks,
/// the settings and the end.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScoringLock.clear();
  });
  tearDown(MatchApi.stopRetrying);

  Future<void> tapKey(WidgetTester t, String key) async {
    final found = find.byKey(Key(key));
    await t.ensureVisible(found);
    await t.pump();
    await t.tap(found);
    await settle(t);
  }

  Future<void> tapText(WidgetTester t, String text) async {
    await t.tap(find.text(text).last);
    await settle(t);
  }

  Future<void> press(WidgetTester t, PadKey key) => tapKey(t, 'pad-${key.name}');

  /// Undo asks first.
  Future<void> undo(WidgetTester t) async {
    await press(t, PadKey.undo);
    expect(find.text('Undo?'), findsOneWidget);
    await tapText(t, 'Yes');
  }

  Future<void> option(WidgetTester t, ScoringOption option) async {
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    final heading = option.index < ScoringOption.changeSquad.index
        ? null
        : option.index < ScoringOption.changeScorer.index
        ? 'Players Settings'
        : option.index < ScoringOption.help.index
        ? 'Scorer Settings'
        : 'Other Options';
    if (heading != null) await tapText(t, heading);
    await tapKey(t, 'option-${option.name}');
  }

  String named(WidgetTester t, String key) => t
      .widgetList<Text>(
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)),
      )
      .first
      .data!;

  Map<String, dynamic> details(ScoringServer server) =>
      Map<String, dynamic>.from((server.saves.last['match'] as Map)['details'] as Map);

  /// A match with [balls] and seven players a side.
  Future<ScoringServer> start(
    WidgetTester t, {
    List<Map<String, Object?>>? balls,
    Map<String, Object?> extra = const {'overs': 5},
    int players = 7,
  }) async {
    final server = ScoringServer()
      ..players = players
      ..matchExtra = extra;
    if (balls != null) server.balls = balls;
    await openScoring(t, server, const ScoringScreen(matchId: 'm1'));
    return server;
  }

  testWidgets('from the toss to the first ball', (t) async {
    final server = ScoringServer()
      ..players = 5
      ..started = false
      ..balls = []
      ..matchExtra = const {
        'overs': 5,
        'status': 'setup',
        'details': {'tossOpen': true},
      };
    await openScoring(t, server, const ScoringScreen(matchId: 'm1'));
    expect(find.text('Tap to flip the coin'), findsOneWidget);
    expect(find.text('Who won the toss?'), findsOneWidget);
    expect(find.text('Winner of the toss elected to?'), findsOneWidget);

    await t.tap(find.byKey(const Key('toss-coin')));
    await t.pumpAndSettle();
    expect(find.text('Tap on coin to try again'), findsOneWidget);
    await tapKey(t, 'toss-b');
    await tapKey(t, 'toss-bowl');
    await tapText(t, "Let's play");

    // Lions bowl, so Tigers bat first.
    expect(find.text('Batting - Tigers'), findsOneWidget);
    expect(find.text('Bowling - Lions'), findsOneWidget);
    await tapKey(t, 'pick-striker');
    await tapKey(t, 'pick-a2');
    await tapKey(t, 'pick-non-striker');
    expect(find.byKey(const Key('pick-a2')), findsNothing, reason: 'strikes');
    await tapKey(t, 'pick-a1');
    await tapKey(t, 'pick-bowler');
    await tapKey(t, 'pick-b3');
    await tapText(t, 'Start scoring');

    expect(find.text('Lions won the toss and elected to bowl'), findsOneWidget);
    expect(score(t), '0/0 (0.0/5)');
    expect(named(t, 'striker'), 'Player a2');
    expect(find.text('Replace'), findsNWidgets(2), reason: 'not faced yet');
    await tapKey(t, 'side-round');
    await press(t, PadKey.one);
    expect(score(t), '1/0 (0.1/5)');
    expect(named(t, 'striker'), 'Player a1', reason: 'they changed ends');
    final ball = savedBalls(server).single;
    expect([ball['batterId'], ball['nonStrikerId'], ball['bowlerId']], ['a2', 'a1', 'b3']);
    expect((ball['details'] as Map)['side'], 'round');
    expect(details(server).containsKey('tossOpen'), isFalse);
    final match = server.saves.last['match'] as Map;
    expect([match['tossWinnerId'], match['tossDecision']], ['b', 'bowl']);

    await press(t, PadKey.undo);
    expect(find.text('Undo last ball'), findsOneWidget);
    await tapText(t, 'No');
    expect(score(t), '1/0 (0.1/5)');

    // Undo gives the opening pair back, still on the scoring page.
    await undo(t);
    expect(score(t), '0/0 (0.0/5)');
    expect(named(t, 'striker'), 'Player a2');
    expect(find.byType(ScoringPad), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the coin has no pattern', (t) async {
    final sides = <CoinSide>[];
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(child: TossCoin(onFlip: () {}, onLanded: sides.add)),
        ),
      ),
    );
    for (var i = 0; i < 600; i++) {
      await t.tap(find.byKey(const Key('toss-coin')));
      await t.pump();
    }
    expect(sides, hasLength(600));
    final heads = sides.where((side) => side == CoinSide.heads).length;
    var changes = 0;
    for (var i = 1; i < sides.length; i++) {
      if (sides[i] != sides[i - 1]) changes++;
    }
    // Half of them, with so much room that luck alone never fails the test.
    expect(heads, inInclusiveRange(220, 380));
    expect(changes, inInclusiveRange(220, 380));
  });

  testWidgets('over, between and round the wicket slide in and out', (t) async {
    final server = await start(t);
    final over = find.byKey(const Key('side-over'));
    final page = t.getSize(find.byType(ScoringHead)).width;
    expect(over, findsNothing, reason: 'the over has begun');
    await t.tap(find.byKey(const Key('sides')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final far = t.getTopLeft(over).dx;
    expect(far, greaterThan(40), reason: 'comes from the right');
    await settle(t);
    expect(t.getTopLeft(over).dx, 0);
    for (final side in BowlingSide.values) {
      expect(find.text(side.label), findsOneWidget);
    }

    // The choice is seen for a moment, then it goes to the left.
    await t.tap(over);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(t.getTopLeft(over).dx, 0);
    await t.pump(const Duration(milliseconds: 250));
    expect(t.getTopLeft(over).dx, inExclusiveRange(-page, 0));
    await settle(t);
    expect(over, findsNothing);
    expect(
      t.widget<StumpsIcon>(find.byType(StumpsIcon)).side,
      BowlingSide.over,
    );
    await press(t, PadKey.one);
    expect((savedBalls(server).last['details'] as Map)['side'], 'over');

    // Open when the next ball is scored: it makes room for the balls.
    await t.tap(find.byKey(const Key('sides')));
    await settle(t);
    expect(over, findsOneWidget);
    await press(t, PadKey.dot);
    expect(over, findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the lines between the keys go all the way', (t) async {
    await start(t);
    final pad = t.getRect(find.byType(ScoringPad));
    final lines = [
      for (final line in find
          .descendant(
            of: find.byType(ScoringPad),
            matching: find.byWidgetPredicate(
              (w) => w is SizedBox && w.height == 1 && w.child is ColoredBox,
            ),
          )
          .evaluate())
        (line.renderObject! as RenderBox).size.width,
    ]..sort();
    expect(lines, hasLength(4));
    expect(lines.last, pad.width);
    expect(lines[2], closeTo(pad.width * 3 / 4, 2));
    expect(lines.first, closeTo(pad.width / 4, 2));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a low battery: said once, then only the red sign', (t) async {
    const channel = MethodChannel('actiscore/battery');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 9);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await start(t);
    expect(find.text('Phone battery is low'), findsOneWidget);
    await tapText(t, 'Not now');
    expect(find.text('Phone battery is low'), findsNothing);
    expect(find.byTooltip('Low battery'), findsOneWidget);
    await t.tap(find.byTooltip('Low battery'));
    await settle(t);
    await tapText(t, 'Change scorer');
    expect(find.textContaining('QR'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('scorer notes, more overs, and a penalty ends the innings', (t) async {
    final server = await start(t);
    await option(t, ScoringOption.notes);
    await tapKey(t, 'note-New ball change');
    expect(find.byKey(const Key('note')), findsNothing);
    await tapText(t, 'Ok');
    await option(t, ScoringOption.notes);
    await tapKey(t, 'note-Other notes');
    await t.enterText(find.byKey(const Key('note')), 'Floodlights on');
    await settle(t);
    await tapText(t, 'Ok');
    expect(
      [for (final note in details(server)['notes'] as List) (note as Map)['text']],
      ['New ball change', 'Floodlights on'],
    );

    await option(t, ScoringOption.changeOvers);
    await t.enterText(find.byKey(const Key('match-overs')), '0');
    await tapText(t, 'Ok');
    expect(find.text('Enter overs from 1 to 999'), findsOneWidget);
    await t.enterText(find.byKey(const Key('match-overs')), '120');
    await tapText(t, 'Ok');
    expect((server.saves.last['match'] as Map)['overs'], 120);
    expect(score(t), endsWith('/120)'));

    await option(t, ScoringOption.endInnings);
    expect(find.text('End innings'), findsOneWidget);
    for (final card in ['All out', 'Declare innings', 'Penalty']) {
      expect(find.text(card), findsOneWidget);
    }
    await tapKey(t, 'end-Penalty');
    await tapText(t, 'Ok');
    expect((details(server)['ended'] as Map)['1'], 'Penalty');
    expect(find.text('Batting - Lions'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('skip while the shot still runs answers once', (t) async {
    final server = await start(t, balls: [scoredBall(1, 1)]);
    await press(t, PadKey.four);
    final wheel = find.byKey(const Key('wagon-wheel'));
    await t.tapAt(t.getCenter(wheel) + const Offset(60, 20));
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.text('Skip'));
    await settle(t);
    expect(wheel, findsNothing);
    expect(find.byType(ScoringScreen), findsOneWidget);
    expect(savedBalls(server), hasLength(2));
    expect(savedBalls(server).last['runsBat'], 4);
  });

  testWidgets('leaving the toss asks first', (t) async {
    final server = ScoringServer()
      ..started = false
      ..balls = []
      ..matchExtra = const {'status': 'setup', 'details': {'tossOpen': true}};
    await openScoring(t, server, const ScoringScreen(matchId: 'm1'));
    await t.tap(find.byTooltip('Back'));
    await settle(t);
    expect(find.textContaining('Leave match'), findsWidgets);
    await tapText(t, 'No');
    expect(find.text('Who won the toss?'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('every key of the pad', (t) async {
    final server = await start(t, balls: [scoredBall(1, 0)]);
    Map<String, dynamic> last() => savedBalls(server).last;

    await press(t, PadKey.four);
    expect(find.text('Select Shot Area'), findsOneWidget);
    await t.tapAt(t.getCenter(find.byKey(const Key('wagon-wheel'))) + const Offset(60, 20));
    await settle(t);
    expect(last()['runsBat'], 4);
    expect((last()['details'] as Map)['shot'], ShotArea.deepMidWicket.name);

    await press(t, PadKey.more);
    expect(find.textContaining('will not be considered boundaries'), findsOneWidget);
    await t.enterText(find.byKey(const Key('runs')), '4');
    await tapText(t, 'Ok');
    expect(last()['runsBat'], 4);
    expect((last()['details'] as Map)['ran'], isTrue, reason: 'no boundary');
    await undo(t);
    await press(t, PadKey.more);
    await t.enterText(find.byKey(const Key('runs')), '5');
    await tapText(t, 'Ok');
    expect(last()['runsBat'], 5);
    expect(score(t), '9/0 (0.3/5)');
    expect(named(t, 'striker'), 'Player a2', reason: 'five runs change ends');

    await press(t, PadKey.wide);
    await tapText(t, 'WD + 2');
    expect([last()['extraType'], last()['extraRuns']], ['wide', 3]);
    expect(score(t), '12/0 (0.3/5)', reason: 'a wide is bowled again');

    await press(t, PadKey.noBall);
    await tapText(t, 'NB + 1');
    await tapText(t, 'Bye');
    expect(last()['extraType'], 'noBall');
    expect((last()['details'] as Map)['via'], 'bye');
    expect(score(t), '14/0 (0.3/5)');

    // One to four are scored at a tap, "+" takes any number.
    await press(t, PadKey.legBye);
    expect(find.text('Ok'), findsNothing);
    await tapKey(t, 'byes-2');
    expect([last()['extraType'], last()['extraRuns']], ['legBye', 2]);
    await press(t, PadKey.bye);
    await tapKey(t, 'byes-more');
    await t.enterText(find.byKey(const Key('runs')), '21');
    await tapText(t, 'Ok');
    expect(find.text('That is more than 20 runs'), findsOneWidget);
    await t.enterText(find.byKey(const Key('runs')), '1');
    await tapText(t, 'Ok');
    expect([last()['extraType'], last()['extraRuns']], ['bye', 1]);
    expect(score(t), '17/0 (0.5/5)');

    // "+" of a wide and a no ball: the sum, and where the runs came from.
    await press(t, PadKey.wide);
    await tapText(t, '+');
    await t.enterText(find.byKey(const Key('runs')), '7');
    await settle(t);
    expect(find.text('=  8'), findsOneWidget);
    await tapText(t, 'Ok');
    expect([last()['extraType'], last()['extraRuns']], ['wide', 8]);
    await undo(t);
    await press(t, PadKey.noBall);
    await tapText(t, '+');
    await t.enterText(find.byKey(const Key('runs')), '3');
    await tapText(t, 'Ok');
    expect(
      find.text('Select bye, leg bye or from bat option.'),
      findsOneWidget,
    );
    await tapText(t, 'From Bat');
    await tapText(t, 'Ok');
    expect([last()['extraType'], last()['runsBat']], ['noBall', 3]);
    expect((last()['details'] as Map?)?['via'], isNull);
    await undo(t);
    expect(score(t), '17/0 (0.5/5)');

    // A closed question records nothing.
    await press(t, PadKey.six);
    await t.tapAt(const Offset(200, 20));
    await settle(t);
    expect(score(t), '17/0 (0.5/5)');
    final count = savedBalls(server).length;
    await undo(t);
    expect(savedBalls(server).length, count - 1);
    expect(score(t), '16/0 (0.4/5)');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('ways out: the short list, all of them, and who is out', (t) async {
    final server = await start(t, balls: [scoredBall(1, 1)]);
    await press(t, PadKey.out);
    expect(find.text('Select Out Type'), findsOneWidget);
    for (final kind in OutKind.values) {
      expect(
        find.text(kind.label),
        kind.index < OutKind.first ? findsOneWidget : findsNothing,
      );
    }
    await tapText(t, 'Show More');
    for (final kind in OutKind.values) {
      expect(find.text(kind.label), findsOneWidget);
    }
    await tapText(t, 'Show Less');
    expect(find.text('Timed Out'), findsNothing);

    // The batter at the other end is run out by b4 after one run.
    await tapKey(t, 'out-runOut');
    await tapKey(t, 'who-a1');
    await tapKey(t, 'fielder');
    expect(find.text('Select fielder'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'b4');
    await settle(t);
    expect(find.byKey(const Key('pick-b2')), findsNothing);
    await tapKey(t, 'pick-b4');
    await tapText(t, 'Out');

    // Who is left, and nobody is chosen for the scorer.
    expect(find.text('Select next batter'), findsOneWidget);
    expect(find.text('Yet to bat (5)'), findsOneWidget);
    expect(find.byKey(const Key('pick-a2')), findsNothing, reason: 'bats');
    expect(find.text('Next in batting order'), findsOneWidget);
    expect(find.text('Tigers: 1/1 at 0.2'), findsOneWidget);
    await tapText(t, 'Continue Scoring');
    expect(find.text('Select next batter'), findsOneWidget, reason: 'choose');
    await tapKey(t, 'pick-a5');
    await tapText(t, 'Continue Scoring');

    // Only the scorer saw who ran to which end.
    expect(find.text('Who is on strike?'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    await tapKey(t, 'strike-a5');
    await tapText(t, 'Ok');
    expect(named(t, 'striker'), 'Player a5');
    expect(named(t, 'non-striker'), 'Player a2');
    final out = savedBalls(server)[1];
    expect(
      [out['wicketType'], out['dismissedPlayerId'], out['fielderId']],
      ['runOut', 'a1', 'b4'],
    );
    expect(score(t), '1/1 (0.2/5)');

    // Mankaded: no ball is bowled.
    await press(t, PadKey.out);
    await tapText(t, 'Show More');
    await tapKey(t, 'out-mankaded');
    await tapText(t, 'Out');
    await tapKey(t, 'pick-a3');
    await tapText(t, 'Continue Scoring');
    expect(find.text('Who is on strike?'), findsNothing);
    expect(score(t), '1/2 (0.2/5)');
    await undo(t);
    expect(score(t), '1/1 (0.2/5)');
    expect({named(t, 'striker'), named(t, 'non-striker')}, {'Player a2', 'Player a5'});
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('bowled is out at once; a mistake can be taken back', (t) async {
    final server = await start(t, balls: [scoredBall(1, 4)]);
    await press(t, PadKey.out);
    await tapKey(t, 'out-bowled');
    expect(find.text('Select next batter'), findsOneWidget);
    expect(savedBalls(server).last['wicketType'], 'bowled');

    // Back: was the wicket a mistake?
    await t.tap(find.byTooltip('Back').last);
    await settle(t);
    await tapText(t, 'No');
    expect(find.text('Select next batter'), findsOneWidget);
    await t.tap(find.byTooltip('Back').last);
    await settle(t);
    await tapText(t, 'Yes');
    expect(find.byType(ScoringPad), findsOneWidget);
    expect(score(t), '4/0 (0.1/5)');
    expect(named(t, 'striker'), 'Player a1');

    await press(t, PadKey.out);
    await tapKey(t, 'out-lbw');
    await tapKey(t, 'pick-a4');
    await tapText(t, 'Continue Scoring');
    expect(find.text('Who is on strike?'), findsNothing);
    expect(score(t), '4/1 (0.2/5)');
    expect(named(t, 'striker'), 'Player a4');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a brilliant catch: fielder, shot area, next batter, strike', (t) async {
    final server = await start(t, balls: [scoredBall(1, 0)]);
    await press(t, PadKey.out);
    await tapKey(t, 'out-caught');
    expect(find.text('Who?'), findsOneWidget);
    expect(find.byKey(const Key('who-a1')), findsOneWidget);
    expect(find.byKey(const Key('who-a2')), findsNothing);
    await tapText(t, 'Out');
    expect(find.text('No fielder is selected. Continue?'), findsOneWidget);
    await tapText(t, 'No');
    await tapKey(t, 'fielder');
    await tapKey(t, 'pick-b6');
    await tapText(t, 'Brilliant catch');
    await tapText(t, 'Out');
    expect(find.text('Select Shot Area'), findsOneWidget);
    await tapText(t, 'Skip');
    await tapKey(t, 'pick-a3');
    await tapText(t, 'Continue Scoring');
    await tapText(t, 'Ok');
    final ball = savedBalls(server).last;
    expect([ball['wicketType'], ball['fielderId']], ['caught', 'b6']);
    expect((ball['details'] as Map)['brilliant'], isTrue);
    expect({named(t, 'striker'), named(t, 'non-striker')}, {'Player a3', 'Player a2'});
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the back arrow asks for the match status', (t) async {
    final server = await start(t);
    await t.tap(find.byTooltip('Back'));
    await settle(t);
    expect(find.text('Set match status'), findsOneWidget);
    expect(find.text('Need help?'), findsOneWidget);
    for (final pause in MatchPause.values) {
      expect(find.text(pause.label), findsOneWidget);
    }
    await t.tapAt(const Offset(200, 20));
    await settle(t);
    expect(find.byType(ScoringPad), findsOneWidget, reason: 'only closed');

    // From the settings the scorer stays on the page.
    await option(t, ScoringOption.breaks);
    await tapKey(t, 'pause-drinks');
    await t.tap(find.byTooltip('Done'));
    await settle(t);
    expect(details(server)['break'], 'Drinks');
    expect(find.text('Break: Drinks'), findsOneWidget);
    await tapText(t, 'Resume');
    expect(find.text('Break: Drinks'), findsNothing);
    expect(details(server).containsKey('break'), isFalse);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a wrong bowler, other ends and a batter who did not face', (t) async {
    final server = await start(t, balls: [scoredBall(1, 0), scoredBall(2, 0)]);
    await t.tap(find.byKey(const Key('bowler')));
    await settle(t);
    expect(find.text('Bowls now'), findsOneWidget);
    await tapKey(t, 'pick-b5');
    await tapKey(t, 'bowler-whole');
    expect({for (final ball in savedBalls(server)) ball['bowlerId']}, {'b5'});

    await t.tap(find.byKey(const Key('non-striker')));
    await settle(t);
    expect(named(t, 'striker'), 'Player a2');
    await tapText(t, 'Replace');
    expect(find.text('Who do you want to change?'), findsOneWidget);
    await tapText(t, 'Ok');
    expect(find.text('Select batter to replace Player a2'), findsOneWidget);
    await tapKey(t, 'pick-a6');
    expect(
      find.text(
        'All records of Player a2 will be transferred to Player a6. Continue?',
      ),
      findsOneWidget,
    );
    await tapText(t, 'Yes');
    expect(named(t, 'striker'), 'Player a6');
    await press(t, PadKey.one);
    expect(savedBalls(server).last['batterId'], 'a6');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('declare, chase with a revised target, and the result', (t) async {
    final server = await start(t, balls: [
      scoredBall(1, 4),
      scoredBall(2, 4),
      scoredBall(3, 2),
    ]);
    await option(t, ScoringOption.endInnings);
    await tapKey(t, 'end-Declared');
    await tapText(t, 'Ok');
    expect(find.text('Batting - Lions'), findsOneWidget);
    expect((details(server)['ended'] as Map)['1'], 'Declared');
    await tapKey(t, 'pick-striker');
    await tapKey(t, 'pick-b1');
    await tapKey(t, 'pick-non-striker');
    await tapKey(t, 'pick-b2');
    await tapKey(t, 'pick-bowler');
    await tapKey(t, 'pick-a7');
    await tapText(t, 'Start scoring');
    expect(find.text('Lions need 11 runs in 30 balls'), findsOneWidget);

    await press(t, PadKey.six);
    await tapText(t, 'Skip');
    await press(t, PadKey.four);
    await tapText(t, 'Skip');
    expect(find.text('Lions need 1 run in 28 balls'), findsOneWidget);
    await press(t, PadKey.one);
    expect(find.text('Match complete'), findsOneWidget);
    await tapText(t, 'Save result');
    expect(find.byType(ScorecardScreen), findsOneWidget);
    final match = server.saves.last['match'] as Map;
    expect(match['status'], 'completed');
    expect(match['resultText'], 'Lio won by 6 wickets');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an innings that is over can be reviewed and undone', (t) async {
    await start(
      t,
      extra: const {'overs': 1},
      balls: [for (var i = 1; i <= 5; i++) scoredBall(i, 1)],
    );
    await press(t, PadKey.dot);
    expect(find.text('Innings complete'), findsWidgets);
    await tapText(t, 'Review');
    expect(find.byType(ScoringPad), findsNothing);
    expect(find.text('Start 2nd innings'), findsOneWidget);
    await tapText(t, 'Undo last ball');
    await tapText(t, 'Yes');
    expect(find.byType(ScoringPad), findsOneWidget);
    expect(score(t), '5/0 (0.5/1)');
    await press(t, PadKey.dot);
    await tapText(t, 'Start 2nd innings');
    expect(find.text('Batting - Lions'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an abandoned match has no winner', (t) async {
    final server = await start(t);
    await option(t, ScoringOption.endMatch);
    await t.tap(find.text('Match Abandoned'));
    await settle(t);
    await tapText(t, 'Ok');
    expect(find.byType(ScorecardScreen), findsOneWidget);
    final match = server.saves.last['match'] as Map;
    expect(match['status'], 'abandoned');
    await t.pumpWidget(const SizedBox());
  });
}
