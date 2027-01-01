import 'dart:async';

import 'package:actiscore/data/match_api.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/team_record.dart';
import 'package:actiscore/data/tournament_stats.dart';
import 'package:actiscore/data/scoring_lock.dart';
import 'package:actiscore/data/scoring_results.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/add_players_screen.dart';
import 'package:actiscore/ui/city_picker_screen.dart';
import 'package:actiscore/ui/flow_widgets.dart';
import 'package:actiscore/ui/match_setup_screen.dart';
import 'package:actiscore/ui/match_teams_screen.dart';
import 'package:actiscore/ui/scorecard_screen.dart';
import 'package:actiscore/ui/scoring_screen.dart';
import 'package:actiscore/ui/start_match_shared.dart';
import 'package:actiscore/ui/team_picker_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_server.dart';
import 'helpers/setup_server.dart';

Widget _app(Widget home) => AppScope(
  state: AppState(CricketRepository()),
  child: MaterialApp(theme: AppTheme.build(), home: home),
);

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScoringLock.clear();
  });
  tearDown(MatchApi.stopRetrying);

  Future<void> tap(WidgetTester t, Object what) async {
    final found = what is String
        ? find.text(what).last
        : what is Key
        ? find.byKey(what)
        : what as Finder;
    await t.ensureVisible(found);
    await t.pump();
    await t.tap(found);
    await settleSetup(t);
  }

  /// The button at the bottom of the first page.
  bool canGoOn(WidgetTester t) => t
      .widget<FlowFloatingButton>(find.byType(FlowFloatingButton))
      .onPressed !=
      null;

  /// From the list of teams to the squad, and back with the team.
  Future<void> team(
    WidgetTester t,
    String id, {
    String? tab,
    required int players,
  }) async {
    if (tab != null) await tap(t, tab);
    await tap(t, Key('team-$id'));
    await tap(t, 'Done');
    expect(find.text('Select playing squad '), findsNothing);
    expect(find.textContaining('(0)'), findsOneWidget, reason: 'nobody yet');
    for (var i = 1; i <= players; i++) {
      await tap(t, Key('squad-$id$i'));
    }
    await tap(t, 'Next');
    expect(find.text('Captain, WK, 12th man'), findsOneWidget);
    await tap(t, Key('person-${id}1'));
    await tap(t, 'Done');
  }

  testWidgets('an individual match, from the first page to the toss', (t) async {
    final server = SetupServer();
    await openSetup(t, server, const MatchSetupScreen());
    expect(find.text('What are you scoring?'), findsOneWidget);
    expect(canGoOn(t), isFalse, reason: 'no tournament is chosen');
    await tap(t, 'Individual');
    await tap(t, 'Next');
    expect(find.text('Select team A'), findsOneWidget);
    expect(find.text('Select team B'), findsOneWidget);
    expect(find.text('Next (toss)'), findsNothing);

    // The circle to tap next grows and shrinks.
    Size circle(String label) => t.getSize(
      find.ancestor(
        of: find.byIcon(Icons.add_rounded),
        matching: find.byType(InkWell),
      ).at(label == 'a' ? 0 : 1),
    );
    final sizes = <double>{};
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
      sizes.add(circle('a').width.roundToDouble());
      expect(circle('b').width, 86, reason: 'team B waits');
    }
    expect(sizes.length, greaterThan(3));

    await tap(t, 'Select team A');
    await team(t, 'a', players: 7);
    expect(find.text('Enthusiast Sports'), findsOneWidget);
    expect(find.text('Squad (7)'), findsOneWidget);

    await tap(t, 'Select team B');
    expect(find.byKey(const Key('team-a')), findsNothing, reason: 'is team A');
    await tap(t, const Key('team-b'));
    await tap(t, 'Done');
    for (var i = 1; i <= 6; i++) {
      await tap(t, Key('squad-b$i'));
    }
    await tap(t, 'Next');
    await t.tap(find.text('Done'));
    // The page comes back, then the teams go side by side, then the details
    // appear.
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    Offset at(String name) => t.getCenter(find.text(name));
    expect(at('PCC Thakur').dy, greaterThan(at('Enthusiast Sports').dy + 100));
    expect(find.text('Match type'), findsNothing);
    final ys = <double>[];
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
      ys.add(at('PCC Thakur').dy);
    }
    for (var i = 1; i < ys.length; i++) {
      expect(ys[i], lessThanOrEqualTo(ys[i - 1]), reason: 'no jump back');
    }
    await settleSetup(t);
    expect(at('PCC Thakur').dy, closeTo(at('Enthusiast Sports').dy, 1));
    expect(at('PCC Thakur').dx, greaterThan(at('Enthusiast Sports').dx));

    for (final title in [
      'Match type',
      'No. of overs*',
      'Overs per bowler',
      'Powerplay',
      'City / town*',
      'Ground',
      'Date and time',
      'Ball type',
      'Wagon wheel',
      'Pitch type',
      'Match officials',
      'Schedule match',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    // One match type, and the others behind the arrow.
    expect(find.text('Limited Overs'), findsOneWidget);
    expect(find.text('The Hundred'), findsNothing);
    await tap(t, find.byTooltip('All match types'));
    await tap(t, 'The Hundred');
    expect(
      find.text(
        'Do you want to change your match type from Limited Overs to The Hundred?',
        findRichText: true,
      ),
      findsOneWidget,
    );
    await tap(t, 'No');
    expect(find.textContaining('one innings a side'), findsNothing);
    await tap(t, 'The Hundred');
    await tap(t, 'Continue');
    expect(find.textContaining('one innings a side'), findsOneWidget);
    await tap(t, 'Box Cricket');
    await tap(t, 'Continue');
    expect(find.text('Wagon wheel'), findsNothing, reason: 'no boundary');

    // The overs are needed; the rest follows from them.
    await tap(t, 'Next (toss)');
    expect(find.text('Enter number of overs'), findsOneWidget);
    String typed(String key) => t
        .widget<TextField>(
          find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)),
        )
        .controller!
        .text;
    Finder field(String key) =>
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));
    await t.enterText(field('overs'), '20');
    await t.pump();
    expect(typed('overs-per-bowler'), '4');
    expect(find.text('(1-6)'), findsOneWidget);
    // Three digits. Above fifty overs the scorer says it for the bowlers.
    await t.enterText(field('overs'), '120');
    await t.pump();
    expect(typed('overs'), '120');
    expect(typed('overs-per-bowler'), '');
    expect(find.text('Overs per bowler*'), findsOneWidget);
    await tap(t, 'Next (toss)');
    expect(find.text('Enter overs per bowler'), findsOneWidget);
    await t.enterText(field('overs-per-bowler'), '300');
    await t.pump();
    expect(typed('overs-per-bowler'), '120', reason: 'not more than all');
    await t.enterText(field('overs-per-bowler'), '30');
    await t.enterText(field('overs'), '100');
    await t.pump();
    expect(typed('overs-per-bowler'), '30', reason: 'typed by hand');
    await t.enterText(field('overs'), '5');
    await t.pump();
    expect(typed('overs-per-bowler'), '2');
    expect(find.text('Overlay theme'), findsNothing);
    await tap(t, 'CEMENT');

    // Seven against six: asked every time.
    await tap(t, 'Next (toss)');
    expect(find.text('Playing XI'), findsOneWidget);
    expect(
      find.text(
        'Squad size differs for Enthusiast Sports and PCC Thakur. Want to continue?',
      ),
      findsOneWidget,
    );
    await tap(t, 'No');
    expect(server.saves, isEmpty);
    await tap(t, 'Next (toss)');
    await tap(t, 'Yes');
    await settleSetup(t);
    expect(find.byType(ScoringScreen), findsOneWidget);
    expect(find.text('Who won the toss?'), findsOneWidget);

    final saved = server.saves.first;
    final match = Map<String, dynamic>.from(saved['match'] as Map);
    final details = Map<String, dynamic>.from(match['details'] as Map);
    expect([match['overs'], match['oversPerBowler']], [5, 2]);
    expect(match['venue'], 'Mumbai');
    expect(match['tournament'], 'Individual Matches');
    expect(details['tossOpen'], isTrue);
    expect(details['format'], 'Box Cricket');
    expect(details['pitchType'], 'Cement');
    expect(details['captains'], {'a': 'a1'});
    expect((saved['matchPlayers'] as List).length, 13);

    // First the team, then what it chose.
    await tap(t, const Key('toss-bowl'));
    expect(find.text('Select the team that won the toss'), findsOneWidget);
    await tap(t, 'OK');
    await tap(t, const Key('toss-b'));
    await tap(t, const Key('toss-bowl'));
    await tap(t, "Let's play");
    expect(find.text('Batting - Enthusiast Sports'), findsOneWidget);
    expect(find.text('Bowling - PCC Thakur'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a match that could not be saved is not kept', (t) async {
    final server = SetupServer()..save = SaveResult.offline;
    final draft = StartMatchDraft();
    final state = await openSetup(
      t,
      server,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => MatchTeamsScreen(draft: draft)),
          ),
          child: const Text('open'),
        ),
      ),
    );
    final teams = {
      for (final team in await state.repository.getTeams()) team.id: team,
    };
    for (final (id, count) in [('a', 2), ('b', 2)]) {
      await draft.refreshSquad(state.repository, teams[id]!);
      draft.selected[id] = {for (var i = 1; i <= count; i++) '$id$i'};
    }
    draft
      ..teamA = teams['a']
      ..teamB = teams['b']
      ..overs = 2;
    await tap(t, 'open');
    expect(find.text('Next (toss)'), findsOneWidget, reason: 'both are there');
    await tap(t, 'Schedule match');
    expect(find.textContaining('Cannot save the match online'), findsOneWidget);
    expect(await state.repository.getMatches(), isEmpty);

    server.save = SaveResult.saved;
    await tap(t, 'Schedule match');
    expect(find.text('Match scheduled'), findsOneWidget);
    await tap(t, 'OK');
    expect(find.text('open'), findsOneWidget, reason: 'back at the start');
    expect((await state.repository.getMatches()).length, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a tournament match: rounds first, its teams, its place', (t) async {
    final server = SetupServer();
    final cups = SetupTournaments([
      cup('t1', 'Monsoon Cup'),
      cup('t2', 'Winter Cup', rounds: ['League Matches', 'Semi Final']),
    ]);
    await openSetup(t, server, MatchSetupScreen(tournaments: cups));
    expect(find.text('Monsoon Cup'), findsOneWidget);
    expect(canGoOn(t), isFalse, reason: 'nothing is chosen');

    await tap(t, 'Monsoon Cup');
    await tap(t, 'Next');
    expect(find.textContaining('You have not added rounds'), findsOneWidget);
    await tap(t, 'No');
    await tap(t, 'Add new round');
    await tap(t, 'Semi Final 1');
    await tap(t, 'Add');
    expect(find.textContaining('You have chosen following rounds'), findsOneWidget);
    await tap(t, 'Yes');
    expect(cups.cups.first.rounds, ['Semi Final 1']);
    await tap(t, 'Next');
    expect(
      find.text('Select tournament round to create a match.'),
      findsOneWidget,
    );
    await tap(t, 'OK');
    await tap(t, 'Semi Final 1');
    await tap(t, 'Next');

    await tap(t, 'Select team A');
    for (final tab in ['Tournament Teams', 'Your Teams', 'Opponents', 'Add']) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(find.byKey(const Key('team-c')), findsNothing, reason: 'not in it');
    await team(t, 'a', players: 6);
    await tap(t, 'Select team B');
    await team(t, 'b', players: 6);
    await settleSetup(t);
    await settleSetup(t);

    // One match type, and the others behind the arrow.
    expect(find.text('Limited Overs'), findsOneWidget);
    expect(find.text('Test Match'), findsNothing);
    await tap(t, find.byTooltip('All match types'));
    expect(find.text('Test Match'), findsOneWidget);
    expect(find.text('Thane'), findsOneWidget, reason: 'of the tournament');
    expect(find.text('Central Ground'), findsOneWidget);
    await t.enterText(
      find.descendant(
        of: find.byKey(const Key('overs')),
        matching: find.byType(TextField),
      ),
      '10',
    );
    // The connection fails once: no second match in the tournament.
    server.save = SaveResult.offline;
    await tap(t, 'Next (toss)');
    expect(find.textContaining('Cannot save the match online'), findsOneWidget);
    server.save = SaveResult.saved;
    await tap(t, 'Next (toss)');
    await settleSetup(t);
    expect(find.text('Playing XI'), findsNothing, reason: 'six against six');
    expect(cups.matches, [
      ['a', 'b', 10, 'Central Ground, Thane', 'Semi Final 1'],
    ]);
    final match = server.saves.first['match'] as Map;
    expect(match['id'], 'cup_match_1');
    expect(match['tournament'], 'Monsoon Cup');
    expect((match['details'] as Map)['round'], 'Semi Final 1');
    expect((match['details'] as Map)['ballType'], 'Leather');
    await t.pumpWidget(const SizedBox());
  });

  /// The page with both teams and five overs, on top of another page.
  Future<AppState> details(WidgetTester t, SetupServer server) async {
    final draft = StartMatchDraft();
    final state = await openSetup(
      t,
      server,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => MatchTeamsScreen(draft: draft)),
          ),
          child: const Text('open'),
        ),
      ),
    );
    for (final team in await state.repository.getTeams()) {
      if (team.id == 'a') draft.teamA = team;
      if (team.id == 'b') draft.teamB = team;
    }
    draft.overs = 5;
    await tap(t, 'open');
    return state;
  }

  testWidgets('walkover: one team wins without a ball', (t) async {
    final server = SetupServer();
    final state = await details(t, server);
    await tap(t, find.byTooltip('More'));
    for (final item in [
      'Open camera',
      'Match delayed',
      'Walkover',
      'Match abandoned',
      'Match rules',
    ]) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    await tap(t, 'Walkover');
    await tap(t, const Key('walkover-b'));
    await tap(t, 'Save');
    expect(find.text('open'), findsOneWidget, reason: 'back at the start');
    expect(find.text('PCC won (Walkover)'), findsOneWidget);

    final match = server.saves.single['match'] as Map;
    expect([match['status'], match['resultText']], ['completed', 'PCC won (Walkover)']);
    expect((match['details'] as Map)['result'], {
      'kind': 'won',
      'winnerId': 'b',
      'reason': 'Walkover',
      'allOvers': false,
    });
    expect(server.saves.single['innings'], isEmpty);

    // It counts for both teams, though nobody batted.
    final repo = state.repository;
    final (won, lost) = (await TeamRecord.build(repo, 'b'), await TeamRecord.build(repo, 'a'));
    expect([won.played, won.won, lost.lost], [1, 1, 1]);
    final stats = await TournamentStats.build(repo, await repo.getMatches());
    expect(
      [for (final row in stats.standings) (row.teamId, row.played, row.points)],
      [('b', 1, 2), ('a', 1, 0)],
    );
    // Its page opens without an innings.
    unawaited(
      Navigator.of(t.element(find.text('open'))).push<void>(
        MaterialPageRoute(
          builder: (_) => ScorecardScreen(matchId: '${match['id']}'),
        ),
      ),
    );
    await settleSetup(t);
    expect(t.takeException(), isNull);
    expect(find.textContaining('Walkover'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a match that is abandoned before the toss', (t) async {
    final server = SetupServer();
    await details(t, server);
    await tap(t, find.byTooltip('More'));
    await tap(t, 'Match abandoned');
    await tap(t, 'No');
    expect(server.saves, isEmpty);
    await tap(t, find.byTooltip('More'));
    await tap(t, 'Match abandoned');
    await tap(t, 'Yes');
    final match = server.saves.single['match'] as Map;
    expect([match['status'], match['resultText']], ['abandoned', 'Match abandoned']);
    expect(find.text('open'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a match of the schedule: its teams are fixed', (t) async {
    final server = SetupServer();
    final draft = StartMatchDraft(tournament: cup('t1', 'Monsoon Cup'), round: 'Round 2')
      ..ground = 'Oval, Thane'
      ..linkMatch = (overs) async => 'fixture_match_$overs';
    String? opened;
    final state = await openSetup(
      t,
      server,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => opened = await Navigator.of(context).push<String>(
            MaterialPageRoute(builder: (_) => MatchTeamsScreen(draft: draft)),
          ),
          child: const Text('open'),
        ),
      ),
    );
    final teams = {
      for (final team in await state.repository.getTeams()) team.id: team,
    };
    for (final id in ['a', 'b']) {
      await draft.refreshSquad(state.repository, teams[id]!);
    }
    draft
      ..likeTournament(const [])
      ..teamA = teams['a']
      ..teamB = teams['b']
      ..overs = 6;
    await tap(t, 'open');
    expect(find.text('Schedule match'), findsNothing, reason: 'it has a date');
    expect(find.byTooltip('Change team'), findsNothing);
    await tap(t, 'Next (toss)');
    expect(
      find.text('Choose at least two players for Enthusiast Sports'),
      findsOneWidget,
    );
    for (final id in ['a', 'b']) {
      await tap(t, find.text('Select squad').first);
      for (var i = 1; i <= 3; i++) {
        await tap(t, Key('squad-$id$i'));
      }
      await tap(t, 'Next');
      await tap(t, 'Done');
    }
    await tap(t, 'Next (toss)');
    await settleSetup(t);
    expect(opened, 'fixture_match_6');
    final match = server.saves.single['match'] as Map;
    expect([match['id'], match['venue']], ['fixture_match_6', 'Oval, Thane']);
    expect((match['details'] as Map)['round'], 'Round 2');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('back from a squad returns to the team list and takes no team', (
    t,
  ) async {
    final draft = StartMatchDraft();
    await openSetup(
      t,
      SetupServer(),
      MatchTeamsScreen(draft: draft),
      roles: const {},
    );

    Future<void> openTeam() async {
      await tap(t, 'Opponents');
      await tap(t, const Key('team-b'));
      await tap(t, 'Done');
      expect(find.text('Next'), findsOneWidget, reason: 'the squad');
    }

    await tap(t, 'Select team A');
    await openTeam();
    await tap(t, find.byTooltip('Back').last);
    expect(find.text('Opponents'), findsOneWidget, reason: 'the team list');
    expect(draft.teamA, isNull);

    // So does the phone's back button or a side swipe.
    await openTeam();
    await t.binding.handlePopRoute();
    await settleSetup(t);
    expect(find.text('Opponents'), findsOneWidget);
    expect(draft.teamA, isNull);

    // Leaving the team list keeps the match screen as it was.
    await t.binding.handlePopRoute();
    await settleSetup(t);
    expect(find.text('Opponents'), findsNothing);
    expect(draft.teamA, isNull);

    // One player is no squad.
    await tap(t, 'Select team A');
    await openTeam();
    await tap(t, const Key('squad-b1'));
    await tap(t, 'Next');
    expect(find.text('Choose at least two players'), findsOneWidget);
    await tap(t, 'Select all');
    await tap(t, 'Next');

    // The slider: search for the keeper, nobody is left as 12th man. Nobody
    // keeps the wicket until somebody is tapped.
    await tap(t, 'Wicket keeper');
    expect(
      t.widgetList<FlowPlayerRow>(find.byType(FlowPlayerRow)).where((row) => row.selected),
      isEmpty,
    );
    await t.enterText(find.byType(TextField).last, 'dev');
    await settleSetup(t);
    expect(find.byKey(const Key('person-b3')), findsNothing);
    await tap(t, const Key('person-b2'));
    await tap(t, '12th man');
    expect(find.text('Everybody of the team is in the squad.'), findsOneWidget);
    await tap(t, 'Done');
    expect(draft.teamA?.id, 'b');
    expect(draft.keepers, {'b': 'b2'});
    expect(find.text('Squad (6)'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('team picker: teams first for A, opponents first for B', (t) async {
    for (final (slot, first) in [
      (TeamSlot.a, 'Your Teams'),
      (TeamSlot.b, 'Opponents'),
    ]) {
      await openSetup(
        t,
        SetupServer(),
        TeamPickerScreen(key: ValueKey(slot), draft: StartMatchDraft(), slot: slot),
      );
      expect(
        t.getCenter(find.text(first)).dx,
        lessThan(150),
        reason: 'the first tab',
      );
      await tap(t, 'Add');
      for (final label in ['Team name*', 'Add photo', 'Add yourself in the team', 'Add team']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  for (final (width, scale) in [(320.0, 1.3), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('fits $width wide with text at $scale', (t) async {
      final draft = StartMatchDraft();
      final state = await openSetup(
        t,
        SetupServer(),
        MatchTeamsScreen(draft: draft),
        size: Size(width, width == 320 ? 568 : 800),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      );
      expect(t.takeException(), isNull);
      final teams = {
        for (final team in await state.repository.getTeams()) team.id: team,
      };
      for (final id in ['a', 'b']) {
        await draft.refreshSquad(state.repository, teams[id]!);
        draft.selected[id] = {'${id}1', '${id}2'};
      }
      const long = 'Royal Challengers Bhayandar Cricket Club';
      draft
        ..teamA = const Team(id: 'a', name: long, shortName: 'RCB')
        ..teamB = const Team(id: 'b', name: long, shortName: 'RCB');
      await openSetup(
        t,
        SetupServer(),
        MatchTeamsScreen(key: const Key('both'), draft: draft),
        size: Size(width, width == 320 ? 568 : 800),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.text('Match type'), findsOneWidget);
      // The name and the button end above the details.
      expect(
        t.getBottomLeft(find.text('Squad (2)').first).dy,
        lessThan(t.getTopLeft(find.text('Match type')).dy),
      );
      await t.ensureVisible(find.text('Others'));
      await t.pump();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('add players and city picker screens render', (tester) async {
    const team = Team(id: 'a', name: 'Ju', shortName: 'JU');
    await tester.pumpWidget(_app(AddPlayersScreen(team: team)));
    await tester.pumpAndSettle();

    expect(find.text('Invite players via'), findsOneWidget);
    expect(find.text('Add via phone number'), findsOneWidget);
    expect(find.text('Add from contacts'), findsOneWidget);
    expect(find.text('Copy a new invitation'), findsOneWidget);

    await tester.pumpWidget(_app(const CityPickerScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Select city'), findsOneWidget);
    expect(find.text('Ahmedabad'), findsOneWidget);
  });
}
