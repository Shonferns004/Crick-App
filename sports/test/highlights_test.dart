import 'dart:convert';

import 'package:actiscore/data/highlight_api.dart';
import 'package:actiscore/data/match_api.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/saved_highlights.dart';
import 'package:actiscore/data/scoring_lock.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/clip_times.dart';
import 'package:actiscore/ui/highlight_screen.dart';
import 'package:actiscore/ui/highlight_widgets.dart';
import 'package:actiscore/ui/mark_highlight_sheet.dart';
import 'package:actiscore/ui/match_highlights_screen.dart';
import 'package:actiscore/ui/scoring_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/your_highlights_tab.dart';
import 'package:actiscore/ui/youtube_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers/fake_server.dart';

BallEvent _ball({
  int runs = 0,
  ExtraType extra = ExtraType.none,
  WicketType? wicket,
}) => BallEvent(
  id: 'b1',
  inningsId: 'i1',
  seq: 1,
  batterId: 'bat',
  nonStrikerId: 'non',
  bowlerId: 'bowl',
  runsBat: runs,
  extraType: extra,
  isWicket: wicket != null,
  wicketType: wicket,
  dismissedPlayerId: wicket == null ? null : 'bat',
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester, AppState state, Widget home) async {
  await tester.binding.setSurfaceSize(const Size(430, 1500));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.build(), home: home),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    ScoringLock.clear();
    SavedHighlights.ids.value = const [];
  });
  tearDown(MatchApi.stopRetrying);

  test('the last ball says what the highlight is', () {
    ({HighlightEvent event, String playerId})? guess(BallEvent ball, int runs) =>
        suggestHighlight(ball, batterRuns: runs);
    expect(guess(_ball(runs: 6), 12), (event: HighlightEvent.six, playerId: 'bat'));
    expect(guess(_ball(runs: 4), 12), (event: HighlightEvent.four, playerId: 'bat'));
    expect(guess(_ball(runs: 4), 51), (event: HighlightEvent.milestone, playerId: 'bat'));
    expect(guess(_ball(runs: 6), 100), (event: HighlightEvent.milestone, playerId: 'bat'));
    expect(guess(_ball(runs: 1), 13), isNull);
    // Four byes are not the batter's four.
    expect(guess(_ball(runs: 4, extra: ExtraType.bye), 12), isNull);
    expect(guess(_ball(wicket: WicketType.bowled), 12), (event: HighlightEvent.wicket, playerId: 'bowl'));
    expect(guess(_ball(wicket: WicketType.caught), 12), (event: HighlightEvent.caught, playerId: 'bowl'));
    expect(guess(_ball(wicket: WicketType.runOut), 12), (event: HighlightEvent.wicket, playerId: 'bat'));
    expect(guess(_ball(wicket: WicketType.retiredHurt), 12), isNull);
  });

  test('times in a video are written and read', () {
    expect([0, 75, 3849].map(clipTime), ['0:00', '1:15', '1:04:09']);
    expect(['75', '1:15', ' 1:04:09 '].map(parseClipTime), [75, 75, 3849]);
    expect(['', 'x', '1:75', '1:2:3:4', '-5', '99999'].map(parseClipTime), everyElement(isNull));
  });

  test('the player gets only the clip', () {
    expect(youtubePlayerPage('aaaaaaaaaaa', start: 754, end: 774), contains('start: 754, end: 774,'));
    expect(youtubePlayerPage('aaaaaaaaaaa'), isNot(contains('start:')));
  });

  testWidgets('the tab filters, loads more and says when it is empty', (
    tester,
  ) async {
    final asked = <Map<String, String>>[];
    final server = FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Cup'),
      '/api/v1/highlights/filters': {
        'teams': [
          {'id': 'ta', 'name': 'Lions', 'count': 3},
          {'id': 'tb', 'name': 'Eagles', 'count': 1},
        ],
      },
      '/api/v1/highlights': (http.Request request) {
        final query = request.url.queryParameters;
        asked.add(query);
        if (query['team'] == 'tb') return {'items': [], 'nextCursor': null};
        final first = query['cursor'] == null;
        return {
          'items': [
            for (var i = 0; i < 20; i++)
              sampleHighlight(first ? 'a$i' : 'b$i', player: first ? 'Asha' : 'Bina'),
          ],
          'nextCursor': first ? 'next' : null,
        };
      },
    });
    await server.run(() async {
      final state = await startApp();
      await _pump(tester, state, const Scaffold(body: HighlightsTab()));
      expect(find.text('Asha hits a six'), findsWidgets);
      expect(find.text('0:20'), findsWidgets, reason: 'how long the clip is');
      expect(find.text('Add highlights'), findsNothing, reason: 'signed out');
      expect(asked, [<String, String>{}]);
      expect(server.count('/api/v1/highlights/filters'), 0, reason: 'only when a filter is opened');

      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -1200));
        await _settle(tester);
      }
      expect(asked.last, {'cursor': 'next'});
      expect(asked, hasLength(2));
      expect(find.text('Bina hits a six'), findsWidgets);

      await tester.tap(find.text('Team'));
      await _settle(tester);
      await tester.tap(find.text('Eagles'));
      await _settle(tester);
      expect(asked.last, {'team': 'tb'});
      expect(find.text('Nothing is marked for this choice yet.'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.clear).hitTestable());
      await _settle(tester);
      expect(asked.last, isEmpty);
      expect(find.text('Asha hits a six'), findsWidgets);

      await tester.tap(find.text('Wickets'));
      await _settle(tester);
      expect(asked.last, {'event': 'wicket,catch'});
    });
  });

  testWidgets('saved highlights come back, and only those', (tester) async {
    final asked = <Map<String, String>>[];
    final server = FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Cup'),
      '/api/v1/highlights': (http.Request request) {
        asked.add(request.url.queryParameters);
        return {
          'items': [sampleHighlight('a1', player: 'Asha')],
          'nextCursor': null,
        };
      },
    });
    await server.run(() async {
      final state = await startApp();
      await _pump(tester, state, const Scaffold(body: HighlightsTab()));
      await tester.tap(find.text('Saved'));
      await _settle(tester);
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(asked, hasLength(1), reason: 'nothing to ask for');

      await tester.tap(find.text('All'));
      await _settle(tester);
      await tester.tap(find.byType(SaveHighlightButton));
      await _settle(tester);
      expect(SavedHighlights.ids.value, ['a1']);
      await tester.tap(find.text('Saved'));
      await _settle(tester);
      expect(asked.last, {'ids': 'a1'});
      expect(find.text('Asha hits a six'), findsOneWidget);

      // They are still there after the app was closed.
      SavedHighlights.ids.value = const [];
      await SavedHighlights.load();
      expect(SavedHighlights.has('a1'), isTrue);
    });
  });

  testWidgets('a list plays one after the other', (tester) async {
    Map<String, Object?> clip(String id, String player, int start) =>
        sampleHighlight(id, player: player, start: start);
    final server = FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Cup'),
      '/api/v1/matches/m_live/highlights': {'canEdit': false, 'videos': [], 'items': []},
    });
    final queue = [
      for (final item in [clip('q1', 'Asha', 10), clip('q2', 'Bina', 90)])
        Highlight.fromJson(Map<String, dynamic>.from(item)),
    ];
    final clips = <(int?, int?)>[];
    late VoidCallback ended;
    await server.run(() async {
      final state = await startApp();
      await _pump(
        tester,
        state,
        HighlightScreen(
          matchId: 'm_live',
          highlight: queue.first,
          queue: queue,
          player: (_, start, end, onEnded) {
            clips.add((start, end));
            ended = onEnded;
            return const SizedBox();
          },
        ),
      );
      expect(clips.last, (10, 30));
      ended();
      await _settle(tester);
      expect(clips.last, (90, 110));
      // The last one stays.
      ended();
      await _settle(tester);
      expect(clips.last, (90, 110));

      await tester.tap(find.byTooltip('Previous highlight'));
      await _settle(tester);
      expect(clips.last, (10, 30));
      await tester.tap(find.byType(Switch));
      await _settle(tester);
      ended();
      await _settle(tester);
      expect(clips.last, (10, 30), reason: 'switched off');
    });
  });

  testWidgets('start and end stay in order and within five minutes', (
    tester,
  ) async {
    var start = 60;
    var end = 80;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => ClipTimes(
                start: start,
                end: end,
                from: 0,
                to: 140,
                timeOf: clipTime,
                canType: true,
                onChanged: (a, b) => setState(() {
                  start = a;
                  end = b;
                }),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String text, {required bool first}) async {
      final found = find.text(text);
      await tester.tap(first ? found.first : found.last);
      await tester.pump();
    }

    await tap('−5', first: true);
    await tap('+1', first: false);
    expect((start, end), (55, 81));
    expect(find.text('26 s clip'), findsOneWidget);
    // The end cannot pass the start.
    for (var i = 0; i < 8; i++) {
      await tap('−5', first: false);
    }
    expect(end - start, ClipTimes.shortest);
    expect(start, 38);

    await tester.tap(find.text(clipTime(end)).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10:00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((start, end), (300, 600), reason: 'at most five minutes');
  });

  for (final width in [320.0, 430.0]) {
    testWidgets('the marking sheet fits ${width.toInt()} px with large text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ball = DateTime.fromMillisecondsSinceEpoch(1000000 + 754 * 1000);
      MarkedMoment? marked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.4)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => marked = await showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => MarkHighlightSheet(
                  event: HighlightEvent.six,
                  player: (id: 'p1', name: longTeamA),
                  where: 'Over 4.3 · $longTeamA 145/2',
                  scoredAt: ball,
                  loadPlayers: () async => const [],
                  loadMatch: () async => (
                    canEdit: true,
                    videos: const [
                      HighlightVideo(
                        id: 'v1',
                        youtubeId: 'aaaaaaaaaaa',
                        startedAt: 1000000,
                      ),
                    ],
                    items: const <Highlight>[],
                    serverAhead: 0,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The real time in the video: 12 seconds before the ball to 8 after it.
      expect(find.text('12:22'), findsWidgets);
      expect(find.text('12:42'), findsWidgets);
      await tester.ensureVisible(find.text('+5').last);
      await tester.tap(find.text('+5').last);
      await tester.pump();
      await tester.tap(find.text('Mark highlight'));
      await tester.pumpAndSettle();
      expect(marked?.leadSeconds, 12);
      expect(marked?.clipSeconds, 25);
    });
  }

  testWidgets('a scorer puts the time right while watching', (tester) async {
    final server = FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Cup'),
      '/api/v1/matches/m_live/highlights': {
        'canEdit': true,
        'videos': [],
        'items': [
          sampleHighlight('h1', automatic: true),
          sampleHighlight('h2', player: 'Bina'),
        ],
      },
      'PATCH /api/v1/highlights/h1': {'highlight': sampleHighlight('h1')},
    });
    final clips = <(int?, int?)>[];
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(
        tester,
        state,
        HighlightScreen(
          matchId: 'm_live',
          highlight: Highlight.fromJson(
            Map<String, dynamic>.from(sampleHighlight('h1', automatic: true)),
          ),
          player: (_, start, end, _) {
            clips.add((start, end));
            return const SizedBox();
          },
        ),
      );
      expect(clips.last, (754, 774));
      expect(find.text('Up next'), findsOneWidget);
      expect(find.text('Bina hits a six'), findsOneWidget);

      await tester.tap(find.byTooltip('Change'));
      await _settle(tester);
      expect(clips.last, (754, null), reason: 'no stop while searching');
      // The start five seconds earlier, the end five seconds later.
      await tester.tap(find.text('−5').first);
      await _settle(tester);
      await tester.tap(find.text('+5').last);
      await _settle(tester);
      await tester.ensureVisible(find.text('Save highlight'));
      await tester.tap(find.text('Save highlight'));
      await _settle(tester);
      expect(server.requests, contains('PATCH /api/v1/highlights/h1'));
      expect(server.bodies.last, {
        'event': 'six',
        'playerId': 'ta1',
        'startSeconds': 749,
        'endSeconds': 779,
        // Its time was automatic, so the other balls follow.
        'applyToVideo': true,
      });
    });
  });

  testWidgets('somebody else only watches', (tester) async {
    final server = FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Cup'),
      '/api/v1/matches/m_live/highlights': {'canEdit': false, 'videos': [], 'items': []},
    });
    await server.run(() async {
      final state = await startApp();
      await _pump(
        tester,
        state,
        const MatchHighlightsScreen(matchId: 'm_live', title: 'A vs B'),
      );
      expect(find.text('Add the YouTube link'), findsNothing);
      expect(find.text('No highlights yet'), findsOneWidget);
    });
  });

  testWidgets('the organiser adds the YouTube link', (tester) async {
    final server = FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Cup'),
      '/api/v1/matches/m_live/highlights': {
        'canEdit': true,
        'videos': [],
        'items': [sampleHighlight('h1', video: false, start: null)],
      },
      'POST /api/v1/matches/m_live/videos': {'video': {}},
    });
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(
        tester,
        state,
        const MatchHighlightsScreen(matchId: 'm_live', title: 'A vs B'),
      );
      expect(find.text('Waiting for the YouTube link'), findsOneWidget);
      await tester.tap(find.text('Add the YouTube link'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'not a link');
      await tester.tap(find.text('Add video'));
      await _settle(tester);
      expect(server.bodies, isEmpty);
      await tester.enterText(find.byType(TextField), 'https://youtu.be/aaaaaaaaaaa?si=x');
      await tester.tap(find.text('Recorded video'));
      await _settle(tester);
      await tester.tap(find.text('Add video'));
      await _settle(tester);
      expect(server.bodies.single, {
        'url': 'https://www.youtube.com/watch?v=aaaaaaaaaaa',
        'kind': 'recorded',
      });
    });
  });

  testWidgets('a six is marked while scoring, and undo takes it back', (
    tester,
  ) async {
    final server = FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Cup'),
      'POST /api/v1/matches/m_live/lease': {'lease': {'epoch': 1}},
      'POST /api/v1/matches/m_live/highlights': {
        'highlight': sampleHighlight('h9', start: null, video: false),
      },
      'DELETE /api/v1/highlights/h9': {'ok': true},
    });
    await server.run(() async {
      final state = await startApp(signedIn: true);
      // One over and two wickets of the sample are down; go on from there.
      await _pump(tester, state, const ScoringScreen(matchId: 'm_live'));
      await tester.tap(find.byKey(const Key('pad-six')));
      await _settle(tester);
      expect(find.text('Select Shot Area'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await _settle(tester);
      server.requests.clear();
      server.bodies.clear();

      await tester.tap(find.text('Scoring Shortcuts'));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('shortcut-highlight')));
      await _settle(tester);
      final sheet = tester.widget<HighlightWhat>(find.byType(HighlightWhat));
      expect(sheet.event, HighlightEvent.six, reason: 'filled in from the ball');
      expect(find.text('Starts at'), findsOneWidget);
      expect(find.text('Ends at'), findsOneWidget);
      await tester.tap(find.text('Mark highlight').last);
      await _settle(tester);
      expect(find.text('Marked. Add the YouTube link to show it.'), findsOneWidget);
      final sent = server.bodies.whereType<Map>().singleWhere((b) => b.containsKey('event'));
      final events = await state.repository.getEvents('m_live_i1');
      expect(sent['event'], 'six');
      expect(sent['ballRef'], events.last.id);
      expect(sent['playerId'], events.last.batterId);
      expect(sent['agoSeconds'], isA<int>());
      expect(sent['leadSeconds'], 12);
      expect(sent['clipSeconds'], 20);

      await tester.tap(find.byKey(const Key('pad-undo')));
      await _settle(tester);
      await tester.tap(find.text('Yes'));
      await _settle(tester);
      expect(server.requests, contains('DELETE /api/v1/highlights/h9'));
      expect(jsonEncode(server.requests), isNot(contains('error')));
      MatchApi.stopRetrying();
      await tester.pumpWidget(const SizedBox());
    });
  });
}
