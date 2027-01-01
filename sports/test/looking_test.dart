import 'package:actiscore/data/looking_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/city_picker_screen.dart';
import 'package:actiscore/ui/looking_card.dart';
import 'package:actiscore/ui/looking_form.dart';
import 'package:actiscore/ui/looking_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers/fake_server.dart';

const _api = '/api/v1';
const _name = 'Venkatanarasimharajuvaripeta Lakshminarayan';

Map<String, Object?> _post(
  String id, {
  String tag = 'players',
  String author = 'Ravi',
  String userId = 'u9',
  String contact = 'message',
  String city = 'Mumbai',
  Map<String, Object?> details = const {
    'team': 'Prodigies',
    'role': 'bowler',
    'style': 'Left-arm spin',
    'ball': 'leather',
    'ground': 'open',
    'date': '2027-01-20',
    'time': '07:00',
  },
  String body = '• Bowler\nBring your own kit.',
}) => {
  'id': id,
  'kind': 'looking',
  'tag': tag,
  'author': author,
  'userId': userId,
  'title': 'What an older app shows',
  'body': body,
  'details': details,
  'city': city,
  'contact': contact,
  'createdAt': DateTime.now()
      .subtract(const Duration(hours: 2, minutes: 5))
      .millisecondsSinceEpoch,
};

Map<String, Object?> _page(List<Object?> items, {int? next}) => {
  'items': items,
  'nextOffset': next,
};

Map<String, Object?> get _chat => {
  'id': 'c1',
  'status': 'pending',
  'role': 'requester',
  'tournament': {'id': null, 'name': 'Looking for a player'},
  'about': 'post:p1',
  'other': {'id': 'u9', 'name': 'Ravi', 'avatarUrl': ''},
  'canSend': false,
  'lastMessage': 'Hey',
  'lastMessageAt': 1798600000000,
};

FakeServer _server([Map<String, Object?> more = const {}]) => FakeServer({
  '/api/health': {'ok': true},
  '/api/state': sampleState('Demo Cup'),
  '/api/live': <Object?>[],
  '$_api/me/unread': {'messages': 3, 'requests': 0, 'notifications': 0},
  '$_api/posts': _page([_post('p1')]),
  ...more,
});

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _pump(
  WidgetTester tester,
  AppState state,
  Widget home, {
  double width = 390,
  double height = 800,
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

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

Finder _words(String text) => find.textContaining(text, findRichText: true);

void main() {
  setUpAll(loadAppFonts);

  test('every kind reads as a sentence', () {
    String say(String tag, [Map<String, Object?> details = const {'x': 1}]) =>
        LookingPost.fromJson(_post('p', tag: tag, details: details)).sentence;
    expect(
      say('players', {'team': 'Prodigies', 'role': 'all_rounder'}),
      "Ravi's team (Prodigies) is looking for an **All-rounder** to join them.",
    );
    expect(
      say('players', {'role': 'bowler', 'style': 'Left-arm spin'}),
      "Ravi's team is looking for a **Bowler (Left-arm spin)** to join them.",
    );
    expect(
      say('team', {'role': 'batter'}),
      'Ravi is looking for a **team** to join as a Batter.',
    );
    expect(
      say('match', {'team': 'Prodigies'}),
      "Ravi's team (Prodigies) is looking for an opponent to play a **match**.",
    );
    expect(
      say('umpire', {'purpose': 'tournament'}),
      'Ravi is looking for an **umpire** for a tournament.',
    );
    expect(say('streamer'), 'Ravi is looking for a **live streamer**.');
    expect(say('ground', {'purpose': 'match'}), contains('**ground** for a match'));
    expect(say('tournament'), contains('a **tournament** to play'));
    expect(say('tournament_teams'), contains('**teams for a tournament**'));
    expect(say('players', {}), 'What an older app shows');
  });

  test('the facts go to older apps in the text, the note stays apart', () {
    final post = LookingPost.fromJson(_post('p'));
    expect(post.facts, [
      'Wed, 20 Jan 2027 | 7:00 AM',
      'Bowler (Left-arm spin)',
      'Open ground',
    ]);
    expect(post.note, 'Bring your own kit.');
    final body = LookingPost.bodyOf(post, ' Bring water. ');
    expect(body, startsWith('• Wed, 20 Jan 2027'));
    expect(body, endsWith('• Mumbai\nBring water.'));
    expect(
      LookingDetails.fromJson(post.details!.toJson()).toJson(),
      _post('p')['details'],
    );
  });

  test('how long ago', () {
    final now = DateTime(2027, 1, 10, 12);
    String age(Duration past) => lookingAge(now.subtract(past), now: now);
    expect(age(const Duration(seconds: 20)), 'Just now');
    expect(age(const Duration(minutes: 1)), '1 minute ago');
    expect(age(const Duration(hours: 2)), '2 hours ago');
    expect(age(const Duration(days: 3)), '3 days ago');
    expect(age(const Duration(seconds: -40)), 'Just now');
  });

  testWidgets('a chosen kind comes first and asks the server', (tester) async {
    final asked = <Map<String, List<String>>>[];
    final server = _server({
      '$_api/posts': (http.Request request) {
        asked.add(request.url.queryParametersAll);
        return request.url.queryParameters['tag'] == 'umpire'
            ? _page([_post('p2', tag: 'umpire', author: 'Asha')])
            : _page([_post('p1')]);
      },
    });
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), const LookingScreen());
      expect(_words("Ravi's team (Prodigies)"), findsOneWidget);
      expect(find.text('2 hours ago · Mumbai'), findsOneWidget);
      expect(asked.single['tag'], isNull);

      double at(String label) => tester.getTopLeft(find.text(label)).dx;
      expect(at('Match'), lessThan(at('Umpire')));
      final far = at('Umpire');
      await tester.ensureVisible(find.text('Umpire'));
      await tester.pump();
      await tester.tap(find.text('Umpire'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // On its way: neither at its old place nor at the new one.
      expect(at('Umpire'), lessThan(far));
      await _settle(tester);
      expect(at('Umpire'), lessThan(at('Match')));
      expect(find.text('Filters (1)'), findsOneWidget);
      expect(asked.last['tag'], ['umpire']);
      expect(_words('Asha is looking for an umpire'), findsOneWidget);
      expect(_words("Ravi's team"), findsNothing);

      await _tap(tester, find.text('Umpire'));
      expect(find.text('Filters'), findsOneWidget);
      expect(at('Match'), lessThan(at('Umpire')));
      expect(_words("Ravi's team"), findsOneWidget);
    });
  });

  testWidgets('a message needs the notice, then opens the chat', (tester) async {
    final server = _server({
      '$_api/posts/p1': {'post': _post('p1'), 'conversationId': null},
      'POST $_api/posts/p1/messages': {'conversation': _chat},
      '$_api/conversations/c1': {
        'conversation': _chat,
        'messages': <Object?>[],
        'hasOlder': false,
      },
      'POST $_api/conversations/c1/read': {'ok': true},
    });
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), const LookingScreen());
      await _tap(tester, find.text('Message'));
      expect(find.text('Important notice'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(find.text('Send request'), findsNothing);

      await _tap(tester, find.text('Message'));
      await _tap(tester, find.text('I agree'));
      expect(find.text('Message Ravi'), findsOneWidget);
      expect(
        find.text('Hey! I saw your post on ActiScore: looking for a player.'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Send request'));
      expect(server.requests, contains('POST $_api/posts/p1/messages'));
      expect((server.bodies.first! as Map)['text'], startsWith('Hey!'));
      expect(_words('Your message is with Ravi'), findsOneWidget);
    });
  });

  testWidgets('Contact opens WhatsApp with the number of the server', (
    tester,
  ) async {
    final links = <Uri>[];
    final server = _server({
      '$_api/posts': _page([_post('p1', contact: 'whatsapp')]),
      'POST $_api/posts/p1/contact': {'phone': '+910000000001'},
    });
    await server.run(() async {
      await _pump(
        tester,
        await startApp(signedIn: true),
        LookingScreen(
          openLink: (link) async {
            links.add(link);
            return true;
          },
        ),
      );
      expect(find.text('Message'), findsNothing);
      await _tap(tester, find.text('Contact'));
      expect(links, isEmpty);
      await _tap(tester, find.text('I agree'));
      expect(links.single.host, 'wa.me');
      expect(links.single.path, '/910000000001');
      expect(links.single.queryParameters['text'], startsWith('Hey!'));
    });
  });

  testWidgets('a guest reads, and is asked to log in to answer', (tester) async {
    await _server().run(() async {
      await _pump(tester, await startApp(), const LookingScreen());
      expect(_words("Ravi's team"), findsOneWidget);
      await _tap(tester, find.text('Message'));
      expect(find.text('Log in to answer.'), findsOneWidget);
      expect(find.text('Important notice'), findsNothing);
    });
  });

  testWidgets('an older server lists posts but takes no answers', (tester) async {
    final server = _server({
      '$_api/posts': {
        'items': [
          {..._post('p1', details: {}), 'userId': null},
          _post('p2', tag: 'umpire', author: 'Asha', details: {}),
        ],
      },
    });
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), const LookingScreen());
      expect(find.text('What an older app shows'), findsNWidgets(2));
      await _tap(tester, find.text('Message').first);
      expect(_words('next update of the ActiScore server'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await _tap(tester, find.text('Umpire'));
      expect(find.byType(LookingCard), findsOneWidget);
    });
  });

  testWidgets('without the server nothing is made up', (tester) async {
    var down = true;
    final server = _server({
      '$_api/posts': (http.Request _) => down
          ? FakeServer.error(500, 'INTERNAL', 'Something went wrong.')
          : _page([_post('p1')]),
    });
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true), const LookingScreen());
      expect(find.text('Could not load the posts'), findsOneWidget);
      expect(find.byType(LookingCard), findsNothing);
      down = false;
      await _tap(tester, find.text('Retry'));
      expect(find.byType(LookingCard), findsOneWidget);
    });
  });

  testWidgets('the details of a post, and deleting an own one', (tester) async {
    late AppState state;
    final server = _server({
      '$_api/posts': (http.Request _) =>
          _page([_post('p1', userId: state.userId)]),
      'DELETE $_api/posts/p1': {'ok': true},
    });
    await server.run(() async {
      state = await startApp(signedIn: true);
      await _pump(tester, state, const LookingScreen());
      expect(find.text('Your post'), findsOneWidget);
      expect(find.text('Message'), findsNothing);
      await _tap(tester, find.byType(LookingCard));
      for (final text in [
        'Looking for a player',
        'Playing role',
        'Bowler',
        'Left-arm spin',
        'Bring your own kit.',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Report this post'), findsNothing);
      await _tap(tester, find.text('Delete this post'));
      await _tap(tester, find.text('Delete'));
      expect(server.requests, contains('DELETE $_api/posts/p1'));
      expect(find.byType(LookingCard), findsNothing);
    });
  });

  testWidgets('a new post says what is missing and sends its fields', (
    tester,
  ) async {
    final server = _server({
      'POST $_api/posts': {'post': _post('p3')},
    });
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, const LookingScreen(), height: 900);
      await _tap(tester, find.byTooltip('New post'));
      expect(find.text('What are you looking for?'), findsOneWidget);
      await _tap(tester, find.text('Player').last);
      expect(find.byType(LookingForm), findsOneWidget);

      await _tap(tester, find.text('Post'));
      expect(find.text('Choose the playing role'), findsOneWidget);
      // The words at the top go away.
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Prodigies');
      await _settle(tester);
      await _tap(tester, find.text('Bowler'));
      await _tap(tester, find.text('Leather'));
      await _tap(tester, find.text('Post'));
      expect(find.text('Choose the city'), findsOneWidget);

      await _tap(tester, find.text('City *'));
      expect(find.byType(CityPickerScreen), findsOneWidget);
      await _tap(tester, find.text('Mumbai').hitTestable().first);
      await tester.pump(const Duration(seconds: 4));
      await _tap(tester, find.text('Post'));
      final sent = server.bodies.last! as Map;
      expect(sent['tag'], 'players');
      expect(sent['contact'], 'message');
      expect(sent['city'], 'Mumbai');
      expect(sent['details'], {
        'team': 'Prodigies',
        'ball': 'leather',
        'role': 'bowler',
      });
      expect(sent['title'], contains('is looking for a Bowler'));
      expect(sent['title'], isNot(contains('*')));
      expect(find.text('Your post is online'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('fits', () {
    final full = _post(
      'p1',
      tag: 'tournament_teams',
      author: _name,
      city: 'Chhatrapati Sambhajinagar',
      contact: 'whatsapp',
      details: {
        'tournamentName': 'Shri Chhatrapati Shivaji Maharaj Cup, season three',
        'tournamentId': 't1',
        'groundName': 'Jawaharlal Nehru International Cricket Stadium',
        'prize': 'Trophies for the winner and the runner-up',
        'ball': 'tennis',
        'ground': 'box',
        'days': 'weekends',
        'format': 'league_knockout',
        'timings': 'day_night',
        'totalTeams': 128,
        'neededTeams': 112,
        'date': '2027-01-20',
        'time': '18:30',
      },
    );
    for (final (width, scale) in [(320.0, 1.3), (360.0, 1.0), (850.0, 1.0)]) {
      testWidgets('${width.toInt()} px, text x$scale', (tester) async {
        await _server({
          '$_api/posts': _page([full, _post('p2')], next: 20),
        }).run(() async {
          final state = await startApp(signedIn: true);
          final height = width > 800 ? 390.0 : 640.0;
          Future<void> show(Widget page) => _pump(
            tester,
            state,
            page,
            width: width,
            height: height,
            scale: scale,
          );
          await show(const LookingScreen());
          await _tap(tester, find.byType(LookingCard).first);
          expect(find.text('Upcoming tournament'), findsOneWidget);
          await show(const LookingScreen(askFirst: true));
          expect(find.text('What are you looking for?'), findsOneWidget);
          for (final kind in LookingKind.values) {
            await show(LookingForm(kind: kind));
            await tester.drag(find.byType(ListView), const Offset(0, -3000));
            await _settle(tester);
            expect(find.byType(LookingCard), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      });
    }
  });
}
