import 'dart:async';

import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/contact_player.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/team_access.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/contact_players_screen.dart';
import 'package:actiscore/ui/select_squad_screen.dart';
import 'package:actiscore/ui/start_match_shared.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers like the server, without a network.
class _Server extends ApiClient {
  final Map<String, Map<String, dynamic>> players = {};
  final List<Map<String, dynamic>> invites = [];
  final Set<String> failing = {};

  /// Stores the player, but the answer never reaches the phone.
  final Set<String> loseAnswer = {};
  Completer<void>? hold;
  int running = 0;
  int most = 0;

  @override
  Future<Map<String, dynamic>> v1(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path.endsWith('/invitations')) {
      invites.add(body!);
      return {
        'invitation': {'inviteUrl': 'https://acti.test/invite/team/abc'},
      };
    }
    running++;
    if (running > most) most = running;
    await hold?.future;
    running--;
    final name = body!['name'] as String;
    if (failing.contains(name)) throw const ApiException('No internet connection.');
    final id = body['id'] as String;
    final isNew = !players.containsKey(id);
    players[id] = body;
    if (loseAnswer.remove(name)) {
      throw const ApiException('No internet connection.');
    }
    return {'created': isNew};
  }
}

void main() {
  late _Server server;
  late AppState state;
  late List<PickedContact?> contacts;
  late List<String> copied;
  late List<Uri> opened;
  late bool hasWhatsApp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    state = AppState(CricketRepository(client: server));
    contacts = [];
    copied = [];
    opened = [];
    hasWhatsApp = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });

  Future<void> open(
    WidgetTester tester, {
    Map<String, String> squad = const {},
    Future<PickedContact?> Function()? pick,
  }) async {
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: ContactPlayersScreen(
            key: UniqueKey(),
            teamId: 'a',
            teamName: 'Tigers',
            squad: squad,
            pick:
                pick ??
                () async => contacts.isEmpty ? null : contacts.removeAt(0),
            openLink: (link) async {
              opened.add(link);
              return hasWhatsApp;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester) async {
    await tester.tap(find.text('From contacts'));
    await tester.pumpAndSettle();
  }

  test('local and international spellings are the same number', () {
    for (final typed in [
      '98000 00001',
      '09800000001',
      '+91 98000-00001',
      '0091 9800000001',
      '919800000001',
    ]) {
      expect(phoneE164(typed), '+919800000001', reason: typed);
    }
    expect(phoneE164('+65 8123 4567'), '+6581234567');
    expect(phoneE164('12345'), isNull);
    expect(phoneE164('no number'), isNull);
    expect(maskedPhone('+919800000001'), '••••••0001');
  });

  testWidgets('choose, check, add and send a link', (tester) async {
    contacts = [
      (name: 'Asha', numbers: ['98000 00001']),
      null,
      (name: 'Bala', numbers: ['98000 00002']),
    ];
    await open(tester);
    await choose(tester); // cancelled in the contact list
    await choose(tester);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Batter · ••••••0002'), findsOneWidget);
    expect(find.textContaining('98000'), findsNothing);
    expect(server.players, isEmpty, reason: 'nothing is sent before Add');

    await tester.tap(find.text('Bala'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bowler'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 2 players'));
    await tester.pumpAndSettle();
    expect(find.text('Added to the team'), findsNWidgets(2));
    expect(
      server.players.values.map((p) => '${p['name']} ${p['role']}').toList(),
      ['Asha batter', 'Bala bowler'],
    );
    expect(server.players.values.first.keys, isNot(contains('phone')));

    final asha = server.players.keys.first;
    await tester.tap(find.text('Send link').first);
    await tester.pumpAndSettle();
    expect(server.invites.single, {'role': 'player', 'playerId': asha});
    expect(opened.single.host, 'wa.me');
    expect(opened.single.path, '/919800000001');
    expect(opened.single.toString(), isNot(contains('+')));
    expect(
      opened.single.queryParameters['text'],
      contains('https://acti.test/invite/team/abc'),
    );
    expect(copied, isEmpty);

    hasWhatsApp = false;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send link').first);
    await tester.pumpAndSettle();
    expect(server.invites.last['phone'], '+919800000001');
    expect(copied.single, contains('https://acti.test/invite/team/abc'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a test number gets the link copied, not WhatsApp', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => shareWithPlayer(
                context,
                phone: '+911000000003',
                name: 'Test Player',
                text: 'Join: https://acti.test/invite/team/xyz',
                open: (link) async {
                  opened.add(link);
                  return true;
                },
              ),
              child: const Text('Share'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(copied.single, contains('invite/team/xyz'));
    expect(find.textContaining('Test number'), findsOneWidget);
    expect(isTestNumber('+911000000001'), isTrue);
    expect(isTestNumber('+911000000000'), isFalse);
    expect(isTestNumber('+919800000001'), isFalse);
  });

  testWidgets('no number, two numbers and no contact list', (tester) async {
    contacts = [(name: 'Asha', numbers: const [])];
    await open(tester);
    expect(find.textContaining('has no phone number'), findsOneWidget);
    await tester.tap(find.text('Add to list'));
    await tester.pumpAndSettle();
    expect(find.text('Batter · No number'), findsOneWidget);

    contacts = [(name: 'Bala', numbers: ['98000 00002', '98000 00003'])];
    await choose(tester);
    await tester.tap(find.text('98000 00003'));
    await tester.pumpAndSettle();
    expect(find.text('Batter · ••••••0003'), findsOneWidget);

    await open(
      tester,
      pick: () async => throw PlatformException(code: 'denied'),
    );
    expect(find.text('Add a player'), findsOneWidget);
    expect(find.textContaining('denied'), findsNothing);
  });

  testWidgets('a number typed as the name moves to the phone field', (tester) async {
    await open(
      tester,
      pick: () async => throw PlatformException(code: 'denied'),
    );
    expect(find.text('Add a player'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '1000000006');
    await tester.pump();
    await tester.tap(find.text('Add to list'));
    await tester.pumpAndSettle();
    expect(find.text('Add a player'), findsOneWidget, reason: 'nothing was added');
    expect(find.textContaining('in the phone field now'), findsOneWidget);
    expect(tester.widget<TextField>(fields.at(0)).controller!.text, '');
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, '1000000006');

    await tester.enterText(fields.at(0), 'Daksh');
    await tester.pump();
    expect(find.textContaining('in the phone field now'), findsNothing);
  });

  testWidgets('people who may be there already are pointed out', (tester) async {
    await PlayerPhones.saveNumbers({'s1': '+919800000001'});
    contacts = [
      (name: 'Ash', numbers: ['+91 98000 00001']),
      (name: 'Bala', numbers: ['98000 00002']),
      (name: 'Bala brother', numbers: ['098000 00002']),
      (name: 'chitra', numbers: ['98000 00004']),
    ];
    await open(tester, squad: {'s1': 'Asha', 's2': 'Chitra'});
    for (var i = 0; i < 3; i++) {
      await choose(tester);
    }
    expect(find.textContaining('belongs to Asha'), findsOneWidget);
    expect(find.text('Same number as Bala in this list.'), findsOneWidget);
    expect(find.text('Same number as Bala brother in this list.'), findsOneWidget);
    expect(find.text('Chitra is already in the squad.'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove Bala brother'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Same number'), findsNothing);
  });

  testWidgets('players added while choosing the squad can be captain', (tester) async {
    const team = Team(id: 'a', name: 'Tigers', shortName: 'TIG');
    TeamAccess.roles.value = {'a': 'owner'};
    addTearDown(TeamAccess.clear);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: SelectSquadScreen(draft: StartMatchDraft(), team: team),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add player'));
    await tester.pumpAndSettle();
    for (final name in ['Asha', 'Bala']) {
      await state.repository.addPlayer(
        Player(id: name, name: name, teamId: team.id),
      );
    }
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    // Somebody added now is meant to play.
    expect(find.textContaining('(2)', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Captain'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Bala'), findsOneWidget);
    expect(find.text('Select at least two players first.'), findsNothing);
  });

  testWidgets('three at a time; a failed one is kept and tried again', (tester) async {
    contacts = [
      for (var i = 1; i <= 5; i++) (name: 'P$i', numbers: ['98000 0000$i']),
    ];
    server
      ..failing.add('P2')
      ..loseAnswer.add('P4')
      ..hold = Completer<void>();
    await open(tester);
    for (var i = 0; i < 4; i++) {
      await choose(tester);
    }
    await tester.tap(find.text('Add 5 players'));
    await tester.pump();
    expect(server.running, 3);
    server.hold!.complete();
    server.hold = null;
    await tester.pumpAndSettle();
    expect(server.most, 3);
    expect(find.text('Added to the team'), findsNWidgets(3));
    expect(
      find.text('Saved on this phone. No internet connection.'),
      findsNWidgets(2),
    );

    // The app is closed and opened again.
    server.failing.clear();
    await open(tester);
    expect(find.text('P1'), findsNothing);
    await tester.tap(find.text('Add 2 players'));
    await tester.pumpAndSettle();
    expect(find.text('Added to the team'), findsOneWidget);
    expect(find.text('Already in the team'), findsOneWidget);
    expect(server.players, hasLength(5));
    expect(await PlayerPhones.unsent('a'), isEmpty);

    await PlayerPhones.clear();
    expect(await PlayerPhones.numbers(), isEmpty);
  });
}
