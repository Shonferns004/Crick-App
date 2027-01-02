import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/data/highlight_api.dart';
import 'package:actiscore/ui/cricket_screen.dart';
import 'package:actiscore/ui/highlight_screen.dart';
import 'package:actiscore/ui/match_center_screen.dart';
import 'package:actiscore/ui/match_highlights_screen.dart';
import 'package:actiscore/ui/scoring_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournament_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_server.dart';

const _cup = 'Maharashtra Inter-District Twilight Premier League Championship';

Map<String, Object?> _tournament(int i, {bool mine = false}) => {
  'id': 'cup$i',
  'name': '$_cup $i',
  'city': 'Chhatrapati Sambhajinagar',
  'ground': 'Jawaharlal Nehru International Cricket Stadium',
  'startDate': DateTime(2026, 12, 1).millisecondsSinceEpoch,
  'endDate': DateTime(2027, 1, 20).millisecondsSinceEpoch,
  'category': 'CORPORATE',
  'ballType': 'Tennis',
  'pitchType': 'Astroturf',
  'matchTypes': ['Limited Overs'],
  'state': 'published',
  'registrationState': 'open',
  'organiserName': 'Venkatanarasimharajuvaripeta Lakshminarayan',
  'organiserNumber': '9999999999',
  'organiserEmail': 'a.very.long.organiser.address@example-company.com',
  'matchCount': 128,
  'status': 'ongoing',
  'followerCount': 12873,
  'isFollowing': i.isEven,
  'canManage': mine,
};

const _permissions = [
  'manage_tournament',
  'manage_members',
  'manage_registrations',
  'manage_announcements',
  'score_matches',
];

FakeServer _server() {
  const api = '/api/v1/tournaments';
  final team = {'id': 'ta', 'name': longTeamA, 'shortName': 'RCBH'};
  final other = {'id': 'tb', 'name': longTeamB, 'shortName': 'SGWX'};
  final live = {
    'matchId': 'm_live',
    'status': 'live',
    'overs': 20,
    'teamA': team,
    'teamB': other,
    'battingTeamId': 'ta',
    'score': {
      'runs': 248,
      'wickets': 10,
      'overs': '19.5',
      'legalBalls': 119,
      'runRate': 12.42,
    },
  };
  return FakeServer({
    '/api/health': {'ok': true},
    '/api/state': sampleState('$_cup 1'),
    '/api/live': [live, live],
    '/api/tickers': [
      {'id': 'live:1', 'text': 'RCBH 248/10 (19.5) vs SGWX', 'kind': 'score'},
      {'id': 'n', 'text': 'Long admin line ' * 8, 'kind': 'promo'},
    ],
    '/api/v1/highlights': {
      'items': [
        for (final (i, event)
            in ['six', 'four', 'wicket', 'catch', 'milestone', 'six'].indexed)
          sampleHighlight('h$i', event: event),
      ],
    },
    '/api/v1/matches/m_live/highlights': {
      'canEdit': true,
      'videos': [
        {
          'id': 'v1',
          'youtubeId': 'aaaaaaaaaaa',
          'kind': 'live',
          'startedAt': 1,
          'offsetSeconds': -125,
        },
        {'id': 'v2', 'youtubeId': 'bbbbbbbbbbb', 'kind': 'recorded'},
      ],
      'items': [
        sampleHighlight('h0', automatic: true),
        sampleHighlight('h1', event: 'milestone', start: null),
        sampleHighlight('h2', event: 'wicket', start: null, video: false),
        sampleHighlight('h3', event: 'catch'),
      ],
    },
    'POST /api/v1/matches/m_live/lease': {
      'lease': {'epoch': 1},
    },
    '/api/v1/me/teams': {
      'items': [
        {...team, 'membershipRole': 'vice_captain'},
      ],
    },
    '$api/browse': {
      'items': [for (var i = 1; i <= 8; i++) _tournament(i, mine: i == 1)],
      'total': 8,
      'nextOffset': null,
    },
    '$api/cup1': {'tournament': _tournament(1, mine: true)},
    '$api/cup1/summary': {
      'status': 'ongoing',
      'followerCount': 12873,
      'isFollowing': false,
      'organiser': {
        'name': 'Venkatanarasimharajuvaripeta Lakshminarayan',
        'city': 'Chhatrapati Sambhajinagar',
        'tournamentsOrganised': 128,
      },
      'shareUrl': 'https://example.com/t/cup1',
    },
    '$api/cup1/access': {
      'access': {
        'role': 'owner',
        'owner': true,
        'authenticated': true,
        'permissions': _permissions,
        'canManageMembers': true,
        'canManageRegistrations': true,
        'canManageAnnouncements': true,
        'canApproveAnnouncements': true,
        'canSubmitAnnouncements': true,
        'canManageFixtures': true,
        'canManageRules': true,
        'canScoreMatches': true,
      },
    },
    '$api/cup1/teams': {
      'items': [
        {'id': 'r1', 'status': 'approved', 'team': team, 'roster': []},
        {'id': 'r2', 'status': 'approved', 'team': other, 'roster': []},
      ],
    },
    '$api/cup1/members': {
      'items': [
        {
          'id': 'm1',
          'name': 'Venkatanarasimharajuvaripeta Lakshminarayan',
          'role': 'co_organizer',
        },
      ],
      'permissionKeys': _permissions,
    },
    '$api/cup1/invitations': {
      'items': [
        {
          'id': 'i1',
          'invitedUserName': 'Venkatanarasimharajuvaripeta',
          'role': 'co_organizer',
          'status': 'pending',
        },
      ],
    },
    '$api/cup1/registrations': {
      'items': [
        {
          'id': 'r3',
          'status': 'waitlisted',
          'team': team,
          'waitReason': 'players',
          'roster': [
            {'name': 'Venkatanarasimharajuvaripeta', 'status': 'invited'},
          ],
        },
      ],
    },
    '$api/cup1/announcements': {
      'items': [
        {
          'id': 'a1',
          'title': 'Ground change for every semi final match on Sunday',
          'body': 'Please reach the ground early. ' * 6,
          'status': 'pending',
          'authorName': 'Venkatanarasimharajuvaripeta Lakshminarayan',
        },
      ],
    },
    '$api/cup1/fixtures': {'items': [], 'stages': []},
    '$api/cup1/standings': {'rows': []},
  });
}

/// Pumps [home] on a phone [width] wide with text [scale] times as big, and
/// fails on anything that overflows.
Future<void> _pump(
  WidgetTester tester,
  AppState state,
  Widget home,
  double width,
  double scale,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 740);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        theme: AppTheme.build(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await _settle(tester);
}

/// The live match of the sample after one over: Aditya is out on the third
/// ball and Suresh comes in; Kunal never faces one.
Map<String, Object?> _overWithWicket() {
  final state = sampleState('Cup');
  const names = {'ta1': 'Aditya', 'ta2': 'Kunal', 'ta3': 'Suresh', 'tb1': 'Farhan'};
  state['players'] = [
    for (final player in state['players']! as List)
      {
        ...player as Map<String, Object?>,
        if (names[player['id']] case final String name) 'name': name,
      },
  ];
  state['events'] = [
    for (var i = 0; i < 6; i++)
      BallEvent(
        id: 'o$i',
        inningsId: 'm_live_i1',
        seq: i + 1,
        batterId: i < 3 ? 'ta1' : 'ta3',
        nonStrikerId: 'ta2',
        bowlerId: 'tb1',
        runsBat: i == 2 ? 0 : 4,
        isWicket: i == 2,
        wicketType: i == 2 ? WicketType.bowled : null,
        dismissedPlayerId: i == 2 ? 'ta1' : null,
      ).toMap(),
  ];
  return state;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void _noProblem(WidgetTester tester, String where) {
  final problem = tester.takeException();
  expect(problem, isNull, reason: where);
}

/// Opens each tab and scrolls it to its end.
Future<void> _walkTabs(
  WidgetTester tester,
  List<String> tabs,
  String where, {
  Map<String, String> seen = const {},
}) async {
  for (final tab in tabs) {
    final finder = find.descendant(
      of: find.byType(TabBar),
      matching: find.text(tab),
    );
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await _settle(tester);
    _noProblem(tester, '$tab, $where');
    if (seen[tab] case final text?) {
      expect(find.text(text), findsWidgets, reason: '$tab, $where');
    }
    await _scrollDown(tester, find.byType(TabBarView), '$tab, $where');
  }
}

Future<void> _scrollDown(WidgetTester tester, Finder page, String where) async {
  final list = find
      .descendant(
        of: page,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axis == Axis.vertical,
        ),
      )
      .hitTestable();
  if (list.evaluate().isEmpty) return;
  for (var i = 0; i < 4; i++) {
    await tester.drag(list.first, const Offset(0, -600), warnIfMissed: false);
    await _settle(tester);
    _noProblem(tester, '$where, scrolled');
  }
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('live scores are asked for only while they are on screen', (
    tester,
  ) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp();
      await _pump(tester, state, const CricketScreen(), 360, 1);
      server.requests.clear();
      await tester.pump(const Duration(seconds: 10));
      expect(server.count('/api/live'), 1);
      expect(server.count('/api/tickers'), 1);

      // Another page on top: nothing is fetched until it is closed.
      final context = tester.element(find.byType(CricketScreen));
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await _settle(tester);
      server.requests.clear();
      await tester.pump(const Duration(seconds: 30));
      expect(server.requests, isEmpty);

      Navigator.of(context).pop();
      await _settle(tester);
      expect(server.count('/api/live'), 1);
    });
  });

  testWidgets('a match deleted elsewhere is gone when Cricket comes up again', (
    tester,
  ) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp();
      final tab = ValueNotifier(1);
      addTearDown(tab.dispose);
      await _pump(
        tester,
        state,
        // As in the app: the tab stays in memory while another one is open.
        ValueListenableBuilder(
          valueListenable: tab,
          builder: (_, index, _) => IndexedStack(
            index: index,
            children: [
              const Scaffold(body: Text('Home tab')),
              TickerMode(enabled: index == 1, child: const CricketScreen()),
            ],
          ),
        ),
        360,
        1,
      );
      await tester.tap(find.text('Upcoming'));
      await _settle(tester);
      expect(find.text('No upcoming match.'), findsNothing);

      tab.value = 0;
      await _settle(tester);
      final next = (await state.repository.getMatch('m_next'))!;
      state.repository.forgetMatch('m_next');
      tab.value = 1;
      await _settle(tester);
      expect(find.text('No upcoming match.'), findsOneWidget);

      // Also when it happened on a page on top of this one.
      final navigator = Navigator.of(tester.element(find.byType(CricketScreen)));
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await _settle(tester);
      await state.repository.upsertMatch(next);
      navigator.pop();
      await _settle(tester);
      expect(find.text('No upcoming match.'), findsNothing);

      // And what somebody else did: pulling down asks the server.
      state.repository.forgetMatch('m_next');
      server.requests.clear();
      await tester.drag(find.text('Go Live'), const Offset(0, 400));
      await _settle(tester);
      expect(server.count('/api/state'), 1);
      expect(find.text('No upcoming match.'), findsNothing);
    });
  });

  testWidgets('an over names everyone who faced a ball of it', (tester) async {
    final server = _server();
    server.routes['/api/state'] = _overWithWicket();
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(
        tester,
        state,
        const MatchCenterScreen(matchId: 'm_live'),
        800,
        1,
      );
      await tester.tap(
        find.descendant(of: find.byType(TabBar), matching: find.text('Overs')),
      );
      await _settle(tester);
      expect(find.text('Farhan to Aditya, Suresh'), findsOneWidget);
      _noProblem(tester, 'overs');
    });
  });

  testWidgets('coming back to the tournaments keeps the list on screen', (
    tester,
  ) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp();
      await _pump(tester, state, const CricketScreen(), 360, 1);
      await tester.tap(find.text('Tournaments'));
      await _settle(tester);
      await tester.tap(find.textContaining('MAHARASHTRA').first);
      await _settle(tester);
      expect(find.byType(TournamentDetailScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(TournamentDetailScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('MAHARASHTRA'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(CricketScreen),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      await _settle(tester);
    });
  });

  for (final width in [320.0, 360.0, 412.0]) {
    for (final scale in [1.0, 1.3]) {
      final where = '${width.toInt()} px, text x$scale';

      testWidgets('Your cricket fits at $where', (tester) async {
        await _server().run(() async {
          final state = await startApp(signedIn: true);
          await _pump(tester, state, const CricketScreen(), width, scale);
          _noProblem(tester, 'Matches live, $where');
          // Really filled, not an empty screen that fits by itself.
          expect(find.text('LIVE NOW'), findsOneWidget);
          for (final chip in ['Upcoming', 'Past']) {
            await tester.ensureVisible(find.text(chip));
            await tester.tap(find.text(chip));
            await _settle(tester);
            _noProblem(tester, 'Matches $chip, $where');
          }
          await _walkTabs(tester, [
            'Matches',
            'Tournaments',
            'Teams',
            'Stats',
            'Highlights',
          ], where, seen: {
            'Tournaments': 'Go live',
            'Teams': longTeamA,
            'Stats': 'Players tracked',
            'Highlights': 'SIX',
          });
        });
      });

      testWidgets('match, scoring and highlight pages fit at $where', (
        tester,
      ) async {
        await _server().run(() async {
          final state = await startApp(signedIn: true);
          Future<void> page(Widget home, String seen) async {
            await _pump(tester, state, home, width, scale);
            _noProblem(tester, '${home.runtimeType}, $where');
            expect(find.textContaining(seen), findsWidgets, reason: '$home');
            await _scrollDown(tester, find.byType(Scaffold), '$home, $where');
            await tester.pumpWidget(const SizedBox());
          }

          await page(const MatchCenterScreen(matchId: 'm_live'), longTeamA);
          await page(
            const MatchHighlightsScreen(
              matchId: 'm_live',
              title: '$longTeamA vs $longTeamB',
            ),
            'Clips moved by −125 s',
          );
          final highlight = Highlight.fromJson(
            Map<String, dynamic>.from(sampleHighlight('h0')),
          );
          Widget player(
            String id,
            int? start,
            int? end,
            VoidCallback onEnded,
          ) => const ColoredBox(color: Colors.black);
          for (final editing in [false, true]) {
            await page(
              HighlightScreen(
                key: ValueKey(editing),
                matchId: 'm_live',
                highlight: highlight,
                editing: editing,
                player: player,
              ),
              editing ? 'Start here' : 'WhatsApp',
            );
          }
          await page(
            HighlightScreen(
              matchId: 'm_live',
              highlight: Highlight.fromJson(
                Map<String, dynamic>.from(
                  sampleHighlight('h8', start: null, video: false),
                ),
              ),
              editing: false,
              player: player,
            ),
            'No video yet',
          );

          await _pump(
            tester,
            state,
            const ScoringScreen(matchId: 'm_live'),
            width,
            scale,
          );
          _noProblem(tester, 'scoring, $where');
          await tester.tap(find.text('Scoring Shortcuts'));
          await _settle(tester);
          _noProblem(tester, 'scoring shortcuts, $where');
          await tester.ensureVisible(
            find.byKey(const Key('shortcut-highlight')),
          );
          await tester.tap(find.byKey(const Key('shortcut-highlight')));
          await _settle(tester);
          expect(find.text('Starts at'), findsOneWidget);
          expect(find.text('Ends at'), findsOneWidget);
          _noProblem(tester, 'marking, $where');
          await tester.pumpWidget(const SizedBox());
        });
      });

      testWidgets('the tournament page fits at $where', (tester) async {
        await _server().run(() async {
          final state = await startApp(signedIn: true);
          await _pump(
            tester,
            state,
            TournamentDetailScreen(
              tournament: Tournament.fromJson(
                Map<String, dynamic>.from(_tournament(1, mine: true)),
              ),
            ),
            width,
            scale,
          );
          _noProblem(tester, 'header, $where');
          await _walkTabs(tester, [
            'Matches',
            'Leaderboard',
            'Points Table',
            'Teams',
            'Stats',
            'Highlights',
            'Sponsors',
            'Heroes',
            'Profile',
            'Announcements',
            'Members',
            'Registrations',
          ], where, seen: {
            'Teams': longTeamA,
            'Highlights': 'SIX',
            'Members': 'Invitations',
            'Registrations': longTeamA,
          });
        });
      });
    }
  }
}
