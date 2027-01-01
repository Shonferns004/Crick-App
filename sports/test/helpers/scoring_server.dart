import 'dart:async';

import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/scoring_results.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> scoredBall(int seq, int runs, {bool wicket = false}) => {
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
class ScoringServer extends ApiClient {
  List<Map<String, Object?>> balls = [scoredBall(1, 0)];

  /// Players of each side.
  int players = 3;
  List<String> get _ids => [
    for (final team in ['a', 'b'])
      for (var i = 1; i <= players; i++) '$team$i',
  ];

  /// Without innings the toss is still to come.
  bool started = true;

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
      for (final id in _ids)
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
      if (started) {
        'id': 'm1_i1',
        'match_id': 'm1',
        'batting_team_id': 'a',
        'bowling_team_id': 'b',
        'number': 1,
      },
    ],
    'events': balls,
    'matchPlayers': [
      for (final id in _ids)
        {
          'match_id': 'm1',
          'team_id': id[0],
          'player_id': id,
          'batting_order': int.parse(id.substring(1)),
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

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> openScoring(WidgetTester tester, ScoringServer server, Widget page) async {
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
  await settle(tester);
}

/// The big score: "12/1 (2.3/20)".
String score(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('score')))
    .textSpan!
    .toPlainText();

/// The balls of the last save that reached the server.
List<Map<String, dynamic>> savedBalls(ScoringServer server) => [
  for (final ball in server.saves.last['events'] as List)
    Map<String, dynamic>.from(ball as Map),
];
