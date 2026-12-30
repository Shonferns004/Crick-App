import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/public_tournament_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeTournamentApi extends V1Api {
  FakeTournamentApi({this.players = const []});

  List<Map<String, dynamic>> players;
  final List<String> addedPlayers = [];
  final List<String> submittedTeams = [];
  List<String> submittedPlayers = const [];
  Map<String, dynamic>? submittedResult;
  V1ApiException? submitError;

  @override
  Future<Map<String, dynamic>> fetchPublicTournament(String id) async => {
    'id': id,
    'name': 'Monsoon Cup',
    'city': 'Pune',
    'ground': 'Oval',
    'category': 'OPEN',
    'ballType': 'Tennis',
    'pitchType': 'Turf',
    'startDate': 1800000000000,
    'endDate': 1800100000000,
    'state': 'published',
    'registrationState': 'open',
    'registrationOpen': true,
    'capacity': 8,
    'teamTarget': 8,
    'approvedCount': 1,
    'slotsLeft': 7,
  };

  @override
  Future<List<Map<String, dynamic>>> fetchFixtures(String tournamentId) async => [
    {
      'id': 'fx_1',
      'round': 'Round 1',
      'teamA': {'id': 't1', 'name': 'Alpha XI', 'shortName': 'ALP'},
      'teamB': {'id': 't2', 'name': 'Bravo XI', 'shortName': 'BRV'},
      'scheduledAt': 1800000000000,
      'venue': 'Oval',
      'status': 'scheduled',
    },
    {
      'id': 'fx_2',
      'round': 'Final',
      'teamA': null,
      'teamB': null,
      'placeholder': 'Winner SF1 vs Winner SF2',
      'status': 'draft',
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchStandings(String tournamentId) async => [
    {
      'position': 1,
      'teamId': 't1',
      'teamName': 'Alpha XI',
      'shortName': 'ALP',
      'played': 1,
      'won': 1,
      'lost': 0,
      'points': 2,
      'nrr': 1.25,
      'nrrText': '+1.250',
    },
    {
      'position': 2,
      'teamId': 't2',
      'teamName': 'Bravo XI',
      'shortName': 'BRV',
      'played': 1,
      'won': 0,
      'lost': 1,
      'points': 0,
      'nrr': -1.25,
      'nrrText': '-1.250',
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchPublicTournamentAnnouncements(
    String tournamentId,
  ) async => [
    {
      'id': 'ann_1',
      'title': 'Final match tomorrow',
      'message': 'The semi-final starts at 3 PM.',
      'category': 'schedule_change',
      'status': 'published',
      'pinned': true,
      'publishedAt': 1800000000000,
    },
  ];

  @override
  Future<Map<String, dynamic>> fetchTournamentRules(String tournamentId) async => {
    'pointsWin': 2,
    'pointsTie': 1,
    'pointsNoResult': 1,
    'pointsLoss': 0,
    'tieBreakOrder': ['points', 'nrr', 'wins'],
  };

  @override
  Future<List<Map<String, dynamic>>> fetchPublicTournamentTeams(
    String tournamentId,
  ) async => [
    {
      'registrationId': 'reg_1',
      'team': {'id': 't1', 'name': 'Alpha XI', 'shortName': 'ALP'},
      'roster': [
        {'playerId': 'p1', 'name': 'Asha One', 'role': 'batter'},
        {'playerId': 'p2', 'name': 'Asha Two', 'role': 'bowler'},
      ],
    },
  ];

  List<Map<String, dynamic>> entries = [];

  @override
  Future<List<Map<String, dynamic>>> fetchMyEntries(
    String accessToken,
    String tournamentId,
  ) async => entries;

  @override
  Future<List<Map<String, dynamic>>> listMyTeams(String accessToken) async => [
    {'id': 't1', 'name': 'Alpha XI', 'shortName': 'ALP', 'membershipRole': 'owner'},
  ];

  @override
  Future<Map<String, dynamic>> fetchTeam(String teamId) async => {
    'id': teamId,
    'name': 'Alpha XI',
    'shortName': 'ALP',
    'players': players,
  };

  @override
  Future<Map<String, dynamic>> addTeamPlayer({
    required String accessToken,
    required String teamId,
    required String name,
    String role = 'batter',
  }) async {
    addedPlayers.add(name);
    final created = {'id': 'pl_${players.length + 1}', 'name': name, 'role': role, 'teamId': teamId};
    players = [...players, created];
    return created;
  }

  @override
  Future<Map<String, dynamic>> submitTournamentRegistration({
    required String accessToken,
    required String tournamentId,
    required String teamId,
    required List<String> playerIds,
  }) async {
    submittedPlayers = playerIds;
    if (submitError != null) throw submitError!;
    submittedTeams.add(teamId);
    submittedResult = {'id': 'reg_1', 'status': 'submitted', 'teamId': teamId};
    return submittedResult!;
  }
}

Widget wrap(AppState state, Widget child) => AppScope(
  state: state,
  child: MaterialApp(theme: AppTheme.build(), home: child),
);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i += 1) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

Future<AppState> loggedInState() async {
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('guest sees details, fixtures and standings without login', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    final api = FakeTournamentApi();
    await tester.pumpWidget(
      wrap(state, PublicTournamentScreen(tournamentId: 'cup1', v1Api: api)),
    );
    await settle(tester);

    expect(find.text('Monsoon Cup'), findsWidgets);
    expect(find.text('Pune · Oval'), findsOneWidget);
    expect(find.text('Registration open'), findsOneWidget);
    expect(find.textContaining('Sign in with WhatsApp'), findsOneWidget);

    await tester.tap(find.text('Fixtures'));
    await settle(tester);
    expect(find.text('Alpha XI'), findsOneWidget);
    expect(find.text('Bravo XI'), findsOneWidget);
    expect(find.text('Winner SF1'), findsOneWidget);
    expect(find.text('Winner SF2'), findsOneWidget);
    expect(find.textContaining('Oval'), findsWidgets);

    await tester.tap(find.text('Standings'));
    await settle(tester);
    expect(find.text('Alpha XI'), findsOneWidget);
    expect(find.text('+1.250'), findsOneWidget);
    expect(find.text('-1.250'), findsOneWidget);

    await tester.tap(find.text('Teams'));
    await settle(tester);
    expect(find.text('Alpha XI'), findsOneWidget);
    expect(find.textContaining('Asha One'), findsOneWidget);

    await tester.ensureVisible(find.text('Rules'));
    await tester.tap(find.text('Rules'));
    await settle(tester);
    expect(find.text('Points rules'), findsOneWidget);
    expect(find.text('2 pts'), findsOneWidget);

    await tester.ensureVisible(find.text('Announcements'));
    await tester.tap(find.text('Announcements'));
    await settle(tester);
    expect(find.text('Final match tomorrow'), findsOneWidget);
    expect(find.textContaining('The semi-final starts at 3 PM.'), findsOneWidget);
  });

  testWidgets('signed-in captain adds players and submits registration', (tester) async {
    final state = await loggedInState();
    final api = FakeTournamentApi(
      players: [
        {'id': 'pl_1', 'name': 'Asha One', 'role': 'batter'},
      ],
    );
    await tester.pumpWidget(
      wrap(state, PublicTournamentScreen(tournamentId: 'cup1', v1Api: api)),
    );
    await settle(tester);

    expect(find.text('Squad (1)'), findsOneWidget);
    expect(find.text('Add at least 2 players.'), findsOneWidget);
    final submitButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Submit registration'),
    );
    expect(submitButton.onPressed, isNull);

    await tester.ensureVisible(find.widgetWithText(TextField, 'Add player name'));
    await tester.enterText(find.widgetWithText(TextField, 'Add player name'), 'Asha Two');
    await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'Add'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add'));
    await settle(tester);
    expect(api.addedPlayers, ['Asha Two']);
    expect(find.text('Squad (2)'), findsOneWidget);
    expect(find.text('Ready to register.'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Submit registration'));
    await tester.tap(find.widgetWithText(FilledButton, 'Submit registration'));
    await settle(tester);
    expect(api.submittedTeams, ['t1']);
    expect(find.textContaining('Registration submitted'), findsOneWidget);
    expect(find.textContaining('status: submitted'), findsOneWidget);
  });

  testWidgets('only the ticked players are entered', (tester) async {
    final state = await loggedInState();
    final api = FakeTournamentApi(
      players: [
        for (var i = 1; i <= 3; i++)
          {'id': 'pl_$i', 'name': 'Asha $i', 'role': 'batter'},
      ],
    );
    await tester.binding.setSurfaceSize(const Size(360, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      wrap(state, PublicTournamentScreen(tournamentId: 'cup1', v1Api: api)),
    );
    await settle(tester);
    await tester.tap(find.text('Asha 2'));
    await settle(tester);
    expect(find.text('Squad (2 of 3)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Submit registration'));
    await settle(tester);
    expect(api.submittedPlayers, ['pl_1', 'pl_3']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a captain who comes back sees the entry, not an empty form', (tester) async {
    final state = await loggedInState();
    final api = FakeTournamentApi()
      ..entries = [
        {
          'id': 'reg_1',
          'teamId': 't1',
          'status': 'waitlisted',
          'waitReason': 'players',
          'playersRequired': true,
          'canManage': true,
          'roster': [
            {'playerId': 'p1', 'name': 'Asha One', 'registered': true},
            {'playerId': 'p2', 'name': 'Asha Two', 'registered': false},
          ],
        },
      ];
    await tester.binding.setSurfaceSize(const Size(360, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      wrap(state, PublicTournamentScreen(tournamentId: 'cup1', v1Api: api)),
    );
    await settle(tester);
    expect(find.textContaining('1 player still needs to register'), findsOneWidget);
    expect(find.text('Send links to players'), findsOneWidget);
    expect(find.text('Submit registration'), findsNothing);
    expect(find.textContaining('00:00'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('registration errors are shown clearly', (tester) async {
    final state = await loggedInState();
    final api = FakeTournamentApi(
      players: [
        {'id': 'pl_1', 'name': 'Asha One', 'role': 'batter'},
        {'id': 'pl_2', 'name': 'Asha Two', 'role': 'bowler'},
      ],
    )..submitError = const V1ApiException(
        'This team already has an active registration',
        code: 'ALREADY_REGISTERED',
        status: 409,
      );
    await tester.pumpWidget(
      wrap(state, PublicTournamentScreen(tournamentId: 'cup1', v1Api: api)),
    );
    await settle(tester);
    expect(find.text('Squad (2)'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Submit registration'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Submit registration'), warnIfMissed: false);
    await settle(tester);
    expect(api.submittedTeams, isEmpty);
    expect(find.text('This team already has an active registration.'), findsOneWidget);
  });
}
