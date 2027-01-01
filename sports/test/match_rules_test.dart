import 'package:actiscore/data/match_details.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/domain/ball_input.dart';
import 'package:actiscore/domain/dls.dart';
import 'package:actiscore/domain/scoring_engine.dart';
import 'package:actiscore/ui/powerplay_screen.dart';
import 'package:flutter_test/flutter_test.dart';

const _batters = ['a', 'b', 'c', 'd'];

/// Balls one after the other, all by 'a' with 'b' at the other end.
List<BallEvent> balls(List<BallInput> inputs) => [
  for (final (i, input) in inputs.indexed)
    BallEvent(
      id: 'e$i',
      inningsId: 'i1',
      seq: i + 1,
      batterId: 'a',
      nonStrikerId: 'b',
      bowlerId: 'x',
      runsBat: input.runsBat,
      extraRuns: input.extraRuns,
      extraType: input.extraType,
      isWicket: input.wicketType != null,
      wicketType: input.wicketType,
      dismissedPlayerId: input.dismissedId,
      fielderId: input.fielderId,
      details: input.details,
    ),
];

InningsState score(
  List<BallInput> inputs, {
  int overs = 20,
  int? target,
  bool lastBatter = false,
}) => const ScoringEngine().compute(
  innings: const Innings(
    id: 'i1',
    matchId: 'm1',
    battingTeamId: 't1',
    bowlingTeamId: 't2',
    number: 1,
  ),
  battingOrder: _batters,
  events: balls(inputs),
  oversLimit: overs,
  target: target,
  lastBatter: lastBatter,
);

void main() {
  const usual = MatchRules();

  test('a four that was run is no boundary', () {
    final s = score([BallInput.runs(4), BallInput.runs(4, ran: true)]);
    expect([s.runs, s.batters['a']!.fours], [8, 1]);
    final six = score([BallInput.runs(6, ran: true), BallInput.runs(6)]);
    expect([six.runs, six.batters['a']!.sixes], [12, 1]);
  });

  test('wides and no-balls as the match rules say', () {
    final wide = score([BallInput.wide(2, usual)]);
    expect([wide.runs, wide.legalBalls, wide.bowlers['x']!.runs], [3, 0, 3]);
    const counted = MatchRules(wideCounts: true, wideRuns: 2);
    final ball = score([BallInput.wide(0, counted)]);
    expect([ball.runs, ball.legalBalls], [2, 1]);
    expect(ball.batters['a']!.balls, 0, reason: 'a wide is not faced');

    final bat = score([BallInput.noBall(4, usual, boundary: true)]);
    expect([bat.runs, bat.batters['a']!.runs, bat.batters['a']!.fours], [5, 4, 1]);
    final byes = score([BallInput.noBall(2, usual, via: 'bye')]);
    expect([byes.runs, byes.batters['a']!.runs], [3, 0]);
    expect(byes.bowlers['x']!.runs, 1, reason: 'byes are not the bowlers fault');
  });

  test('penalty runs are no ball and nobody changes ends', () {
    final s = score([
      BallInput.runs(2),
      const BallInput(extraType: ExtraType.penalty, extraRuns: 5),
    ]);
    expect([s.runs, s.legalBalls, s.strikerId], [7, 1, 'a']);
    expect(s.bowlers['x']!.runs, 2);
  });

  test('ways to go that are a wicket, and ways that are not', () {
    for (final type in WicketType.values) {
      final s = score([BallInput.runs(0).out(type, 'a', fielderId: 'y')]);
      expect(s.wickets, type.isNotOut ? 0 : 1, reason: type.label);
      expect(
        s.bowlers['x']!.wickets,
        type.creditedToBowler ? 1 : 0,
        reason: type.label,
      );
    }
    final mankad = score([
      BallInput.runs(0),
      BallInput.noDelivery.out(
        WicketType.runOut,
        'b',
        fielderId: 'x',
        how: 'mankad',
      ),
    ]);
    expect([mankad.wickets, mankad.legalBalls], [1, 1]);
    expect({mankad.strikerId, mankad.nonStrikerId}, {'a', 'c'});
    final absent = score([BallInput.noDelivery.out(WicketType.absent, 'd')]);
    expect({absent.strikerId, absent.nonStrikerId}, {'a', 'b'});
    expect([absent.wickets, absent.yetToBat.contains('d')], [1, false]);
  });

  test('the last batter bats on alone when the rules say so', () {
    List<BallInput> out(int count) => [
      for (final id in _batters.take(count))
        BallInput.noDelivery.out(WicketType.runOut, id),
    ];
    expect(score(out(3)).isComplete, isTrue);
    expect(score(out(3), lastBatter: true).isComplete, isFalse);
    expect(score(out(4), lastBatter: true).isComplete, isTrue);
  });

  test('words on the scorecard', () {
    String words(BallInput input) =>
        howOut(balls([input]).single, (id) => {'x': 'Xavi', 'y': 'Yash'}[id] ?? id);
    final ball = BallInput.runs(0);
    expect(words(ball.out(WicketType.caught, 'a', fielderId: 'y')), 'c Yash b Xavi');
    expect(words(ball.out(WicketType.caught, 'a', fielderId: 'x')), 'c & b Xavi');
    expect(words(ball.out(WicketType.stumped, 'a', fielderId: 'y')), 'st Yash b Xavi');
    expect(words(ball.out(WicketType.lbw, 'a')), 'lbw b Xavi');
    expect(words(ball.out(WicketType.runOut, 'a')), 'run out');
    expect(words(ball.out(WicketType.absent, 'd')), 'absent');
    expect(
      words(ball.out(WicketType.runOut, 'b', how: 'mankad')),
      'run out (mankaded, Xavi)',
    );
  });

  test('what one ball carries survives being saved', () {
    const details = BallDetails(
      shot: ShotArea.longOn,
      stroke: 'Drive',
      ran: true,
      counts: true,
      given: 2,
      via: 'legBye',
      side: BowlingSide.round,
      how: 'behind',
      brilliant: true,
    );
    final read = BallDetails.fromJson(details.toJson());
    expect(read.toJson(), details.toJson());
    expect([read.brilliant, read.side, read.given], [true, BowlingSide.round, 2]);
    expect(BallDetails.none.toJson(), isNull);
    expect(BallDetails.fromJson(null).brilliant, isFalse, reason: 'older balls');
  });

  test('what a match carries, and one made by an older app', () {
    const old = MatchDetails();
    expect([old.tossOpen, old.breakStatus, old.isRevised], [false, '', false]);
    expect(old.rules.wideRuns, 1);
    final saved = MatchDetails.fromJson({
      'break': 'Rain',
      'rules': {'wideRuns': 2, 'lastBatter': true},
      'powerPlays': [
        [1, 2],
        [8],
      ],
      'notes': [
        {'text': 'New ball', 'score': '40/2', 'at': 1},
      ],
    });
    expect([saved.rules.wideRuns, saved.rules.lastBatter], [2, true]);
    expect(saved.powerPlays, [
      [1, 2],
      [8],
    ]);
    expect(saved.notes.single.text, 'New ball');
    expect(saved.change({'break': null}).breakStatus, '');
    const match = Match(
      id: 'm',
      teamAId: 'a',
      teamBId: 'b',
      overs: 10,
      tossWinnerId: 'a',
      tossDecision: TossDecision.bat,
      status: MatchStatus.abandoned,
    );
    expect(match.isOver, isTrue);
    expect(match.liveLabel, 'LIVE');
  });

  test('overs per bowler and powerplay follow the overs', () {
    expect(
      {for (final overs in [1, 3, 5, 6, 10, 20, 50]) overs: oversPerBowlerFor(overs)},
      {1: 1, 3: 1, 5: 2, 6: 2, 10: 2, 20: 4, 50: 10},
    );
    expect(oversPerBowlerFor(0), 0);
    expect([powerPlayFor(20), powerPlayFor(50), powerPlayFor(5)], [6, 10, 2]);
    expect(PowerPlayScreen.inWords(PowerPlayScreen.usual(20)), '1-6');
  });

  test('Duckworth-Lewis: fewer resources, a lower target', () {
    expect(resourcesLeft(300, 0), 100);
    expect(resourcesLeft(0, 0), 0);
    expect(resourcesLeft(120, 10), 0);
    expect(revisedTarget(runs: 250, first: 100, second: 87.5), 219);
    expect(revisedTarget(runs: 250, first: 100, second: 100), 251);
    expect(
      revisedTarget(runs: 200, first: 80, second: 90),
      greaterThan(201),
      reason: 'the second side has more left',
    );
    for (var wickets = 0; wickets < 9; wickets++) {
      expect(
        resourcesLeft(120, wickets),
        greaterThan(resourcesLeft(120, wickets + 1)),
      );
    }
  });
}
