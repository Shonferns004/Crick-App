import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/team_access.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/create_team_screen.dart';
import 'package:actiscore/ui/team_detail_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Server extends ApiClient {
  final sent = <(String, Map<String, dynamic>?)>[];

  Map<String, dynamic>? get team =>
      sent.where((call) => call.$1 == 'POST /teams').lastOrNull?.$2;

  @override
  Future<Map<String, dynamic>?> state() async => {
    'teams': [
      if (team case final team?)
        {
          'id': team['id'],
          'name': team['name'],
          'short_name': team['shortName'],
          'city': team['city'],
        },
    ],
    'players': [
      if (team?['captain'] case final Map<String, dynamic> captain)
        {
          'id': captain['id'],
          'name': captain['name'],
          'team_id': team!['id'],
          'role': 'batter',
        },
    ],
  };

  @override
  Future<Map<String, dynamic>> v1(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (method == 'GET') return {'items': <Object>[]};
    sent.add(('$method $path', body));
    return {
      if ((body?['captain'] as Map?)?['phone'] != null)
        'captainInvite': {
          'name': 'Asha',
          'url': 'https://example.test/invite/team/abc',
          'canAddPlayers': true,
        },
    };
  }
}

class _Tournaments extends TournamentApi {
  _Tournaments(this.found);

  final List<Map<String, dynamic>> found;
  final entered = <String>[];
  String? refuse;

  @override
  Future<List<Tournament>> list(String token, {int limit = 30}) async =>
      found.map(Tournament.fromJson).toList();

  @override
  Future<void> enterNewTeam(
    String token,
    String id, {
    required String teamId,
    required String name,
  }) async {
    if (refuse case final reason?) throw TournamentApiException(reason);
    entered.add('$id $teamId $name');
  }
}

void main() {
  late _Server server;
  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'auth_role': 'scorer',
      'auth_id': 'u1',
      'auth_name': 'Omar',
      'auth_token': 'token',
    });
    ApiClient.accessToken = () => 'token';
    TeamAccess.clear();
    server = _Server();
    state = AppState(CricketRepository(client: server));
    await state.load();
  });
  tearDown(() {
    ApiClient.accessToken = () => '';
    TeamAccess.clear();
  });

  Future<void> open(
    WidgetTester tester,
    CreateTeamScreen page, {
    Size size = const Size(400, 1000),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: AppTheme.build(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('a team for a tournament, with its captain', (tester) async {
    final tournaments = _Tournaments([
      {
        'id': 't1',
        'name': 'Monsoon Cup',
        'city': 'Nashik',
        'canAddTeams': true,
      },
      {'id': 't2', 'name': 'City League', 'city': 'Pune', 'canAddTeams': true},
      {'id': 't3', 'name': 'Only a scorer here', 'canAddTeams': false},
    ])..refuse = 'This tournament already has all its teams';
    final opened = <Uri>[];
    await open(
      tester,
      CreateTeamScreen(
        tournaments: tournaments,
        openLink: (link) async {
          opened.add(link);
          return true;
        },
      ),
    );
    expect(find.text('Select type of match'), findsOneWidget);
    expect(find.text('Only a scorer here'), findsNothing);
    final next = find.widgetWithText(FilledButton, 'Next');
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tester.tap(find.text('Monsoon Cup'));
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();

    // The town of the tournament is filled in; the name is missing.
    expect(find.text('Nashik'), findsOneWidget);
    await tester.tap(find.text('Add team'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the team name.'), findsOneWidget);
    expect(server.sent, isEmpty);

    await tester.enterText(field('Team name*'), 'Tala Warriors');
    expect(find.text('Let the captain add team players.'), findsNothing);
    await tester.enterText(
      field('Team captain/coordinator number'),
      '98765 43210',
    );
    await tester.pump();
    expect(find.text('Let the captain add team players.'), findsOneWidget);
    await tester.tap(find.text('Add team'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the captain\'s name.'), findsOneWidget);
    await tester.enterText(field('Team captain name*'), 'Asha');
    await tester.tap(find.text('Add yourself in the team'));
    await tester.pump();

    // The tournament is full: the team is kept, and nothing is added twice.
    await tester.tap(find.text('Add team'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is not in Monsoon Cup yet'), findsOneWidget);
    tournaments.refuse = null;
    await tester.tap(find.text('Add team'));
    await tester.pumpAndSettle();
    final created = [
      for (final call in server.sent)
        if (call.$1 == 'POST /teams') call.$2!,
    ];
    expect(created, hasLength(2));
    expect(created.first, created.last);
    expect(created.last['city'], 'Nashik');
    expect(created.last['shortName'], 'TAL');
    expect(created.last['captain'], {
      'id': isNotEmpty,
      'name': 'Asha',
      'phone': '+919876543210',
      'canAddPlayers': true,
    });
    expect(created.last['me'], {'playerId': isNotEmpty});
    expect(tournaments.entered, ['t1 ${created.last['id']} Tala Warriors']);

    // The captain gets the invitation, then the team page opens.
    expect(find.text('Tala Warriors is ready'), findsOneWidget);
    await tester.tap(find.text('Send on WhatsApp'));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'wa.me');
    expect(opened.single.toString(), contains('invite'));
    expect(find.byType(TeamDetailScreen), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('©'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a team of one\'s own, with the captain from the contacts', (
    tester,
  ) async {
    await open(
      tester,
      CreateTeamScreen(
        tournaments: _Tournaments([]),
        pickContact: () async =>
            (name: 'Asha', numbers: ['98765 43210', '98765 43211']),
      ),
    );
    // No tournament to choose, so "Individual" is selected already.
    expect(find.text('Select tournament'), findsNothing);
    await tester.tap(find.text('Tournament'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You do not organise'), findsOneWidget);
    await tester.tap(find.text('Individual'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Choose from contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('98765 43211'));
    await tester.pumpAndSettle();
    expect(find.text('98765 43211'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);

    // Back goes to the first step, and what was typed stays.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Select type of match'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Asha'), findsOneWidget);
  });

  for (final scale in [1.0, 1.6]) {
    testWidgets('fits a small phone at ${scale}x text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(
        tester,
        CreateTeamScreen(
          tournaments: _Tournaments([
            {
              'id': 't1',
              'name': 'A very long tournament name that needs two lines',
              'canAddTeams': true,
            },
          ]),
        ),
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.enterText(
        field('Team captain/coordinator number'),
        '1234567890',
      );
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await SystemChannels.textInput.invokeMethod('TextInput.hide');
    });
  }
}
