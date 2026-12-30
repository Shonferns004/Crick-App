import 'package:actiscore/data/fixture.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/fixture_create_screen.dart';
import 'package:actiscore/ui/fixture_sheets.dart';
import 'package:actiscore/ui/fixture_list.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournament_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tigers = {'id': 't1', 'name': 'Tigers', 'shortName': 'TIG'};
const _lions = {'id': 't2', 'name': 'Lions', 'shortName': 'LIO'};

final _league = Fixture.fromJson({
  'id': 'fx_1',
  'stageId': 'stg_1',
  'round': 'Round 1',
  'slot': 0,
  'teamA': _tigers,
  'teamB': _lions,
  'scheduledAt': 1900000000000,
  'venue': 'Oval',
  'status': 'scheduled',
});

final _tournament = Tournament.fromJson({
  'id': 'cup1',
  'name': 'Demo Cup',
  'city': 'Mumbai',
  'ground': 'Oval',
  'category': 'OPEN',
  'ballType': 'Tennis',
  'pitchType': 'Turf',
  'state': 'published',
});

class _FixtureApi extends TournamentApi {
  Map<String, dynamic>? published;
  bool clash = false;
  List<Fixture> items = [_league];
  final results = <String>[];

  @override
  Future<({List<Fixture> items, bool clash})> previewFixtures(
    String token,
    String id,
    Map<String, dynamic> body,
  ) async => (items: [_league], clash: clash);

  @override
  Future<void> publishFixtures(
    String token,
    String id,
    Map<String, dynamic> body,
  ) async => published = body;

  @override
  Future<FixtureList> fixtures(String id) async => FixtureList(
    items: items,
    stages: const [
      FixtureStage(id: 'stg_1', name: 'League', format: 'round_robin'),
    ],
  );

  @override
  Future<List<Map<String, dynamic>>> standings(String id) async => [
    {
      'teamName': 'Tigers',
      'played': 1,
      'won': 1,
      'lost': 0,
      'points': 2,
      'nrrText': '+0.500',
    },
  ];

  @override
  Future<void> setFixtureResult(
    String token,
    String id,
    String fixtureId, {
    required String status,
    String winnerTeamId = '',
  }) async => results.add('$fixtureId $status $winnerTeamId');

  @override
  Future<Tournament> get(String token, String id) async => _tournament;

  @override
  Future<Map<String, dynamic>> access({String? token, required String id}) async => {
    'role': 'owner',
    'owner': true,
    'permissions': ['manage_tournament', 'manage_fixtures'],
    'canManageFixtures': true,
  };

  @override
  Future<List<Map<String, dynamic>>> approvedTeams(String id) async => [
    {'team': _tigers, 'roster': const []},
    {'team': _lions, 'roster': const []},
  ];

  @override
  Future<List<Map<String, dynamic>>> announcements({
    String? token,
    required String id,
  }) async => const [];
}

Future<AppState> _signedIn() async {
  final state = AppState(CricketRepository());
  await state.load();
  await state.signInWithV1(
    const V1Session(
      accessToken: 'access_1',
      refreshToken: 'refresh_1',
      expiresIn: 900,
      user: V1User(
        id: 'u1',
        name: 'Asha',
        phoneE164: '+919876543210',
        onboardingCompleted: true,
      ),
    ),
  );
  return state;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i += 1) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _show(WidgetTester tester, Widget screen, {double width = 390}) async {
  final state = await _signedIn();
  await tester.binding.setSurfaceSize(Size(width, 1700));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.build(), home: screen),
    ),
  );
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a fixture explains its teams and its result', () {
    Fixture make(Map<String, dynamic> extra) =>
        Fixture.fromJson({'id': 'f', 'teamA': _tigers, 'teamB': _lions, ...extra});
    final last = make({
      'teamB': null,
      'placeholder': 'Winner of Semi-final 1 vs Winner of Semi-final 2',
    });
    expect(last.sideName(first: true), 'Tigers');
    expect(last.sideName(first: false), 'Winner of Semi-final 2');
    expect(last.ready, isFalse);
    expect(make({'status': 'scheduled'}).outcome, '');
    expect(make({'status': 'completed', 'winnerTeamId': 't2'}).outcome, 'Lions won');
    expect(make({'status': 'completed'}).outcome, 'Match tied');
    expect(
      make({'status': 'completed', 'resultText': 'Won by 4 runs'}).outcome,
      'Won by 4 runs',
    );
  });

  testWidgets('schedule list shows rounds and byes on a small phone', (tester) async {
    await _show(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: FixtureSections(
            fixtures: [
              _league,
              Fixture.fromJson({
                'id': 'fx_2',
                'round': 'Round 1',
                'slot': 1,
                'teamA': {'id': 't3', 'name': 'Eagles'},
                'bye': true,
                'placeholder': 'BYE',
              }),
            ],
          ),
        ),
      ),
      width: 320,
    );
    expect(find.text('Round 1'), findsOneWidget);
    expect(find.text('Tigers'), findsOneWidget);
    expect(find.text('UPCOMING'), findsOneWidget);
    expect(find.text('Eagles has a bye, no match in this round.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a result entered by hand explains the missing scorecard', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFixtureActions(
                context,
                Fixture.fromJson({
                  'id': 'f1',
                  'teamA': _tigers,
                  'teamB': _lions,
                  'status': 'completed',
                  'winnerTeamId': 't1',
                  'resultText': 'Tigers won',
                }),
                canManage: false,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tigers won. It was not scored in the app'), findsOneWidget);
    expect(find.textContaining('both teams are known'), findsNothing);
  });

  testWidgets('organiser previews a league and publishes it', (tester) async {
    final api = _FixtureApi();
    bool? result;
    await _show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => FixtureCreateScreen(
                tournament: _tournament,
                teams: [
                  FixtureTeam.fromJson(_tigers)!,
                  FixtureTeam.fromJson(_lions)!,
                ],
                api: api,
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
      width: 360,
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Teams (2 of 2)'), findsOneWidget);
    await tester.tap(find.text('Preview schedule'));
    await _settle(tester);
    expect(find.text('Preview: 1 match'), findsOneWidget);

    // A change makes the preview old.
    await tester.tap(find.text('Knockout'));
    await _settle(tester);
    expect(find.text('Preview: 1 match'), findsNothing);
    await tester.tap(find.text('Preview schedule'));
    await _settle(tester);
    await tester.tap(find.text('Publish schedule'));
    await _settle(tester);
    expect(api.published?['format'], 'knockout');
    expect(api.published?['teams'], ['t1', 't2']);
    expect(api.published?['matchesPerDay'], 2);
    expect(result, isTrue);
  });

  testWidgets('a clash with the existing schedule cannot be published', (tester) async {
    final api = _FixtureApi()..clash = true;
    await _show(
      tester,
      FixtureCreateScreen(
        tournament: _tournament,
        teams: [
          FixtureTeam.fromJson(_tigers)!,
          FixtureTeam.fromJson(_lions)!,
        ],
        api: api,
      ),
    );
    await tester.tap(find.text('Preview schedule'));
    await _settle(tester);
    expect(find.textContaining('same team or ground'), findsOneWidget);
    await tester.tap(find.text('Publish schedule'));
    await _settle(tester);
    expect(api.published, isNull);
  });

  testWidgets('organiser enters a result from the tournament page', (tester) async {
    final api = _FixtureApi();
    await _show(tester, TournamentDetailScreen(tournament: _tournament, api: api));
    expect(find.text('League'), findsOneWidget);
    expect(find.text('1 match'), findsOneWidget);
    expect(find.text('Add more matches'), findsOneWidget);

    await tester.tap(find.text('Lions'));
    await _settle(tester);
    expect(find.text('Start scoring'), findsOneWidget);
    expect(find.text('Send reminder to captains'), findsOneWidget);
    await tester.tap(find.text('Enter result without scoring'));
    await _settle(tester);
    // Nothing is saved until a choice is made and confirmed.
    await tester.tap(find.text('Save result'));
    await _settle(tester);
    expect(api.results, isEmpty);
    await tester.tap(find.text('Lions won'));
    await _settle(tester);
    await tester.tap(find.text('Save result'));
    await _settle(tester);
    expect(api.results, ['fx_1 completed t2']);
    expect(tester.takeException(), isNull);
  });
}
