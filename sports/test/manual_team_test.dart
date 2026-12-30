import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/ui/manual_team_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('grounds are kept in one field and read back as a list', () {
    expect(joinGrounds(['Oval', 'Azad Maidan']), 'Oval | Azad Maidan');
    expect(splitGrounds('Oval | Azad Maidan'), ['Oval', 'Azad Maidan']);
    expect(splitGrounds('sec 9 ground, Mumbai'), ['sec 9 ground, Mumbai']);
    expect(splitGrounds(''), isEmpty);
  });

  testWidgets('add team manually sends the typed team and players', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String? sentName;
    List<ManualPlayer> sentPlayers = const [];
    String? firstId;
    var calls = 0;
    bool? result;
    final screen = ManualTeamScreen(
          tournamentName: 'Test Cup',
          onSubmit: ({
            required teamId,
            required name,
            required shortName,
            required players,
          }) async {
            calls += 1;
            firstId ??= teamId;
            expect(teamId, firstId, reason: 'a retry keeps the same team id');
            sentName = name;
            sentPlayers = players;
            return calls == 1 ? 'Server busy' : null;
          },
        );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => screen),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Nothing typed yet: the screen says what is missing.
    await tester.tap(find.text('Add team'));
    await tester.pump();
    expect(find.text('Enter the team name (2 or more letters).'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Team name'), 'Street Kings');
    await tester.enterText(find.widgetWithText(TextField, 'Player 1'), 'Ravi');
    await tester.tap(find.text('Add team'));
    await tester.pump();
    expect(find.text('Add at least 2 players.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Player 2'), 'Sameer');
    await tester.tap(find.text('Add team'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Server busy'), findsOneWidget);

    await tester.tap(find.text('Add team'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(result, isTrue);
    expect(sentName, 'Street Kings');
    expect(sentPlayers.map((p) => p.name).toList(), ['Ravi', 'Sameer']);
    expect(firstId, startsWith('t_'));
  });
}
