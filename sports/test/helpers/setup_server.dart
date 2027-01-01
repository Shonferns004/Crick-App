import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/fixture.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/scoring_results.dart';
import 'package:actiscore/data/team_access.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A phone on which no match was made yet: three teams of eight, six and one.
class SetupServer extends ApiClient {
  static const teams = {
    'a': ('Enthusiast Sports', 8),
    'b': ('PCC Thakur', 6),
    'c': ('Lonely Lions', 1),
  };
  static const names = [
    'Aarav Shah',
    'Dev Nair',
    'Kabir Rao',
    'Ishaan Patil',
    'Rohan Das',
    'Vihaan Mehta',
    'Arjun Iyer',
    'Sahil Khan',
  ];

  /// Rows of earlier matches.
  List<Map<String, Object?>> matches = const [];
  SaveResult save = SaveResult.saved;
  final saves = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>?> state() async => {
    'teams': [
      for (final MapEntry(key: id, value: (name, _)) in teams.entries)
        {
          'id': id,
          'name': name,
          'short_name': name.substring(0, 3).toUpperCase(),
          'city': 'Mumbai',
        },
    ],
    'players': [
      for (final MapEntry(key: id, value: (_, count)) in teams.entries)
        for (var i = 1; i <= count; i++)
          {'id': '$id$i', 'name': '${names[i - 1]} $id', 'team_id': id},
    ],
    'matches': matches,
    'innings': <Object>[],
    'events': <Object>[],
    'matchPlayers': <Object>[],
  };

  @override
  Future<LockResult> lockMatch(
    String matchId,
    String deviceId, {
    bool takeOver = false,
  }) async => const LockResult(ScoringLockState.granted, epoch: 1);

  @override
  Future<SaveResult> saveMatch(Map<String, dynamic> payload) async {
    saves.add(payload);
    return save;
  }

  @override
  Future<void> previewMatch(Map<String, dynamic> payload) async {}
}

Tournament cup(String id, String name, {List<String> rounds = const []}) =>
    Tournament.fromJson({
      'id': id,
      'name': name,
      'city': 'Thane',
      'ground': 'Central Ground',
      'ballType': 'Leather',
      'pitchType': 'Turf',
      'rounds': rounds,
    });

class SetupTournaments extends TournamentApi {
  SetupTournaments(this.cups);

  List<Tournament> cups;

  /// Team ids of the two sides, overs, place and round of each new match.
  final matches = <List<Object>>[];
  bool organiser = true;

  @override
  Future<List<Tournament>> list(String token, {int limit = 30}) async => cups;

  @override
  Future<Tournament> update(
    String token,
    String id,
    Map<String, dynamic> body,
  ) async {
    final old = cups.firstWhere((cup) => cup.id == id);
    final saved = cup(id, old.name, rounds: [...body['rounds'] as List]);
    cups = [
      for (final one in cups)
        if (one.id == id) saved else one,
    ];
    return saved;
  }

  @override
  Future<List<Map<String, dynamic>>> approvedTeams(String id) async => [
    {
      'team': {'id': 'a', 'name': 'Enthusiast Sports'},
    },
    {
      'team': {'id': 'b', 'name': 'PCC Thakur'},
    },
  ];

  @override
  Future<FixtureList> fixtures(String id) async =>
      const FixtureList(items: [], stages: []);

  @override
  Future<String> tournamentMatchId(
    String token,
    String id, {
    required String teamAId,
    required String teamBId,
    required int overs,
    String venue = '',
    String round = '',
  }) async {
    if (!organiser) throw TournamentApiException('No', 403);
    matches.add([teamAId, teamBId, overs, venue, round]);
    return 'cup_match_${matches.length}';
  }
}

/// Pages with something that never stands still cannot be waited for.
Future<void> settleSetup(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<AppState> openSetup(
  WidgetTester tester,
  SetupServer server,
  Widget page, {
  Size size = const Size(390, 800),
  Map<String, String> roles = const {'a': 'owner'},
  Widget Function(BuildContext, Widget?)? builder,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  TeamAccess.roles.value = roles;
  addTearDown(() => TeamAccess.roles.value = null);
  final repo = CricketRepository(client: server);
  await repo.refresh();
  final state = AppState(repo);
  await state.signInWithV1(
    const V1Session(
      accessToken: 'token',
      refreshToken: 'refresh',
      expiresIn: 900,
      user: V1User(id: 'u1', name: 'Asha', onboardingCompleted: true),
    ),
  );
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        builder: builder,
        home: page,
      ),
    ),
  );
  await settleSetup(tester);
  return state;
}
