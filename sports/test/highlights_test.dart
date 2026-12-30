import 'dart:convert';

import 'package:actiscore/data/highlight_api.dart';
import 'package:actiscore/data/match_api.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/scoring_lock.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/highlight_screen.dart';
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
  setUp(ScoringLock.clear);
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
      expect(find.text('Asha'), findsWidgets);
      expect(find.text('12:34'), findsWidgets);
      expect(find.text('Add highlights'), findsNothing, reason: 'signed out');
      expect(asked, [<String, String>{}]);
      expect(server.count('/api/v1/highlights/filters'), 0, reason: 'only when a filter is opened');

      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -1200));
        await _settle(tester);
      }
      expect(asked.last, {'cursor': 'next'});
      expect(asked, hasLength(2));
      expect(find.text('Bina'), findsWidgets);

      await tester.tap(find.text('Team'));
      await _settle(tester);
      await tester.tap(find.text('Eagles'));
      await _settle(tester);
      expect(asked.last, {'team': 'tb'});
      expect(find.text('Nothing is marked for this choice yet.'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.clear).hitTestable());
      await _settle(tester);
      expect(asked.last, isEmpty);
      expect(find.text('Asha'), findsWidgets);
    });
  });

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
          player: (_, start, end) {
            clips.add((start, end));
            return const SizedBox();
          },
        ),
      );
      expect(clips.last, (754, 774));
      expect(find.text('More from this match'), findsOneWidget);
      expect(find.text('Bina'), findsOneWidget);

      await tester.tap(find.byTooltip('Change'));
      await _settle(tester);
      expect(clips.last, (754, null), reason: 'no stop while searching');
      await tester.tap(find.text('−5 s'));
      await tester.tap(find.text('30 s'));
      await _settle(tester);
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
      await tester.tap(find.widgetWithText(InkWell, '6'));
      await _settle(tester);
      server.requests.clear();
      server.bodies.clear();

      await tester.tap(find.text('Mark highlight'));
      await _settle(tester);
      final six = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Six'));
      expect(six.selected, isTrue, reason: 'filled in from the ball');
      await tester.tap(find.text('Mark highlight').last);
      await _settle(tester);
      expect(find.text('Marked. Add the YouTube link to show it.'), findsOneWidget);
      final sent = server.bodies.whereType<Map>().singleWhere((b) => b.containsKey('event'));
      final events = await state.repository.getEvents('m_live_i1');
      expect(sent['event'], 'six');
      expect(sent['ballRef'], events.last.id);
      expect(sent['playerId'], events.last.batterId);
      expect(sent['agoSeconds'], isA<int>());

      await tester.tap(find.byTooltip('Undo last ball'));
      await _settle(tester);
      expect(server.requests, contains('DELETE /api/v1/highlights/h9'));
      expect(jsonEncode(server.requests), isNot(contains('error')));
      MatchApi.stopRetrying();
      await tester.pumpWidget(const SizedBox());
    });
  });
}
