import 'dart:async';

import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/match_api.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/scoring_lock.dart';
import 'package:actiscore/data/scoring_results.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/state/match_controller.dart';
import 'package:actiscore/ui/scorecard_screen.dart';
import 'package:actiscore/ui/scoring_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _ball(int seq, int runs, {bool wicket = false}) => {
  'id': 'm1_i1_$seq',
  'innings_id': 'm1_i1',
  'seq': seq,
  'batter_id': 'a1',
  'non_striker_id': 'a2',
  'bowler_id': 'b1',
  'runs_bat': runs,
  'is_wicket': wicket ? 1 : 0,
  'wicket_type': wicket ? 'bowled' : null,
};

/// Answers like the server, without a network.
class _Server extends ApiClient {
  List<Map<String, Object?>> balls = [_ball(1, 0)];

  /// Extra columns of the match row, e.g. overs_per_bowler.
  Map<String, Object?> matchExtra = const {};
  LockResult lock = const LockResult(ScoringLockState.granted, epoch: 1);
  SaveResult save = SaveResult.saved;
  final takeOvers = <bool>[];
  final saves = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>?> state() async => {
    'teams': [
      for (final (id, name) in [('a', 'Tigers'), ('b', 'Lions')])
        {'id': id, 'name': name, 'short_name': name.substring(0, 3)},
    ],
    'players': [
      for (final id in ['a1', 'a2', 'a3', 'b1', 'b2', 'b3'])
        {'id': id, 'name': 'Player $id', 'team_id': id[0]},
    ],
    'matches': [
      {
        'id': 'm1',
        'team_a_id': 'a',
        'team_b_id': 'b',
        'overs': 2,
        'toss_winner_id': 'a',
        'toss_decision': 'bat',
        'status': 'live',
        ...matchExtra,
      },
    ],
    'innings': [
      {
        'id': 'm1_i1',
        'match_id': 'm1',
        'batting_team_id': 'a',
        'bowling_team_id': 'b',
        'number': 1,
      },
    ],
    'events': balls,
    'matchPlayers': [
      for (final id in ['a1', 'a2', 'a3', 'b1', 'b2', 'b3'])
        {
          'match_id': 'm1',
          'team_id': id[0],
          'player_id': id,
          'batting_order': int.parse(id[1]),
        },
    ],
  };

  @override
  Future<LockResult> lockMatch(
    String matchId,
    String deviceId, {
    bool takeOver = false,
  }) async {
    takeOvers.add(takeOver);
    return takeOver ? const LockResult(ScoringLockState.granted, epoch: 2) : lock;
  }

  @override
  Future<SaveResult> saveMatch(Map<String, dynamic> payload) async {
    saves.add(payload);
    if (hold != null) await hold!.future;
    return save;
  }

  /// Makes a save take as long as the test wants.
  Completer<void>? hold;
  final previews = <Map<String, dynamic>>[];

  @override
  Future<void> previewMatch(Map<String, dynamic> payload) async {
    previews.add(payload);
  }

  @override
  Future<Set<String>?> scorableMatches() async => {'m1'};
}

const _nextBall = BallEvent(
  id: 'm1_i1_2',
  inningsId: 'm1_i1',
  seq: 2,
  batterId: 'a1',
  nonStrikerId: 'a2',
  bowlerId: 'b1',
  runsBat: 4,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(WidgetTester tester, _Server server, Widget page) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final repo = CricketRepository(client: server);
  await repo.refresh();
  await tester.pumpWidget(
    AppScope(
      state: AppState(repo),
      child: MaterialApp(theme: AppTheme.build(), home: page),
    ),
  );
  await _settle(tester);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScoringLock.clear();
  });
  tearDown(MatchApi.stopRetrying);

  test('a refresh keeps balls the server does not have yet', () async {
    final repo = CricketRepository(client: _Server());
    await repo.refresh();
    await repo.addEvent(_nextBall);
    expect(repo.hasUnsaved('m1'), isTrue);

    await repo.refresh();
    expect((await repo.getEvents('m1_i1')).length, 2);

    repo.dropUnsaved('m1');
    await repo.refresh();
    expect((await repo.getEvents('m1_i1')).length, 1);
  });

  test('a save carries the phone and its number', () async {
    final server = _Server();
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);

    final result = await MatchApi(repo).push('m1');

    expect(result.isSaved, isTrue);
    expect(repo.hasUnsaved('m1'), isFalse);
    final scoring = server.saves.single['scoring'] as Map;
    expect(scoring['epoch'], 1);
    expect(scoring['deviceId'].toString().length, greaterThan(8));
  });

  test('without a connection the ball stays on the phone', () async {
    final server = _Server()..save = SaveResult.offline;
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);

    final result = await MatchApi(repo).push('m1');

    expect(result.state, SaveState.waiting);
    expect(repo.unsavedMatches, ['m1']);
  });

  test('unsaved balls survive an app restart and then send', () async {
    CricketRepository.account = () => 'demo';
    addTearDown(() => CricketRepository.account = () => '');

    final server = _Server()..save = SaveResult.offline;
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);
    await MatchApi(repo).push('m1');
    expect(repo.unsavedMatches, ['m1']);
    await repo.flushUnsaved();

    // A fresh launch: a new repository reads the same stored data, now online.
    ScoringLock.clear();
    final server2 = _Server();
    final repo2 = CricketRepository(client: server2);
    await repo2.loadUnsaved();
    expect(repo2.hasUnsaved('m1'), isTrue);
    expect((await repo2.getEvents('m1_i1')).length, 2);

    final result = await MatchApi(repo2).push('m1');
    expect(result.isSaved, isTrue);
    expect((server2.saves.single['events'] as List).length, 2);
    expect(repo2.hasUnsaved('m1'), isFalse);
    await repo2.flushUnsaved();

    // Saved for good: a later launch has nothing waiting.
    final repo3 = CricketRepository(client: _Server());
    await repo3.loadUnsaved();
    expect(repo3.hasUnsaved('m1'), isFalse);
  });

  test('an old copy on the phone never puts an old score back', () async {
    CricketRepository.account = () => 'demo';
    addTearDown(() => CricketRepository.account = () => '');

    final server = _Server()..save = SaveResult.offline;
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);
    await MatchApi(repo).push('m1');
    await repo.flushUnsaved();

    // The server got that ball anyway, and one more was scored after it.
    ScoringLock.clear();
    final server2 = _Server()..balls = [_ball(1, 0), _ball(2, 4), _ball(3, 6)];
    final repo2 = CricketRepository(client: server2);
    await repo2.loadUnsaved();
    await repo2.refresh();
    expect(repo2.hasUnsaved('m1'), isFalse);
    expect((await repo2.getEvents('m1_i1')).length, 3);
    MatchApi(repo2).pushWaiting();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(server2.saves, isEmpty, reason: 'nothing old is sent');
    await repo2.flushUnsaved();
    final repo3 = CricketRepository(client: _Server());
    await repo3.loadUnsaved();
    expect(repo3.hasUnsaved('m1'), isFalse, reason: 'the old copy is gone');
  });

  test('a copy on the phone with a ball the server lacks is still sent', () async {
    CricketRepository.account = () => 'demo';
    addTearDown(() => CricketRepository.account = () => '');

    final server = _Server()..save = SaveResult.offline;
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);
    await MatchApi(repo).push('m1');
    await repo.flushUnsaved();

    ScoringLock.clear();
    final server2 = _Server();
    final repo2 = CricketRepository(client: server2);
    await repo2.loadUnsaved();
    await repo2.refresh();
    expect(repo2.hasUnsaved('m1'), isTrue);
    expect((await repo2.getEvents('m1_i1')).length, 2);
    final result = await MatchApi(repo2).push('m1');
    expect(result.isSaved, isTrue);
    final scoring = server2.saves.single['scoring'] as Map;
    expect(scoring['sentAt'], isA<int>(), reason: 'lets the server skip a late, older save');
  });

  test('while a save is being written, the next ball is shown at once', () async {
    MatchApi.previewsInTests = true;
    addTearDown(() => MatchApi.previewsInTests = false);
    final server = _Server()..hold = Completer<void>();
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);
    final api = MatchApi(repo);
    final first = api.push('m1');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.saves, hasLength(1), reason: 'the slow save is on its way');

    await repo.addEvent(
      const BallEvent(
        id: 'm1_i1_3',
        inningsId: 'm1_i1',
        seq: 3,
        batterId: 'a1',
        nonStrikerId: 'a2',
        bowlerId: 'b1',
        runsBat: 6,
      ),
    );
    unawaited(api.push('m1'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.previews, hasLength(1), reason: 'shown without waiting');
    final preview = server.previews.single;
    expect((preview['scoring'] as Map)['preview'], isTrue);
    expect((preview['events'] as List).length, 3);
    expect(server.saves, hasLength(1), reason: 'a preview is not a save');

    server.hold!.complete();
    await first;
    expect(server.saves, hasLength(2), reason: 'the full save of that ball follows');
    expect((server.saves.last['events'] as List).length, 3);
    expect(repo.hasUnsaved('m1'), isFalse);
  });

  test('a save that hangs shows its ball over a new connection', () async {
    MatchApi.previewsInTests = true;
    MatchApi.slowSave = const Duration(milliseconds: 60);
    addTearDown(() {
      MatchApi.previewsInTests = false;
      MatchApi.slowSave = const Duration(seconds: 3);
    });
    final server = _Server()..hold = Completer<void>();
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);
    final saving = MatchApi(repo).push('m1');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.previews, isEmpty, reason: 'a quick save needs no preview');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(server.previews, hasLength(1));
    expect((server.previews.single['events'] as List).length, 2);
    server.hold!.complete();
    await saving;
    expect(server.saves, hasLength(1));
  });

  test('after a short gap in the network the ball goes out by itself', () async {
    final server = _Server()..save = SaveResult.offline;
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);
    await MatchApi(repo).push('m1');
    expect(repo.hasUnsaved('m1'), isTrue);
    server.save = SaveResult.saved;
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    expect(repo.hasUnsaved('m1'), isFalse, reason: 'sent again after two seconds');
  });

  test('balls of one account wait for that account', () async {
    var account = 'demo';
    CricketRepository.account = () => account;
    addTearDown(() => CricketRepository.account = () => '');
    final server = _Server()..save = SaveResult.offline;
    final repo = CricketRepository(client: server);
    await repo.refresh();
    await repo.addEvent(_nextBall);
    await MatchApi(repo).push('m1');
    server.saves.clear();
    server.save = SaveResult.saved;

    // Someone else signs in on this phone: nothing is sent and nothing is lost.
    account = 'other';
    ScoringLock.clear();
    MatchApi(repo).pushWaiting();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await repo.refresh();
    expect(server.saves, isEmpty);
    expect((await repo.getEvents('m1_i1')).length, 2);

    account = 'demo';
    MatchApi(repo).pushWaiting();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(server.saves, hasLength(1));
    expect(repo.unsavedMatches, isEmpty);
  });

  test('a wicket without runs is shown as W', () {
    expect(BallEvent.fromMap(_ball(1, 0, wicket: true)).display, 'W');
    expect(BallEvent.fromMap(_ball(1, 1, wicket: true)).display, '1+W');
  });

  testWidgets('a second phone is told who scores and can take over', (
    tester,
  ) async {
    final server = _Server()
      ..lock = const LockResult(
        ScoringLockState.held,
        message: 'Raj is scoring this match.',
        canTakeOver: true,
      );
    await _open(tester, server, const ScoringScreen(matchId: 'm1'));

    expect(find.text('Raj is scoring this match.'), findsOneWidget);
    expect(find.text('Add ball'), findsNothing);

    await tester.tap(find.text('Take over scoring'));
    await _settle(tester);
    await tester.tap(find.text('Take over'));
    await _settle(tester);

    expect(server.takeOvers, [false, true]);
    expect(find.text('Add ball'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scorer without the right to take over only gets the score', (
    tester,
  ) async {
    final server = _Server()
      ..lock = const LockResult(
        ScoringLockState.held,
        message: 'Raj is scoring this match.',
      );
    await _open(tester, server, const ScoringScreen(matchId: 'm1'));

    expect(find.text('Take over scoring'), findsNothing);
    expect(find.text('View scorecard'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a batter who retires hurt is replaced and returns last', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server, const ScoringScreen(matchId: 'm1'));

    Future<void> wicket(WicketType type) async {
      await tester.tap(find.widgetWithText(InkWell, 'W'));
      await _settle(tester);
      if (type != WicketType.bowled) {
        await tester.tap(find.text('Bowled'));
        await _settle(tester);
        await tester.tap(find.text(type.label).last);
        await _settle(tester);
      }
      await tester.tap(find.text('Confirm'));
      await _settle(tester);
    }

    List<String> nextBatters() => [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        if (tile.title case Text(:final data?)) data,
    ];

    await wicket(WicketType.retiredHurt);
    expect(find.text('Next batter'), findsOneWidget);
    expect(nextBatters(), ['Player a3'], reason: 'not the one who just left');
    await tester.tap(find.widgetWithText(ListTile, 'Player a3'));
    await _settle(tester);
    var last = (server.saves.last['events'] as List).last as Map;
    expect(last['wicketType'], 'retiredHurt');
    expect(find.text('/0'), findsOneWidget, reason: 'no wicket fell');

    // Nobody else is left in this side of three, so they bat again.
    await wicket(WicketType.bowled);
    expect(nextBatters(), ['Player a1']);
    await tester.tap(find.widgetWithText(ListTile, 'Player a1'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(InkWell, '1'));
    await _settle(tester);
    last = (server.saves.last['events'] as List).last as Map;
    expect([last['batterId'], last['nonStrikerId']], ['a1', 'a2']);
    expect(find.text('/1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('an innings that is over takes no more balls', () async {
    final server = _Server()
      ..balls = [_ball(1, 0, wicket: true), {..._ball(2, 0, wicket: true), 'batter_id': 'a3'}];
    final repo = CricketRepository(client: server);
    await repo.refresh();
    final controller = MatchController(repo, 'm1');
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.state!.isComplete, isTrue);
    await controller.recordBall(
      strikerId: 'a1',
      nonStrikerId: 'a2',
      bowlerId: 'b1',
      runsBat: 6,
    );
    expect(controller.events.length, 2);
    expect(controller.state!.runs, 0);
  });

  testWidgets('a bowler stops at his overs and the Power Play is shown', (
    tester,
  ) async {
    final server = _Server()
      ..balls = [for (var i = 1; i <= 5; i++) _ball(i, 0)]
      ..matchExtra = const {'overs': 4, 'overs_per_bowler': 1, 'power_play': 1};
    await _open(tester, server, const ScoringScreen(matchId: 'm1'));
    expect(find.text('POWER PLAY · 1 ball left'), findsOneWidget);

    await tester.tap(find.widgetWithText(InkWell, '2'));
    await _settle(tester);
    expect(find.text('Next over — choose bowler'), findsOneWidget);
    expect(find.text('Power Play is over after 1 over.'), findsOneWidget);
    expect(find.byKey(const Key('power-play-chip')), findsNothing);
    expect(find.text('Bowled the last over'), findsOneWidget);
    expect(find.text('0 of 1 over'), findsNWidgets(2));

    await tester.tap(find.text('Player b2'));
    await _settle(tester);
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.widgetWithText(InkWell, '2'));
      await _settle(tester);
    }
    expect(find.text('Next over — choose bowler'), findsOneWidget);
    ListTile tile(String name) =>
        tester.widget<ListTile>(find.widgetWithText(ListTile, name));
    expect(tile('Player b1').enabled, isFalse);
    expect(find.text('Has bowled all 1 over'), findsOneWidget);
    expect(tile('Player b2').enabled, isFalse);
    expect(tile('Player b3').enabled, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  test('a match keeps its bowler and Power Play settings', () {
    final match = Match.fromMap(const {
      'id': 'm9',
      'team_a_id': 'a',
      'team_b_id': 'b',
      'overs': 10,
      'overs_per_bowler': 2,
      'power_play': 3,
    });
    expect(match.oversPerBowler, 2);
    expect(match.powerPlay, 3);
    final done = match.copyWith(status: MatchStatus.completed);
    expect(done.oversPerBowler, 2);
    expect(done.powerPlay, 3);
    expect(Match.fromMap(match.toMap()).powerPlay, 3);
    final old = Match.fromMap(const {
      'id': 'm8',
      'team_a_id': 'a',
      'team_b_id': 'b',
    });
    expect(old.oversPerBowler, isNull);
    expect(old.powerPlay, isNull);
  });

  testWidgets('the old phone stops when scoring has moved', (tester) async {
    final server = _Server()
      ..save = const SaveResult(
        SaveState.stopped,
        'Scoring was moved to another phone.',
      );
    await _open(tester, server, const ScoringScreen(matchId: 'm1'));

    await tester.tap(find.widgetWithText(InkWell, '3'));
    await _settle(tester);

    expect(find.text('Scoring has stopped'), findsOneWidget);
    expect(
      find.textContaining('Scoring was moved to another phone.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('match cards offer scoring only to the scorers', (tester) async {
    const match = Match(
      id: 'm1',
      teamAId: 'a',
      teamBId: 'b',
      overs: 2,
      tossWinnerId: 'a',
      tossDecision: TossDecision.bat,
      status: MatchStatus.live,
    );
    ScoringLock.mine.value = {};
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: const Scaffold(
          body: MatchCard(match: match, teamA: null, teamB: null),
        ),
      ),
    );
    expect(find.text('View live score'), findsOneWidget);

    ScoringLock.addMine('m1');
    await tester.pump();
    expect(find.text('Continue scoring'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('commentary numbers balls in the order they were bowled', (
    tester,
  ) async {
    final server = _Server()
      ..balls = [_ball(1, 4), _ball(2, 1), _ball(3, 0, wicket: true)];
    await _open(tester, server, const ScorecardScreen(matchId: 'm1'));
    await tester.tap(find.text('Commentary'));
    await _settle(tester);

    final first = tester.getTopLeft(find.text('0.1')).dy;
    final wicket = tester.getTopLeft(find.text('0.3')).dy;
    expect(wicket, lessThan(first));
    await tester.pumpWidget(const SizedBox());
  });
}
