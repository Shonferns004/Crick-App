import 'package:actiscore/data/models.dart';
import 'package:actiscore/domain/scoring_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const engine = ScoringEngine();
const order = [
  'bat1',
  'bat2',
  'bat3',
  'bat4',
  'bat5',
  'bat6',
  'bat7',
  'bat8',
  'bat9',
  'bat10',
  'bat11',
];

Innings innings({int? target}) => Innings(
  id: 'i1',
  matchId: 'm1',
  battingTeamId: 't1',
  bowlingTeamId: 't2',
  number: 1,
  target: target,
);

BallEvent ball({
  required int seq,
  String batter = 'bat1',
  String nonStriker = 'bat2',
  String bowler = 'bowl1',
  int runs = 0,
  int extras = 0,
  ExtraType type = ExtraType.none,
  WicketType? wicket,
  String? dismissed,
}) => BallEvent(
  id: 'e$seq',
  inningsId: 'i1',
  seq: seq,
  batterId: batter,
  nonStrikerId: nonStriker,
  bowlerId: bowler,
  runsBat: runs,
  extraRuns: extras,
  extraType: type,
  isWicket: wicket != null,
  wicketType: wicket,
  dismissedPlayerId: dismissed,
);

void main() {
  test('this over starts again with the first ball of the next over', () {
    final events = [
      for (var i = 1; i <= 6; i++) ball(seq: i),
      ball(seq: 7, extras: 1, type: ExtraType.wide),
      ball(seq: 8, runs: 4),
    ];
    List<int> seqs(int count) =>
        [for (final event in ballsOfThisOver(events.take(count).toList())) event.seq];
    expect(seqs(0), isEmpty);
    expect(seqs(6), [1, 2, 3, 4, 5, 6]);
    expect(seqs(7), [7]);
    expect(seqs(8), [7, 8]);
  });

  test('a maiden is an over without runs charged to its bowler', () {
    const none = ExtraType.none;
    int maidens(List<(int, int, ExtraType)> over, {String lastBowler = 'bowl1'}) {
      final events = [
        for (final (i, (runs, extras, type)) in over.indexed)
          ball(
            seq: i + 1,
            runs: runs,
            extras: extras,
            type: type,
            bowler: i == over.length - 1 ? lastBowler : 'bowl1',
          ),
      ];
      return engine
          .compute(
            innings: innings(),
            events: events,
            battingOrder: order,
            oversLimit: 20,
          )
          .bowlers['bowl1']!
          .maidens;
    }

    final dots = List.filled(6, (0, 0, none));
    expect(maidens(dots), 1);
    expect(maidens(dots.sublist(1)), 0);
    expect(maidens([...dots.sublist(1), (1, 0, none)]), 0);
    // Leg byes are not charged to the bowler, a wide is.
    expect(maidens([...dots.sublist(1), (0, 1, ExtraType.legBye)]), 1);
    expect(maidens([(0, 1, ExtraType.wide), ...dots]), 0);
    expect(maidens(dots, lastBowler: 'bowl2'), 0);
  });

  test('counts a simple over and swaps strike at the end', () {
    final events = [
      ball(seq: 1, runs: 1),
      ball(seq: 2, nonStriker: 'bat1', batter: 'bat2', runs: 0),
      ball(seq: 3, batter: 'bat1', nonStriker: 'bat2', runs: 0),
      ball(seq: 4, batter: 'bat2', nonStriker: 'bat1', runs: 0),
      ball(seq: 5, batter: 'bat1', nonStriker: 'bat2', runs: 0),
      ball(seq: 6, batter: 'bat2', nonStriker: 'bat1', runs: 0),
    ];
    final s = engine.compute(
      innings: innings(),
      battingOrder: order,
      events: events,
      oversLimit: 20,
    );
    expect(s.runs, 1);
    expect(s.legalBalls, 6);
    expect(s.oversText, '1.0');
    expect(s.wickets, 0);
    // Strike flips after the odd run, then again at the end of the over,
    // so the same batter who took the single is on strike for the next over.
    expect(s.strikerId, 'bat1');
  });

  test('wide does not count as a legal delivery', () {
    final s = engine.compute(
      innings: innings(),
      battingOrder: order,
      events: [ball(seq: 1, extras: 1, type: ExtraType.wide)],
      oversLimit: 20,
    );
    expect(s.legalBalls, 0);
    expect(s.runs, 1);
    expect(s.extrasWide, 1);
    expect(s.batters['bat1']!.balls, 0);
    expect(s.currentBowler!.runs, 1);
  });

  test('byes are not charged to the bowler', () {
    final s = engine.compute(
      innings: innings(),
      battingOrder: order,
      events: [ball(seq: 1, extras: 2, type: ExtraType.bye)],
      oversLimit: 20,
    );
    expect(s.runs, 2);
    expect(s.extrasBye, 2);
    expect(s.currentBowler!.runs, 0);
    expect(
      s.strikerId,
      'bat1',
      reason: 'two byes is an even number, so the strike does not change',
    );
  });

  test('wicket brings the next batter in at the same end', () {
    final s = engine.compute(
      innings: innings(),
      battingOrder: order,
      events: [ball(seq: 1, wicket: WicketType.bowled)],
      oversLimit: 20,
    );
    expect(s.wickets, 1);
    expect(s.runs, 0);
    expect(s.batters['bat1']!.isOut, isTrue);
    expect(s.strikerId, 'bat3');
    expect(s.nonStrikerId, 'bat2');
    expect(s.fallOfWickets.single.wicket, 1);
  });

  test('chase finishes when the target is reached', () {
    final s = engine.compute(
      innings: innings(target: 10),
      battingOrder: order,
      events: [ball(seq: 1, runs: 4), ball(seq: 2, runs: 6)],
      oversLimit: 20,
      target: 10,
    );
    expect(s.isComplete, isTrue);
    expect(s.completionReason, 'target');
    expect(s.runs, 10);
  });

  test('all out ends the innings', () {
    var seq = 0;
    final events = <BallEvent>[];
    // 10 wickets with 11 batters.
    for (var i = 0; i < 10; i++) {
      seq++;
      events.add(
        ball(
          seq: seq,
          batter: 'bat${i + 1}',
          nonStriker: 'bat${i + 2}',
          wicket: WicketType.bowled,
        ),
      );
    }
    final s = engine.compute(
      innings: innings(),
      battingOrder: order,
      events: events,
      oversLimit: 20,
    );
    expect(s.wickets, 10);
    expect(s.isComplete, isTrue);
    expect(s.completionReason, 'all out');
  });

  test('boundaries and strike rate are tracked', () {
    final s = engine.compute(
      innings: innings(),
      battingOrder: order,
      events: [
        ball(seq: 1, runs: 4),
        ball(seq: 2, batter: 'bat2', nonStriker: 'bat1', runs: 6),
        ball(seq: 3, batter: 'bat1', nonStriker: 'bat2', runs: 1),
      ],
      oversLimit: 20,
    );
    expect(s.runs, 11);
    expect(s.batters['bat1']!.fours, 1);
    expect(s.batters['bat2']!.sixes, 1);
    expect(s.batters['bat1']!.runs, 5);
    expect(s.batters['bat1']!.balls, 2);
  });

  group('strike', () {
    String? strikerAfter({int runs = 0, int extras = 0, ExtraType type = ExtraType.none}) => engine
        .compute(
          innings: innings(),
          battingOrder: order,
          events: [ball(seq: 1, runs: runs, extras: extras, type: type)],
          oversLimit: 20,
        )
        .strikerId;

    test('a wide or no-ball keeps the strike unless the batters ran', () {
      expect(strikerAfter(extras: 1, type: ExtraType.wide), 'bat1');
      expect(strikerAfter(extras: 2, type: ExtraType.wide), 'bat2');
      expect(strikerAfter(extras: 5, type: ExtraType.wide), 'bat1');
      expect(strikerAfter(extras: 1, type: ExtraType.noBall), 'bat1');
      expect(strikerAfter(runs: 1, extras: 1, type: ExtraType.noBall), 'bat2');
      expect(strikerAfter(runs: 4, extras: 1, type: ExtraType.noBall), 'bat1');
    });

    test('runs, byes and leg byes still change it', () {
      expect(strikerAfter(runs: 1), 'bat2');
      expect(strikerAfter(runs: 2), 'bat1');
      expect(strikerAfter(extras: 1, type: ExtraType.bye), 'bat2');
      expect(strikerAfter(extras: 3, type: ExtraType.legBye), 'bat2');
      expect(strikerAfter(extras: 5, type: ExtraType.penalty), 'bat1');
    });
  });

  group('retired hurt', () {
    InningsState play(List<BallEvent> events, {int players = 11}) =>
        engine.compute(
          innings: innings(),
          battingOrder: order.take(players).toList(),
          events: events,
          oversLimit: 20,
        );
    BallEvent hurt(int seq, String batter, String partner) => ball(
      seq: seq,
      batter: batter,
      nonStriker: partner,
      wicket: WicketType.retiredHurt,
      dismissed: batter,
    );
    BallEvent out(int seq, String batter, String partner) => ball(
      seq: seq,
      batter: batter,
      nonStriker: partner,
      wicket: WicketType.bowled,
      dismissed: batter,
    );

    test('brings in the next batter without a wicket', () {
      final state = play([ball(seq: 1, runs: 4), hurt(2, 'bat1', 'bat2')]);
      expect(state.wickets, 0);
      expect(state.fallOfWickets, isEmpty);
      expect(state.bowlers['bowl1']!.wickets, 0);
      expect(state.strikerId, 'bat3');
      expect(state.nonStrikerId, 'bat2');
      final batter = state.batters['bat1']!;
      expect(batter.isOut, isFalse);
      expect(batter.retiredHurt, isTrue);
      expect(batter.atCrease, isFalse);
      expect(batter.dismissal, 'Retired hurt');
      expect(state.yetToBat, isNot(contains('bat1')));
      expect(state.partnershipRuns, 0);
      expect(hurt(2, 'bat1', 'bat2').display, '•');
    });

    test('they return when nobody else is left, and can then be out', () {
      final events = [
        hurt(1, 'bat1', 'bat2'),
        out(2, 'bat3', 'bat2'),
        out(3, 'bat4', 'bat2'),
      ];
      var state = play(events.sublist(0, 2), players: 4);
      expect(state.strikerId, 'bat4', reason: 'bat4 has not batted yet');
      state = play(events, players: 4);
      expect(state.isComplete, isFalse);
      expect(state.wickets, 2);
      expect(state.strikerId, 'bat1');
      state = play([...events, ball(seq: 4, runs: 2)], players: 4);
      expect(state.batters['bat1']!.retiredHurt, isFalse);
      expect(state.batters['bat1']!.dismissal, isEmpty);
      state = play([...events, out(4, 'bat1', 'bat2')], players: 4);
      expect(state.isComplete, isTrue);
      expect(state.completionReason, 'all out');
      expect(state.wickets, 3);
    });

    test('ends the innings when nobody can replace them', () {
      final state = play([
        out(1, 'bat1', 'bat2'),
        out(2, 'bat3', 'bat2'),
        hurt(3, 'bat4', 'bat2'),
      ], players: 4);
      expect(state.isComplete, isTrue);
      expect(state.wickets, 2);
    });
  });

  test('openers other than the first two in the order', () {
    final state = engine.compute(
      innings: innings(),
      battingOrder: order,
      events: [
        ball(seq: 1, batter: 'bat3', nonStriker: 'bat4'),
        ball(
          seq: 2,
          batter: 'bat3',
          nonStriker: 'bat4',
          wicket: WicketType.bowled,
          dismissed: 'bat3',
        ),
      ],
      oversLimit: 20,
    );
    expect(state.strikerId, 'bat1');
    expect(state.yetToBat, contains('bat2'));
  });
}
