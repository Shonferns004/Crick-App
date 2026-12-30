import 'package:actiscore/data/models.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/ball_icon.dart';
import 'package:actiscore/ui/match_details_screen.dart';
import 'package:actiscore/ui/start_match_shared.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournament_form_screen.dart';
import 'package:actiscore/ui/your_tournaments_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_server.dart';

final _server = FakeServer({
  '/api/health': {'ok': true},
  '/api/state': sampleState('Demo Cup'),
  '/api/live': <Object?>[],
});

Team _team(String id) =>
    Team(id: id, name: longTeamA, shortName: 'AB', colorValue: 0xFF2563EB);

void main() {
  setUpAll(loadAppFonts);

  for (final (page, build, open) in [
    (
      'the match form',
      () {
        final draft = StartMatchDraft()
          ..teamA = _team('a')
          ..teamB = _team('b');
        for (final id in ['a', 'b']) {
          draft.squads[id] = const [];
          draft.selected[id] = {};
        }
        return MatchDetailsScreen(draft: draft);
      },
      null,
    ),
    ('the tournament form', () => const TournamentFormScreen(), null),
    (
      'the tournament filter',
      () => const Scaffold(body: YourTournamentsTab()),
      Icons.filter_list_rounded,
    ),
  ]) {
    testWidgets('$page shows a picture of every ball', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      addTearDown(tester.view.reset);
      await _server.run(() async {
        final state = await startApp(signedIn: true);
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: AppTheme.build(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: build(),
            ),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        if (open != null) {
          await tester.tap(find.byIcon(open));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
        }
        final balls = find.byType(BallIcon, skipOffstage: false);
        if (balls.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.byWidgetPredicate((w) => w is BallIcon && w.type == 'Tennis'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.ensureVisible(balls.first);
        await tester.pump();
        expect(
          [for (final ball in tester.widgetList<BallIcon>(balls)) ball.type],
          [for (final type in BallType.values) type.label],
        );
        await tester.runAsync(() async {
          for (final image in find.byType(Image).evaluate().toList()) {
            await precacheImage((image.widget as Image).image, image);
          }
        });
        await tester.pump();
        await tester.tap(balls.at(1));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    });
  }
}
