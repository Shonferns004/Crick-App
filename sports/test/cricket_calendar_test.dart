import 'package:actiscore/data/badge_api.dart';
import 'package:actiscore/data/cricket_calendar.dart';
import 'package:actiscore/data/cricket_career.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/cricket_calendar_screen.dart';
import 'package:actiscore/ui/cricket_screen.dart';
import 'package:actiscore/ui/floating_tab_bar.dart';
import 'package:actiscore/ui/home_shell.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_server.dart';

final _today = DateTime(2027, 1, 20);

/// A phone with five matches of the player ta1: 10, 16 and 16 December, 1 and
/// 13 January. The match that is set up for later does not count.
Map<String, Object?> _state() {
  final state = sampleState('Demo Cup');
  final days = {
    'm_old0': DateTime(2026, 12, 16, 9),
    'm_old1': DateTime(2026, 12, 16, 15),
    'm_old2': DateTime(2026, 12, 10, 23, 30),
    'm_old3': DateTime(2027, 1, 1, 0, 10),
    'm_old4': DateTime(2027, 1, 13, 18),
    'm_next': DateTime(2027, 1, 19),
  };
  final matches = (state['matches']! as List)
      .cast<Map<String, Object?>>()
      .where((match) => days.containsKey(match['id']))
      .toList();
  for (final match in matches) {
    match['created_at'] = days[match['id']]!.millisecondsSinceEpoch;
  }
  final first = (state['matchPlayers']! as List)
      .cast<Map<String, Object?>>()
      .where((row) => row['match_id'] == 'm_old0')
      .toList();
  return {
    ...state,
    'matches': matches,
    'matchPlayers': [
      for (final id in days.keys)
        for (final row in first) {...row, 'match_id': id},
    ],
  };
}

FakeServer _server({bool linked = true, Map<String, Object?> more = const {}}) =>
    FakeServer({
      '/api/health': {'ok': true},
      '/api/state': _state(),
      '/api/live': <Object?>[],
      '/api/me/cricket-profile': {
        'name': 'Asha Kulkarni',
        'username': 'asha',
        'playerId': linked ? 'ta1' : '',
      },
      '/api/me/badges': {
        'items': [
          {
            'id': 'b1',
            'name': 'First fifty',
            'description': 'Fifty runs in a match',
            'icon': '★',
            'matchId': 'm_old0',
            'earnedAt': DateTime(2026, 12, 17, 8).millisecondsSinceEpoch,
          },
        ],
      },
      '/api/matches/m_old0/mvp': {
        'players': [
          {'playerId': 'ta1', 'name': 'A', 'total': 1.66},
        ],
      },
      ...more,
    });

Future<CricketCalendar> _calendar(AppState state) async => CricketCalendar.of(
  career: await CricketCareer.build(repo: state.repository, playerId: 'ta1'),
  matches: await state.repository.getMatches(limit: 1 << 30),
  badges: [
    AwardedBadge.fromJson({
      'id': 'b1',
      'matchId': 'm_old0',
      'earnedAt': DateTime(2026, 12, 17, 8).millisecondsSinceEpoch,
    }),
  ],
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _pump(
  WidgetTester tester,
  AppState state,
  Widget home, {
  double width = 390,
  double height = 1500,
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.build(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(loadAppFonts);

  test('the numbers of the weeks', () {
    expect(weekNumber(DateTime(2026, 12, 14)), 51);
    expect(weekNumber(DateTime(2026, 12, 28)), 53);
    expect(weekNumber(DateTime(2027, 1, 4)), 1);
    expect(weekNumber(DateTime(2024, 12, 30)), 1);
    expect(mondayOf(DateTime(2027, 1, 1)), DateTime(2026, 12, 28));
    expect(mondayOf(DateTime(2026, 12, 14)), DateTime(2026, 12, 14));
  });

  test('matches and badges are put on their days', () async {
    await _server().run(() async {
      final calendar = await _calendar(await startApp());
      expect(calendar.on(DateTime(2026, 12, 16))!.matches, hasLength(2));
      expect(calendar.on(DateTime(2026, 12, 10))!.matches, hasLength(1));
      expect(calendar.on(DateTime(2026, 12, 17))!.badges, hasLength(1));
      // Not begun yet.
      expect(calendar.on(DateTime(2027, 1, 19)), isNull);
      expect(calendar.matchesIn(2026), 3);
      expect(calendar.matchesIn(2027), 2);
      expect(calendar.years(_today), [2027, 2026]);

      const all = CalendarView.all;
      expect(
        calendar.weeks(2026, all).map((week) => (week.number, week.count)),
        [(51, 3), (50, 1)],
      );
      // 1 January lies in the last week of the old year, but counts here.
      expect(
        calendar.weeks(2027, all).map((week) => (week.number, week.count)),
        [(2, 1), (53, 1)],
      );
      expect(calendar.weeks(2026, CalendarView.badges), hasLength(1));
      expect(calendar.countIn(2026, 12, all), 4);
      expect(calendar.countIn(2026, 12, CalendarView.matches), 3);

      final scored = calendar
          .on(DateTime(2026, 12, 16))!
          .matches
          .firstWhere((match) => match.match.id == 'm_old0');
      expect(scored.runs, greaterThan(0));
      expect(scored.wickets, isNull);
      expect(scored.opponentId, 'tb');
      expect(
        CalendarView.runs.count(calendar.on(DateTime(2026, 12, 16))),
        1,
      );
      // Only the matches for a team, and the badges of these matches.
      expect(calendar.where(teamId: 'tb').isEmpty, isTrue);
      expect(calendar.where(teamId: 'ta').countIn(2026, 12, all), 4);
      expect(calendar.where(won: true).matchesIn(2026), lessThan(3));
    });
  });

  testWidgets('weeks, months and another year', (tester) async {
    await _server().run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, CricketCalendarScreen(today: _today));
      expect(
        find.text('2 active weeks this year, Asha. A good start!'),
        findsOneWidget,
      );
      expect(find.textContaining('Week 2 ', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('(28 Dec–3 Jan)', findRichText: true),
        findsOneWidget,
      );

      await tester.tap(find.text('2027'));
      await _settle(tester);
      await tester.tap(find.text('2026'));
      await _settle(tester);
      expect(find.text('2 active weeks in 2026, Asha.'), findsOneWidget);
      expect(find.text('Matches in 2026'), findsOneWidget);
      expect(find.text('3 activities'), findsOneWidget);

      await tester.tap(find.text('Monthly'));
      await _settle(tester);
      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('4 activities'), findsOneWidget);
      await tester.tap(find.byTooltip('Month after'));
      await _settle(tester);
      expect(find.text('January 2027'), findsOneWidget);
      expect(find.text('2 activities'), findsOneWidget);
      // The next month has not begun.
      await tester.tap(find.byTooltip('Month after'));
      await _settle(tester);
      expect(find.text('January 2027'), findsOneWidget);
    });
  });

  testWidgets('a day tells what happened', (tester) async {
    await _server().run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, CricketCalendarScreen(today: _today));
      await tester.tap(find.text('Monthly'));
      await _settle(tester);
      await tester.tap(find.byTooltip('Month before'));
      await _settle(tester);
      await tester.tap(find.bySemanticsLabel('15 December'));
      await _settle(tester);
      expect(find.text('Nothing on 15 December'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));

      await tester.tap(find.bySemanticsLabel('16 December, 2 activities'));
      await _settle(tester);
      expect(find.text('Wednesday, 16 Dec 2026'), findsOneWidget);
      expect(find.text('$longTeamA vs $longTeamB'), findsNWidgets(2));
      expect(find.text('Match played'), findsNWidgets(2));
      expect(find.text('Batting'), findsOneWidget);
      expect(find.text('View scorecard'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Close'));
      await _settle(tester);

      await tester.tap(find.bySemanticsLabel('17 December, 1 activity'));
      await _settle(tester);
      expect(find.text('First fifty'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  testWidgets('chips choose what is shown', (tester) async {
    await _server().run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, CricketCalendarScreen(today: _today));
      await tester.ensureVisible(find.text('Wickets'));
      await tester.tap(find.text('Wickets'));
      await _settle(tester);
      expect(find.text('Nothing here'), findsOneWidget);
      expect(find.text('Wickets you took that day'), findsOneWidget);
      await tester.ensureVisible(find.text('All'));
      await tester.tap(find.text('All'));
      await _settle(tester);
      expect(find.text('Nothing here'), findsNothing);

      await tester.ensureVisible(find.text('Filters'));
      await tester.tap(find.text('Filters'));
      await _settle(tester);
      await tester.tap(find.text('Lost'));
      await tester.tap(find.text('Done'));
      await _settle(tester);
      expect(find.text('Filters (1)'), findsOneWidget);
    });
  });

  testWidgets('without a player the page says how to get one', (tester) async {
    await _server(linked: false).run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, CricketCalendarScreen(today: _today));
      expect(
        find.textContaining('Join a team with your account'),
        findsOneWidget,
      );
      expect(find.textContaining('No cricket this year yet'), findsOneWidget);
    });
  });

  testWidgets('a lost connection is not an empty calendar', (tester) async {
    await _server(
      more: {
        '/api/me/cricket-profile': (_) => FakeServer.error(500, 'X', 'Oops'),
      },
    ).run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, CricketCalendarScreen(today: _today));
      expect(find.text('Could not load your calendar'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  testWidgets('the bar stays clear of the tabs, whatever the phone', (
    tester,
  ) async {
    await _server().run(() async {
      final state = await startApp(signedIn: true);
      for (final (inset, scale) in [(0.0, 1.0), (48.0, 1.0), (24.0, 1.5)]) {
        tester.view.padding = FakeViewPadding(bottom: inset);
        tester.view.viewPadding = FakeViewPadding(bottom: inset);
        await _pump(tester, state, const HomeShell(), height: 800, scale: scale);
        await tester.tap(find.byIcon(Icons.sports_cricket_outlined).last);
        await _settle(tester);
        final bar = tester.getRect(
          find.descendant(
            of: find.byType(CricketCalendarBar),
            matching: find.byType(Material),
          ),
        );
        final tabs = tester.getRect(
          find
              .descendant(
                of: find.byType(FloatingTabBar),
                matching: find.byType(BackdropFilter),
              )
              .first,
        );
        final gap = tabs.top - bar.bottom;
        expect(gap, inInclusiveRange(4, 24), reason: '$inset, x$scale');
      }
    });
  });

  testWidgets('the bar on the Matches page opens it, for members only', (
    tester,
  ) async {
    await _server().run(() async {
      await _pump(
        tester,
        await startApp(signedIn: true),
        const CricketScreen(),
        height: 800,
      );
      await tester.tap(find.byType(CricketCalendarBar));
      await _settle(tester);
      expect(find.byType(CricketCalendarScreen), findsOneWidget);
      await _pump(tester, await startApp(), const CricketScreen(), height: 800);
      expect(find.byType(CricketCalendarBar), findsNothing);
    });
  });

  for (final (width, scale) in [(320.0, 1.3), (360.0, 1.6), (850.0, 1.0)]) {
    testWidgets('fits ${width.toInt()} px, text x$scale', (tester) async {
      await _server().run(() async {
        final state = await startApp(signedIn: true);
        final height = width > 800 ? 390.0 : 640.0;
        await _pump(
          tester,
          state,
          const CricketScreen(),
          width: width,
          height: height,
          scale: scale,
        );
        await _pump(
          tester,
          state,
          CricketCalendarScreen(today: DateTime(2026, 12, 31)),
          width: width,
          height: height,
          scale: scale,
        );
        final list = find.byType(ListView);
        await tester.drag(list, const Offset(0, -3000));
        await _settle(tester);
        await tester.drag(list, const Offset(0, 3000));
        await _settle(tester);
        await tester.tap(find.text('Monthly'));
        await _settle(tester);
        final day = find.bySemanticsLabel('16 December, 2 activities');
        await tester.scrollUntilVisible(
          day,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        await tester.tap(day);
        await _settle(tester);
        expect(find.text('Wednesday, 16 Dec 2026'), findsOneWidget);
        await tester.drag(
          find.byType(SingleChildScrollView).last,
          const Offset(0, -3000),
        );
        await _settle(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
      });
    });
  }
}
