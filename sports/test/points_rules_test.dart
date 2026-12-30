import 'dart:async';

import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/points_rules.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/points_table.dart';
import 'package:actiscore/ui/points_rules_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers like the server, without a network.
class _Server extends ApiClient {
  Map<String, dynamic> rules = {
    'pointsWin': 2,
    'pointsTie': 1,
    'pointsNoResult': 1,
    'pointsLoss': 0,
    'bonusEnabled': false,
    'bonusPoints': 1,
    'version': 0,
  };
  bool locked = false;
  Completer<void>? holdSave;
  final Map<String, bool> bonus = {'f1': false, 'f2': true};
  final List<Map<String, dynamic>> saves = [];

  Map<String, dynamic> _fixture(String id, String status, {String stage = 's1'}) => {
    'id': id,
    'stageId': stage,
    'round': 'Round $id',
    'teamA': {'id': 'a', 'name': 'Tigers'},
    'teamB': {'id': 'b', 'name': 'Lions'},
    'status': status,
    'bonusEligible': bonus[id] ?? false,
  };

  @override
  Future<Map<String, dynamic>> v1(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path.endsWith('/rules/preview')) {
      return {
        'rules': rules,
        'locked': locked,
        'rows': [
          {'teamName': 'Lions', 'position': 1, 'points': 4, 'oldPosition': 2, 'oldPoints': 2},
          {'teamName': 'Tigers', 'position': 2, 'points': 3, 'oldPosition': 1, 'oldPoints': 3},
        ],
      };
    }
    if (path.endsWith('/rules')) {
      saves.add(body!);
      await holdSave?.future;
      if (body['expectedVersion'] != rules['version']) {
        throw const ApiException('Someone else changed the rules.', code: 'RULES_CHANGED');
      }
      rules = {
        for (final key in rules.keys) key: body[key],
        'version': (rules['version'] as int) + 1,
      };
      return {'rules': rules};
    }
    if (method == 'GET') {
      return {
        'items': [
          _fixture('f1', 'scheduled'),
          _fixture('f2', 'completed'),
          _fixture('f3', 'scheduled', stage: 's2'),
        ],
        'stages': [
          {'id': 's1', 'name': 'League', 'format': 'round_robin'},
          {'id': 's2', 'name': 'Final', 'format': 'knockout'},
        ],
      };
    }
    bonus[path.split('/').last] = body!['bonusEligible'] as bool;
    return {};
  }
}

void main() {
  late _Server server;

  Future<void> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(360, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: AppState(CricketRepository(client: server)),
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const PointsRulesScreen(tournamentId: 'c1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() => server = _Server());

  testWidgets('set points, turn the bonus on and choose a match', (tester) async {
    await open(tester);
    expect(find.text('These are the standard rules.'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save rules')).onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('More for Win'));
    await tester.tap(find.byTooltip('More for Loss'));
    await tester.tap(find.text('Bonus for the winner'));
    await tester.pumpAndSettle();
    expect(find.text('You have changes that are not saved yet.'), findsOneWidget);
    expect(find.text('The winner of a bonus match gets 3 + 1 = 4 points.'), findsOneWidget);
    await tester.tap(find.text('Save rules'));
    await tester.pumpAndSettle();
    expect(server.saves.single, {
      'pointsWin': 3,
      'pointsTie': 1,
      'pointsNoResult': 1,
      'pointsLoss': 1,
      'bonusEnabled': true,
      'bonusPoints': 1,
      'expectedVersion': 0,
    });
    expect(find.text('Saved. Version 1.'), findsOneWidget);

    // Two league matches; the final is a knockout and is not listed.
    expect(find.text('Tigers vs Lions'), findsNWidgets(2));
    expect(find.textContaining('Already started'), findsOneWidget);
    await tester.tap(find.text('Tigers vs Lions').last);
    await tester.pumpAndSettle();
    expect(server.bonus['f2'], isTrue, reason: 'a played match stays as it is');
    await tester.tap(find.text('Tigers vs Lions').first);
    await tester.pumpAndSettle();
    expect(server.bonus['f1'], isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('after a result the change needs a look and a reason', (tester) async {
    server.locked = true;
    await open(tester);
    await tester.tap(find.byTooltip('More for Win'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check the new table'));
    await tester.pumpAndSettle();
    expect(find.text('Lions (place 2 → 1)'), findsOneWidget);
    expect(find.text('2 → 4 pts'), findsOneWidget);
    expect(find.text('3 pts'), findsOneWidget);
    expect(server.saves, isEmpty);
    await tester.enterText(find.byType(TextField), 'Agreed with captains');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recalculate'));
    await tester.pumpAndSettle();
    expect(server.saves.single['recalculate'], isTrue);
    expect(server.saves.single['reason'], 'Agreed with captains');
  });

  testWidgets('a change by someone else is loaded, not overwritten', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('More for Win'));
    await tester.pumpAndSettle();
    server.rules = {...server.rules, 'pointsWin': 5, 'version': 3};
    await tester.tap(find.text('Save rules'));
    await tester.pumpAndSettle();
    expect(find.text('Someone else changed the rules.'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Saved. Version 3.'), findsOneWidget);
  });

  testWidgets('leaving with changes asks first', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('More for Tie'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.text('You have changes that are not saved yet.'), findsOneWidget);
  });

  testWidgets('going back while saving does not ask to throw it away', (
    tester,
  ) async {
    server.holdSave = Completer<void>();
    await open(tester);
    await tester.tap(find.byTooltip('More for Win'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save rules'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsNothing);
    expect(find.text('Please wait a moment.'), findsOneWidget);
    server.holdSave!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Rules saved.'), findsOneWidget);
    expect(find.text('Saved. Version 1.'), findsOneWidget);
  });

  testWidgets('a tap on a team shows where its points come from', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PointsTable(
              rows: [
                PointsRow.fromJson(const {
                  'teamName': 'Tigers',
                  'played': 2,
                  'won': 1,
                  'lost': 1,
                  'points': 5,
                  'basePoints': 4,
                  'bonusPoints': 1,
                  'nrrText': '+0.250',
                  'runsFor': 300,
                  'ballsFor': 237,
                  'runsAgainst': 290,
                  'ballsAgainst': 240,
                  'matches': [
                    {'opponentName': 'Lions', 'result': 'won', 'base': 3, 'bonus': 1},
                    {'opponentName': 'Bears', 'result': 'lost', 'base': 1, 'bonus': 0},
                  ],
                }),
                const PointsRow(name: 'Lions'),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Won against Lions'), findsNothing);
    await tester.tap(find.text('Tigers'));
    await tester.pumpAndSettle();
    expect(find.text('5 points: 4 from results and 1 bonus'), findsOneWidget);
    expect(find.text('300 in 39.3 ov'), findsOneWidget);
    expect(find.text('Won against Lions'), findsOneWidget);
    expect(find.text('3 + 1 bonus'), findsOneWidget);
    expect(find.text('Lost to Bears'), findsOneWidget);
    await tester.tap(find.text('Lions'));
    await tester.pumpAndSettle();
    expect(find.text('Won against Lions'), findsNothing);
    expect(find.text('No league match has a result yet.'), findsOneWidget);

    await tester.tap(find.text('Know more'));
    await tester.pumpAndSettle();
    expect(find.text('Net run rate (NRR)'), findsOneWidget);
  });

  test('older servers without a bonus keep the standard rules', () {
    final rules = PointsRules.fromJson(const {'pointsWin': 2});
    expect(rules.sameAs(const PointsRules()), isTrue);
  });
}
