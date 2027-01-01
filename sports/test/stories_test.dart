import 'dart:io';

import 'package:actiscore/data/stories_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/add_story.dart';
import 'package:actiscore/ui/home_screen.dart';
import 'package:actiscore/ui/stories_row.dart';
import 'package:actiscore/ui/story_cards.dart';
import 'package:actiscore/ui/story_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_server.dart';
import 'helpers/photo_server.dart';
import 'helpers/story_data.dart';

const _api = '/api/v1';
const _kabir = 'Kabir Deshpande';

FakeServer _server(Object? stories, [Map<String, Object?> more = const {}]) =>
    FakeServer({
      '/api/health': {'ok': true},
      '/api/state': sampleState('Demo Cup'),
      '/api/live': <Object?>[],
      '$_api/me/unread': {'messages': 0, 'requests': 0, 'notifications': 0},
      '$_api/stories': ?stories,
      '$_api/me/innings': {'year': 2026, 'matches': 24, 'cards': yearCards},
      for (final id in ['s0', 's1', 's2', 's3', 's4']) ...{
        'POST $_api/stories/$id/seen': {'ok': true},
        'PUT $_api/stories/$id/like': {'liked': true},
        'DELETE $_api/stories/$id': {'ok': true},
      },
      ...more,
    });

Future<void> _settle(WidgetTester tester, [int times = 6]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(
  WidgetTester tester,
  AppState state,
  Widget home, {
  Size size = const Size(390, 800),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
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
  await _settle(tester, 12);
}

Widget get _row => const Scaffold(
  body: SafeArea(child: Column(children: [StoriesRow()])),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _settle(tester);
}

/// Taps the picture of the open story, on its right or its left side.
Future<void> _page(WidgetTester tester, {bool back = false}) async {
  final size = tester.view.physicalSize;
  await tester.tapAt(Offset(size.width * (back ? 0.15 : 0.8), size.height / 2));
  await _settle(tester);
}

/// The bars on top, each from 0 to 1.
List<double> _bars(WidgetTester tester) => [
  for (final bar in tester.widgetList<LinearProgressIndicator>(
    find.byType(LinearProgressIndicator),
  ))
    bar.value!,
];

void main() {
  setUpAll(loadAppFonts);

  group('words of a card', () {
    YearWords say(String type, {bool me = false, Map<String, Object?>? facts}) {
      final card = yearCards.firstWhere((c) => c['type'] == type);
      return YearWords.of(
        YearCard.list([
          {...card, ...?facts},
        ]).single,
        me: me,
        who: 'Kabir',
      );
    }

    test('say who it is about', () {
      expect(say('batting').lead, 'Kabir made');
      expect(say('batting', me: true).lead, 'You made');
      expect(
        say('batting', me: true).note,
        'Your team won 63% of the matches in which you made 30 or more.',
      );
      expect(say('batting').boxes.last, ('87*', 'Highest'));
      expect(say('ground', me: true).note, 'Is it your favourite ground?');
      expect(say('people').facts, hasLength(3));
    });

    test('fit one and none as well', () {
      expect(
        say('batting', facts: {'runs': 1, 'innings': 1, 'wins': null}).after,
        'run in 1 innings',
      );
      expect(say('batting', facts: {'wins': null}).note, '');
      final none = say('bowling', facts: {'wickets': 0, 'balls': 27});
      expect((none.lead, none.number, none.after), (
        'Kabir bowled',
        '4.3',
        'overs',
      ));
      expect(say('bowling', facts: {'economy': null}).boxes.last.$1, '-');
      expect(
        say('people', facts: {'partner': null, 'wicketsOf': null}).facts,
        [('Most runs against', 'Sai Pawar')],
      );
    });

    test('a card this app does not know is left out', () {
      expect(YearCard.list(yearCards), hasLength(5));
      expect(Story.fromJson(yearStory('s', cards: const [])).isEmpty, isTrue);
    });
  });

  testWidgets('the row shows who has something new', (tester) async {
    final server = _server(
      storyPage([
        storyPerson('u2', _kabir, [yearStory('s1')]),
        storyPerson('u3', 'Omkar', [yearStory('s3', seen: true)]),
        storyPerson('u4', 'Empty', [yearStory('s4', cards: const [])]),
      ]),
    );
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), _row);
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Empty'), findsNothing);
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('New story of $_kabir'), findsOneWidget);
      expect(find.bySemanticsLabel('Story of Omkar'), findsOneWidget);
      semantics.dispose();

      // Looked at: the ring says so right away.
      await _tap(tester, find.byKey(const Key('story-u2')));
      expect(find.text('A YEAR IN CRICKET'), findsOneWidget);
      expect(server.requests, contains('POST $_api/stories/s1/seen'));
      await _tap(tester, find.byTooltip('Close'));
      final after = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Story of $_kabir'), findsOneWidget);
      after.dispose();
    });
  });

  testWidgets('guests have no row, and an old server only "You"', (
    tester,
  ) async {
    final server = _server(null);
    await server.run(() async {
      await _pump(tester, await startApp(), _row);
      expect(find.text('You'), findsNothing);
      expect(server.count('$_api/stories'), 0);
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, await startApp(signedIn: true), _row);
      expect(find.text('You'), findsOneWidget);
      expect(find.textContaining('Follow cricketers'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Home shows the row, and asks again when one comes back', (
    tester,
  ) async {
    final server = _server(storyPage([]));
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), const HomeScreen());
      expect(find.text('You'), findsOneWidget);
      expect(find.textContaining('Follow cricketers'), findsOneWidget);
      final before = server.count('$_api/stories');
      await _tap(tester, find.byKey(const Key('story-add')));
      expect(find.text('Add to your story'), findsOneWidget);
      await tester.tapAt(const Offset(200, 20));
      await _settle(tester);
      expect(server.count('$_api/stories'), greaterThan(before));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  testWidgets('pages go on by a tap or by themselves, and then close', (
    tester,
  ) async {
    final server = _server(
      storyPage([
        storyPerson('u2', _kabir, [yearStory('s1')]),
        storyPerson('u3', 'Omkar', [
          yearStory('s3', seen: true),
          yearStory('s4', cards: [yearCards[1]]),
        ]),
      ]),
    );
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), _row);
      await _tap(tester, find.byKey(const Key('story-u2')));
      expect(_bars(tester), hasLength(6));
      await _page(tester);
      expect(find.text('615'), findsOneWidget);
      await _page(tester, back: true);
      expect(find.text('2026'), findsOneWidget);

      await tester.pump(storyPageTime);
      await _settle(tester);
      expect(find.text('615'), findsOneWidget, reason: 'by itself');

      // A finger that rests holds the page.
      final finger = await tester.startGesture(const Offset(300, 400));
      await tester.pump(const Duration(seconds: 1));
      final held = _bars(tester)[1];
      await tester.pump(storyPageTime);
      expect(_bars(tester)[1], held);
      await finger.up();
      await _settle(tester);
      expect(find.text('615'), findsOneWidget);

      for (var i = 0; i < 5; i++) {
        await _page(tester);
      }
      await _settle(tester);
      // The next person, from the first story that was not seen.
      expect(find.text('Omkar'), findsWidgets);
      expect(_bars(tester), hasLength(8));
      expect(_bars(tester).take(6), everyElement(1));
      await _page(tester);
      expect(find.text('31'), findsOneWidget);
      await _page(tester);
      await _settle(tester);
      expect(find.byType(StoryScreen), findsNothing);
      expect(
        server.requests.where((r) => r.endsWith('/seen')).toList(),
        ['POST $_api/stories/s1/seen', 'POST $_api/stories/s4/seen'],
        reason: 'each one once, and what was seen not again',
      );
    });
  });

  testWidgets('a pull down closes it, a short one does not', (tester) async {
    final server = _server(
      storyPage([
        storyPerson('u2', _kabir, [yearStory('s1')]),
      ]),
    );
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), _row);
      await _tap(tester, find.byKey(const Key('story-u2')));
      await tester.timedDragFrom(
        const Offset(200, 400),
        const Offset(0, 60),
        const Duration(milliseconds: 600),
      );
      await _settle(tester);
      expect(find.byType(StoryScreen), findsOneWidget);
      await tester.timedDragFrom(
        const Offset(200, 300),
        const Offset(0, 240),
        const Duration(milliseconds: 500),
      );
      await _settle(tester);
      expect(find.byType(StoryScreen), findsNothing);
    });
  });

  testWidgets('an answer and a like are sent, or the person is told', (
    tester,
  ) async {
    var tries = 0;
    final server = _server(
      storyPage([
        storyPerson('u2', _kabir, [yearStory('s1')]),
      ]),
      {
        'POST $_api/stories/s1/messages': (_) => ++tries == 1
            ? FakeServer.error(
                409,
                'REQUEST_PENDING',
                'Your request is waiting for this person.',
              )
            : {
                'message': {'id': 'm1', 'text': 'Story: Well played'},
              },
        'PUT $_api/stories/s1/like': (_) =>
            FakeServer.error(503, 'DOWN', 'The server is busy.'),
      },
    );
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), _row);
      await _tap(tester, find.byKey(const Key('story-u2')));
      await _tap(tester, find.byTooltip('Like'));
      expect(find.text('The server is busy.'), findsOneWidget);
      expect(find.byTooltip('Like'), findsOneWidget, reason: 'taken back');

      await tester.enterText(find.byType(TextField), 'Well played');
      await _settle(tester, 2);
      final bar = _bars(tester).first;
      await tester.pump(storyPageTime);
      expect(_bars(tester).first, bar, reason: 'it waits while one writes');
      await _tap(tester, find.byTooltip('Send'));
      expect(find.textContaining('is waiting for this person'), findsOneWidget);
      expect(find.text('Well played'), findsOneWidget, reason: 'not lost');
      await _tap(tester, find.byTooltip('Send'));
      expect(find.text('Sent to Kabir'), findsOneWidget);
      expect(find.text('Well played'), findsNothing);
      expect((server.bodies.last! as Map)['text'], 'Well played');
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
    });
  });

  testWidgets('report and unfollow are behind the three dots', (tester) async {
    final server = _server(
      storyPage([
        storyPerson('u2', _kabir, [yearStory('s1')]),
      ]),
      {
        'POST $_api/stories/s1/report': {'ok': true},
        'DELETE /api/users/u2/follow': {'isFollowing': false},
      },
    );
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), _row);
      await _tap(tester, find.byKey(const Key('story-u2')));
      await _tap(tester, find.byTooltip('More'));
      await _tap(tester, find.text('Report'));
      await _tap(tester, find.text('Insulting or hateful'));
      await _tap(tester, find.text('Report'));
      expect(server.bodies.last, {'reason': 'Insulting or hateful'});
      expect(find.textContaining('We will look at it'), findsOneWidget);

      await _tap(tester, find.byTooltip('More'));
      await _tap(tester, find.text('Unfollow'));
      expect(find.textContaining(_kabir, findRichText: true), findsWidgets);
      await _tap(tester, find.text('Unfollow'));
      expect(server.requests, contains('DELETE /api/users/u2/follow'));
      await _settle(tester);
      expect(find.byType(StoryScreen), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await _settle(tester);
    });
  });

  testWidgets('a photo is shown when it is there; one’s own can be deleted', (
    tester,
  ) async {
    final photos = PhotoServer();
    final server = _server(
      storyPage([
        storyPerson(
          'u1',
          'Asha',
          [
            photoStory('s0', more: {'views': 12, 'likes': 1}),
            yearStory('s2', more: {'views': 3, 'likes': 0}),
          ],
          me: true,
        ),
      ]),
    );
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), _row);
      await tester.tapAt(const Offset(40, 34));
      await _settle(tester);
      expect(find.text('Your story'), findsOneWidget);
      expect(find.text('The photo could not be loaded.'), findsOneWidget);
      await tester.pump(storyPageTime);
      expect(_bars(tester).first, 0, reason: 'no time runs without a photo');

      photos.photo = File('assets/balls/leather.webp').readAsBytesSync();
      await tester.tap(find.text('Try again'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await _settle(tester);
      expect(find.text('Match day at the maidan'), findsOneWidget);
      expect(find.text('Seen by 12 · 1 like'), findsOneWidget);
      expect(find.byTooltip('More'), findsNothing);
      expect(find.byType(TextField), findsNothing);

      await _tap(tester, find.byTooltip('Delete'));
      await _tap(tester, find.text('Cancel'));
      expect(server.requests, isNot(contains('DELETE $_api/stories/s0')));
      await _tap(tester, find.byTooltip('Delete'));
      await _tap(tester, find.text('Delete'));
      expect(server.requests, contains('DELETE $_api/stories/s0'));
      expect(find.text('MY YEAR IN CRICKET'), findsOneWidget);
      expect(server.requests.where((r) => r.endsWith('/seen')), isEmpty);

      // Without anything left the page closes.
      await _tap(tester, find.byTooltip('Delete'));
      await _tap(tester, find.text('Delete'));
      expect(server.requests, contains('DELETE $_api/stories/s2'));
      await _settle(tester);
      expect(find.byType(StoryScreen), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
    });
  });

  testWidgets('one’s year is looked at before it is shared', (tester) async {
    final server = _server(storyPage([]), {
      'POST $_api/stories': {'story': yearStory('s0')},
    });
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), _row);
      await _tap(tester, find.byKey(const Key('story-add')));
      await _tap(tester, find.text('My year in cricket'));
      expect(find.text('Only you can see this now'), findsOneWidget);
      for (var i = 0; i < 7; i++) {
        await _page(tester);
      }
      await tester.pump(storyPageTime * 2);
      expect(find.text('You played with'), findsOneWidget, reason: 'it stays');
      expect(server.requests, isNot(contains('POST $_api/stories')));
      await _tap(tester, find.text('Share to my story'));
      expect(server.bodies.last, {'kind': 'innings', 'year': 2026});
      await _settle(tester);
      expect(find.byType(StoryScreen), findsNothing);
      expect(find.text('Your 2026 in cricket is in your story'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
    });
  });

  testWidgets('without matches or with an old server it says why', (
    tester,
  ) async {
    for (final (answer, words) in [
      (
        {'year': 2027, 'matches': 0, 'cards': <Object?>[]} as Object?,
        'no finished match of yours yet',
      ),
      (
        (_) => FakeServer.error(404, 'NOT_FOUND', 'Route not found'),
        'not updated for this yet',
      ),
    ]) {
      final server = _server(storyPage([]), {'$_api/me/innings': answer});
      await server.run(() async {
        await _pump(tester, await startApp(signedIn: true), _row);
        await _tap(tester, find.byKey(const Key('story-add')));
        await _tap(tester, find.text('My year in cricket'));
        expect(
          find.textContaining(words, findRichText: true),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  testWidgets('everything fits a small phone with large text', (tester) async {
    const long = 'Venkatanarasimharajuvaripeta Lakshminarayan';
    final server = _server(
      storyPage([
        storyPerson('u2', long, [
          yearStory(
            's1',
            cards: [
              for (final card in yearCards)
                card['type'] == 'ground'
                    ? {...card, 'name': '$long International Cricket Stadium, Pitch No. 2'}
                    : card,
            ],
          ),
        ]),
      ]),
    );
    await server.run(() async {
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        final state = await startApp(signedIn: true);
        await Appearance.choose(mode: mode);
        const size = Size(320, 568);
        await _pump(tester, state, _row, size: size, scale: 1.6);
        await _tap(tester, find.byKey(const Key('story-u2')));
        for (var i = 0; i < 5; i++) {
          await _page(tester);
          expect(tester.takeException(), isNull, reason: 'card $i');
        }
        await _tap(tester, find.byTooltip('Close'));
        await _tap(tester, find.byKey(const Key('story-add')));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await _pump(
          tester,
          state,
          const StoryPhotoScreen(path: 'assets/match/ground.webp'),
          size: size,
          scale: 1.6,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
      await Appearance.choose(mode: ThemeMode.dark);
    });
  });
}
