import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/player_api.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/team_access.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/team_detail_screen.dart';
import 'package:actiscore/ui/team_members_screen.dart';
import 'package:actiscore/ui/teams_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers like the server, without a network.
class _Server extends ApiClient {
  Map<String, String> roles = {'a': 'captain'};
  String? refuse;
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>?> state() async => {
    'teams': [
      {'id': 'a', 'name': 'Tigers', 'short_name': 'TIG'},
      {'id': 'b', 'name': 'Lions', 'short_name': 'LIO'},
    ],
    'players': [
      {'id': 'a1', 'name': 'Asha', 'team_id': 'a', 'role': 'batter'},
      {'id': 'b1', 'name': 'Bala', 'team_id': 'b', 'role': 'batter'},
    ],
  };

  @override
  Future<Map<String, dynamic>> v1(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path == '/me/teams') {
      return {
        'items': [
          for (final entry in roles.entries)
            {'id': entry.key, 'membershipRole': entry.value},
        ],
      };
    }
    if (method == 'GET') {
      return {
        'items': [
          {'id': 'm1', 'userId': 'u1', 'name': 'Omar', 'role': 'owner', 'state': 'active'},
          {'id': 'm2', 'userId': 'u2', 'name': 'Raj', 'role': 'player', 'state': 'active'},
          {'id': 'm3', 'userId': 'u3', 'name': 'Gone', 'role': 'player', 'state': 'removed'},
        ],
      };
    }
    if (refuse case final message?) throw ApiException(message);
    calls.add('$method $path');
    return {};
  }
}

/// The team page's own list: who has joined and who may change the team.
class _Players extends PlayerApi {
  const _Players();

  static bool left = false;

  @override
  Future<List<SquadPlayer>> squad(String teamId) async => [
    if (!left) SquadPlayer(
      id: '${teamId}1',
      name: teamId == 'a' ? 'Asha' : 'Bala',
      joined: teamId == 'b',
      admin: teamId == 'b',
    ),
  ];

  @override
  Future<PlayerCard> card(String playerId) async => PlayerCard.fromJson({
    'player': {'id': playerId, 'name': 'Bala', 'role': 'bowler'},
    'team': {'name': 'Lions', 'city': 'Nashik'},
    'playerIds': [playerId],
    'views': 3,
    'user': {'id': 'u2', 'name': 'Bala R', 'username': 'bala', 'city': 'Mumbai'},
  });
}

void main() {
  late _Server server;
  late CricketRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiClient.accessToken = () => 'token';
    TeamAccess.clear();
    _Players.left = false;
    server = _Server();
    repo = CricketRepository(client: server);
    await repo.refresh();
  });
  tearDown(() {
    ApiClient.accessToken = () => '';
    TeamAccess.clear();
  });

  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: AppState(repo),
        child: MaterialApp(theme: AppTheme.build(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('only the changed team or player is sent, and a refusal changes nothing', () async {
    const team = Team(id: 'new', name: 'Bears', shortName: 'BEA');
    await repo.upsertTeam(team);
    expect(TeamAccess.isOwner('new'), isTrue);
    await repo.upsertTeam(team.copyWith(name: 'Big Bears'));
    await repo.upsertPlayer(const Player(id: 'n1', name: 'Neel', teamId: 'new'));
    await repo.deletePlayer('a1');
    expect(server.calls, [
      'POST /teams',
      'PATCH /teams/new',
      'POST /teams/new/players',
      'DELETE /teams/a/players/a1',
    ]);
    expect(await repo.getPlayers(teamId: 'a'), isEmpty);

    server.refuse = 'Only the owner, captain or manager can change this team.';
    await expectLater(repo.deletePlayer('b1'), throwsA(isA<ApiException>()));
    await expectLater(repo.deleteTeam('b'), throwsA(isA<ApiException>()));
    expect(await repo.getPlayers(teamId: 'b'), hasLength(1));
    expect((await repo.getTeams()).map((t) => t.id), contains('b'));
  });

  testWidgets('my teams come first with my role', (tester) async {
    await open(tester, const TeamsScreen());
    expect(find.text('My teams'), findsOneWidget);
    expect(find.text('Other teams'), findsOneWidget);
    expect(find.text('Captain'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Tigers')).dy,
      lessThan(tester.getTopLeft(find.text('Lions')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('another team can only be looked at', (tester) async {
    await open(
      tester,
      const TeamDetailScreen(
        team: Team(id: 'b', name: 'Lions', shortName: 'LIO'),
        api: _Players(),
      ),
    );
    expect(find.text('Bala'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.textContaining('Only the owner, captain or manager'), findsOneWidget);
    expect(find.text('Team profile'), findsOneWidget);
    expect(find.text('Add player'), findsNothing);
    expect(find.byTooltip('Edit team'), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
    expect(find.byTooltip('Options for Bala'), findsNothing);
  });

  testWidgets('tapping a player opens their card', (tester) async {
    await open(
      tester,
      const TeamDetailScreen(
        team: Team(id: 'b', name: 'Lions', shortName: 'LIO'),
        api: _Players(),
      ),
    );
    await tester.tap(find.text('Bala'));
    await tester.pumpAndSettle();
    expect(find.text('Mumbai  |  3 views'), findsOneWidget);
    for (final label in ['Follow', 'Insights', 'Matches', 'Runs', 'Wickets', 'Compare']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.byTooltip('Message'), findsOneWidget);
    expect(find.byTooltip('Share'), findsOneWidget);
    await tester.tap(find.text('Full stats'));
    await tester.pumpAndSettle();
    expect(find.text('Mumbai  ·  3 views'), findsOneWidget);
    expect(find.byTooltip('Edit profile'), findsNothing);
    await tester.ensureVisible(find.text('Teams'));
    await tester.tap(find.text('Teams'));
    await tester.pumpAndSettle();
    expect(find.text('Lions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('squad banners show the players in every look', (tester) async {
    await open(
      tester,
      const TeamDetailScreen(
        team: Team(id: 'b', name: 'Lions', shortName: 'LIO'),
        api: _Players(),
      ),
    );
    await tester.tap(find.text('Get squad banners'));
    await tester.pumpAndSettle();
    expect(find.text('Select design'), findsOneWidget);
    expect(find.text('Floodlight Night'), findsOneWidget);
    await tester.tap(find.text('Tricolour'));
    await tester.pumpAndSettle();
    expect(find.text('Share banner'), findsOneWidget);
    expect(find.text('LIONS'), findsOneWidget);
    expect(find.text('Bala'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a captain edits the squad but cannot delete the team', (tester) async {
    await open(
      tester,
      const TeamDetailScreen(
        team: Team(id: 'a', name: 'Tigers', shortName: 'TIG'),
        api: _Players(),
      ),
    );
    expect(find.text('Add player'), findsOneWidget);
    expect(find.byTooltip('Edit team'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Members'), findsOneWidget);
    expect(find.text('Leave team'), findsOneWidget);
    expect(find.text('Delete team'), findsNothing);
    await tester.tapAt(const Offset(10, 900));
    await tester.pumpAndSettle();

    // Not joined yet, so an invitation can be sent.
    await tester.tap(find.byTooltip('Options for Asha'));
    await tester.pumpAndSettle();
    expect(find.text('Send invitation'), findsOneWidget);
    await tester.tap(find.text('Make captain'));
    await tester.pumpAndSettle();
    expect(find.text('©'), findsOneWidget);
    expect(server.calls, ['PATCH /teams/a']);
    server.calls.clear();

    await tester.tap(find.byTooltip('Options for Asha'));
    await tester.pumpAndSettle();
    expect(find.text('Remove as captain'), findsOneWidget);
    await tester.tap(find.text('Remove from team'));
    await tester.pumpAndSettle();
    _Players.left = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(server.calls, ['DELETE /teams/a/players/a1']);
    expect(find.text('Empty squad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('members show their role and only staff can change them', (tester) async {
    const team = Team(id: 'a', name: 'Tigers', shortName: 'TIG');
    await TeamAccess.refresh(server);
    await open(tester, const TeamMembersScreen(team: team));
    expect(find.text('Omar'), findsOneWidget);
    expect(find.text('Gone'), findsNothing);
    // The owner has no menu.
    expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make manager'));
    await tester.pumpAndSettle();
    expect(server.calls, ['PATCH /teams/a/members/m2']);

    TeamAccess.update('a', 'player');
    await open(tester, const SizedBox());
    await open(tester, const TeamMembersScreen(team: team));
    expect(find.text('Invite'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
  });
}
