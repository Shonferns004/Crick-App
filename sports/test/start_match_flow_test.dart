import 'package:cricket_app/data/models.dart';
import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/add_players_screen.dart';
import 'package:cricket_app/ui/city_picker_screen.dart';
import 'package:cricket_app/ui/match_details_screen.dart';
import 'package:cricket_app/ui/match_setup_screen.dart';
import 'package:cricket_app/ui/match_teams_screen.dart';
import 'package:cricket_app/ui/start_match_shared.dart';
import 'package:cricket_app/ui/team_picker_screen.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget home) {
  final state = AppState(CricketRepository());
  return AppScope(
    state: state,
    child: MaterialApp(theme: AppTheme.build(), home: home),
  );
}

Team _team(String id, String name, String shortName, int color) =>
    Team(id: id, name: name, shortName: shortName, colorValue: color);

void main() {
  testWidgets('start a match opens mode selection and team step', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const MatchSetupScreen()));

    expect(find.text('What are you scoring?'), findsOneWidget);
    expect(find.text('Tournament'), findsOneWidget);
    expect(find.text('Individual'), findsOneWidget);

    await tester.tap(find.text('Tournament'));
    await tester.pumpAndSettle();
    expect(find.text('Your tournaments'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Select team A'), findsOneWidget);
    expect(find.text('Select team B'), findsOneWidget);
  });

  testWidgets('team picker shows tabs, search and add team form', (
    tester,
  ) async {
    final draft = StartMatchDraft();
    await tester.pumpWidget(
      _app(TeamPickerScreen(draft: draft, slot: TeamSlot.a)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Select team A'), findsOneWidget);
    expect(find.text('Your Teams'), findsOneWidget);
    expect(find.text('Opponents'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add team logo'), findsOneWidget);
    expect(find.text('Enter team name'), findsOneWidget);
    expect(find.text('Add yourself to this team'), findsOneWidget);
    expect(find.text('Add team'), findsOneWidget);
  });

  testWidgets('match details renders the format form', (tester) async {
    final teamA = _team('a', 'Ju', 'JU', 0xFF2563EB);
    final teamB = _team('b', 'Old', 'OL', 0xFFDB2777);
    final draft = StartMatchDraft()
      ..teamA = teamA
      ..teamB = teamB;
    draft.squads[teamA.id] = const <Player>[];
    draft.squads[teamB.id] = const <Player>[];
    draft.selected[teamA.id] = <String>{};
    draft.selected[teamB.id] = <String>{};

    await tester.pumpWidget(_app(MatchDetailsScreen(draft: draft)));
    await tester.pumpAndSettle();

    expect(find.text('Match officials'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Match type'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Match type'), findsOneWidget);
    expect(find.text('Limited Overs'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('No. of overs*'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No. of overs*'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('City / town*'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('City / town*'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Ball type'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ball type'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Wagon wheel'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Wagon wheel'), findsOneWidget);
    expect(find.text('Schedule match'), findsOneWidget);
    expect(find.text('Next (toss)'), findsOneWidget);
  });

  testWidgets('add players and city picker screens render', (tester) async {
    final team = _team('a', 'Ju', 'JU', 0xFF2563EB);
    await tester.pumpWidget(_app(AddPlayersScreen(team: team)));
    await tester.pumpAndSettle();

    expect(find.text('Invite players via'), findsOneWidget);
    expect(find.text('Add via phone number'), findsOneWidget);
    expect(find.text('Add from contacts'), findsOneWidget);
    expect(find.text('Team QR code'), findsOneWidget);

    await tester.pumpWidget(_app(const CityPickerScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Select city'), findsOneWidget);
    expect(find.text('Ahmedabad'), findsOneWidget);
  });

  testWidgets('team step renders selected teams', (tester) async {
    final teamA = _team('a', 'Ju', 'JU', 0xFF2563EB);
    final teamB = _team('b', 'Old', 'OL', 0xFFDB2777);
    final draft = StartMatchDraft()
      ..teamA = teamA
      ..teamB = teamB;
    draft.squads[teamA.id] = const <Player>[];
    draft.squads[teamB.id] = const <Player>[];
    draft.selected[teamA.id] = <String>{};
    draft.selected[teamB.id] = <String>{};

    await tester.pumpWidget(_app(MatchTeamsScreen(draft: draft)));
    expect(find.text('Ju'), findsOneWidget);
    expect(find.text('Old'), findsOneWidget);
    expect(find.text('Select squad'), findsNWidgets(2));
  });
}
