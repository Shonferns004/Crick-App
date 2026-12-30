import 'package:actiscore/data/community_api.dart';
import 'package:actiscore/data/phone_contacts.dart';
import 'package:actiscore/data/social_store.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/chat_screen.dart';
import 'package:actiscore/ui/community_forms.dart';
import 'package:actiscore/ui/community_list_screen.dart';
import 'package:actiscore/ui/community_posts_screen.dart';
import 'package:actiscore/ui/community_profile_screen.dart';
import 'package:actiscore/ui/community_screen.dart';
import 'package:actiscore/ui/discover_screen.dart';
import 'package:actiscore/ui/home_shell.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers/fake_server.dart';

const _api = '/api/v1';
const _name = 'Venkatanarasimharajuvaripeta Lakshminarayan';
const _city = 'Chhatrapati Sambhajinagar';
final _long = 'I bring my own tablet and can stay for the whole day. ' * 6;

Map<String, Object?> _person(
  String id, {
  List<String> roles = const ['scorer', 'umpire', 'commentator', 'streamer'],
  int matches = 128,
}) => {
  'id': id,
  'name': _name,
  'username': 'venkat',
  'avatarUrl': '',
  'city': _city,
  'roles': roles,
  'verified': true,
  'days': [1, 6, 7],
  'times': ['morning', 'evening'],
  'experienceYears': 12,
  'rateMatch': 125000,
  'rateDay': 160000,
  'about': _long,
  'matches': {'scorer': matches},
};

Map<String, Object?> _place(String id, {String? status}) => {
  'id': id,
  'kind': 'academy',
  'name': 'Shri Chhatrapati Shivaji Maharaj Cricket Coaching Academy',
  'city': _city,
  'address': 'Near the old bus stand, opposite the municipal swimming pool',
  'phone': '+919999999999',
  'price': 250000,
  'about': _long,
  'owner': {'id': 'u9', 'name': _name},
  'status': ?status,
};

Map<String, Object?> _chat(String about, {String status = 'pending'}) => {
  'id': 'c1',
  'status': status,
  'role': 'requester',
  'tournament': {'id': null, 'name': 'Scorer request'},
  'about': about,
  'other': {'id': 'p0', 'name': 'Ravi', 'avatarUrl': ''},
  'canSend': false,
  'lastMessage': 'Hello',
  'lastMessageAt': 1798600000000,
  'askAgainAt': status == 'rejected' ? 1 : null,
};

Map<String, Object?> _cricketer(String id) => {
  'id': id,
  'name': _name,
  'username': 'venkatanarasimharajuvaripeta',
  'city': _city,
  'role': 'All-rounder',
  'teamName': longTeamA,
  'followerCount': 1284,
  'mutualCount': 12,
  'similarity': 87,
  'similarityReliable': true,
  'reason': 'In your contacts',
};

FakeServer _server({bool listed = false}) => FakeServer({
  '/api/health': {'ok': true},
  '/api/state': sampleState('Demo Cup'),
  '/api/live': <Object?>[],
  '$_api/me/unread': {'messages': 128, 'requests': 0, 'notifications': 0},
  '$_api/community/people': (http.Request request) {
    final query = request.url.queryParameters;
    if (request.url.queryParametersAll['city']?.join() == 'Pune' || query['q'] == 'nobody') {
      return {'items': <Object?>[], 'nextOffset': null};
    }
    final from = int.parse(query['offset']!);
    return {
      'items': [
        for (var i = from; i < from + 20; i++) _person('p$i', matches: i),
      ],
      'nextOffset': from == 0 ? 20 : null,
    };
  },
  '$_api/community/people/p0': {'person': _person('p0'), 'conversationId': null},
  'POST $_api/community/people/p0/messages': {'conversation': _chat('person')},
  '$_api/community/organisers': {
    'items': [
      for (var i = 0; i < 5; i++)
        {
          'id': 'o$i',
          'name': _name,
          'city': _city,
          'tournamentsOrganised': i + 1,
          'rating': i == 0 ? null : 4.5,
          'reviewCount': i * 1287,
        },
    ],
    'nextOffset': null,
  },
  '$_api/community/places': {
    'items': [for (var i = 0; i < 5; i++) _place('a$i')],
    'nextOffset': null,
  },
  '$_api/community/places/a0': {'place': _place('a0'), 'conversationId': 'c1'},
  '$_api/grounds': {
    'items': [
      for (var i = 0; i < 5; i++)
        {
          'id': 'g$i',
          'name': 'Jawaharlal Nehru International Cricket Stadium',
          'city': _city,
          'pitch': '',
          'matches': i * 640,
        },
    ],
  },
  '$_api/me/community': {
    'person': listed
        ? {..._person('u1'), 'visible': true, 'status': 'listed'}
        : null,
    'suggested': [
      if (!listed) {'role': 'scorer', 'matches': 12},
    ],
    'places': [
      _place('a1', status: 'pending'),
      _place('a2', status: 'rejected'),
    ],
  },
  '$_api/conversations/c1': {
    'conversation': _chat('person', status: 'rejected'),
    'messages': <Object?>[],
    'hasOlder': false,
  },
  'POST $_api/conversations/c1/read': {'ok': true},
  '$_api/posts/seed1/comments': {
    'items': [
      for (var i = 0; i < 4; i++)
        {'id': 'k$i', 'authorName': _name, 'body': _long, 'createdAt': 1},
    ],
  },
  'POST /api/discovery/contacts': {
    'items': [for (var i = 0; i < 6; i++) _cricketer('d$i')],
    'checked': 2,
  },
});

/// Contacts of a phone that is only in this test.
class _Contacts extends PhoneContacts {
  _Contacts({this.problem});

  final ContactsProblem? problem;
  int asked = 0;

  @override
  bool get supported => true;

  @override
  Future<List<String>> numbers() async {
    asked++;
    if (problem case final problem?) throw problem;
    return ['+919876543210', '+919876543211'];
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _pump(
  WidgetTester tester,
  AppState state,
  Widget home, {
  double width = 360,
  double height = 740,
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
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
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

void main() {
  setUpAll(loadAppFonts);

  group('fits', () {
    final pages = <(String, Widget Function(), String?, String)>[
      ('Community', () => const CommunityScreen(), null, 'Box Cricket & Nets'),
      ('Add menu', () => const CommunityScreen(), 'Add', 'Your listings'),
      for (final category in CommunityCategory.values)
        (
          category.title,
          () => CommunityListScreen(category: category),
          null,
          category.title,
        ),
      (
        'Filters',
        () => const CommunityListScreen(category: CommunityCategory.umpires),
        'Filters',
        'Location',
      ),
      (
        'Sort',
        () => const CommunityListScreen(category: CommunityCategory.organisers),
        'Sort by',
        'Ratings: high to low',
      ),
      (
        'Search',
        () => const CommunityListScreen(category: CommunityCategory.grounds),
        'Search',
        'Search by name',
      ),
      ('Ground form', () => const GroundForm(), null, 'Name of the ground'),
      (
        'Person',
        () => PersonListingScreen(
          person: CommunityPerson.fromJson(_person('p0')),
        ),
        null,
        'Free on',
      ),
      (
        'Request',
        () => PersonListingScreen(
          person: CommunityPerson.fromJson(_person('p0')),
        ),
        'Send request',
        'Match date',
      ),
      (
        'Place',
        () => PlaceListingScreen(place: CommunityPlace.fromJson(_place('a0'))),
        null,
        'Open in Maps',
      ),
      ('Your listings', () => const MyListingsScreen(), null, 'Not approved'),
      (
        'Person form',
        () => const PersonForm(first: CommunityRole.umpire),
        null,
        'Scorer · 12 matches',
      ),
      (
        'Place form',
        () => const PlaceForm(kind: PlaceKind.boxCricket),
        null,
        'Everybody can see this number',
      ),
      (
        'Looking for',
        () => const CommunityPostsScreen(kind: PostKind.looking),
        null,
        'Umpire',
      ),
      ('Replies', () => const CommunityPostsScreen(), 'Reply', 'Write a reply'),
      (
        'Contacts',
        () => DiscoverScreen(startWithContacts: true, contacts: _Contacts()),
        null,
        'We do not save them',
      ),
      (
        'Contacts found',
        () => DiscoverScreen(startWithContacts: true, contacts: _Contacts()),
        'Find my contacts',
        '1284 followers',
      ),
    ];
    for (final width in [320.0, 360.0, 412.0]) {
      for (final scale in [1.0, 1.3]) {
        final where = '${width.toInt()} px, text x$scale';
        testWidgets(where, (tester) async {
          await _server().run(() async {
            final state = await startApp(signedIn: true);
            for (final (page, build, tap, seen) in pages) {
              await _pump(tester, state, build(), width: width, scale: scale);
              if (tap != null) {
                final text = find.text(tap);
                await tester.tap(
                  text.evaluate().isEmpty
                      ? find.byTooltip(tap)
                      : text.hitTestable().first,
                );
                await _settle(tester);
              }
              expect(tester.takeException(), isNull, reason: '$page, $where');
              // SHOT
              expect(
                find.textContaining(seen, skipOffstage: false),
                findsWidgets,
                reason: '$page, $where',
              );
              final list = find
                  .byWidgetPredicate(
                    (w) => w is Scrollable && w.axis == Axis.vertical,
                  )
                  .hitTestable();
              if (list.evaluate().isEmpty) continue;
              for (var i = 0; i < 3; i++) {
                await tester.drag(
                  list.last,
                  const Offset(0, -500),
                  warnIfMissed: false,
                );
                await _settle(tester);
                expect(tester.takeException(), isNull, reason: '$page, $where');
              }
            }
          });
        });
      }
    }
  });

  testWidgets('everything on the page can be reached above the tab bar', (
    tester,
  ) async {
    await _server().run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, const HomeShell());
      await tester.tap(find.text('Community').hitTestable().last);
      await _settle(tester);
      for (final category in CommunityCategory.values) {
        expect(find.text(category.title), findsOneWidget);
      }
      // The last row used to have no place, and the teams were a blank page.
      await tester.drag(find.text('Umpires'), const Offset(0, -900));
      await _settle(tester);
      final bar = tester.getTopLeft(find.text('Watch').hitTestable()).dy;
      expect(tester.getBottomLeft(find.text('Your teams')).dy, lessThan(bar));
      await tester.tap(find.text('Your teams'));
      await _settle(tester);
      expect(find.text(longTeamA), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('search, cities, order and the next page', (tester) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp();
      final asked = <Map<String, List<String>>>[];
      final people = server.routes['$_api/community/people']! as Function;
      server.routes['$_api/community/people'] = (http.Request request) {
        asked.add(request.url.queryParametersAll);
        return people(request);
      };
      await _pump(
        tester,
        state,
        const CommunityListScreen(category: CommunityCategory.umpires),
      );
      expect(asked.single, {
        'role': ['umpire'],
        'offset': ['0'],
      });
      expect(find.text(_name), findsWidgets);
      expect(find.text('Mon'), findsNothing);

      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -700));
        await _settle(tester);
      }
      expect(asked.map((q) => q['offset']!.single), ['0', '20']);

      await _tap(tester, find.text('Sort by'));
      await _tap(tester, find.text('Name: Z to A'));
      expect(asked.last['sort'], ['name_desc']);
      await _tap(tester, find.text('Name: Z to A'));
      await _tap(tester, find.text('Most matches'));
      expect(asked.last['sort'], isNull);

      await tester.tap(find.byTooltip('Search'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'nobody');
      await _settle(tester);
      expect(asked.last['q'], ['nobody']);
      expect(find.text('Nobody found'), findsOneWidget);
      await _tap(tester, find.text('Show all'));
      expect(find.text(_name), findsWidgets);

      Future<void> choose(String city) async {
        await tester.enterText(find.byType(TextField), city);
        await tester.pump();
        await _tap(tester, find.widgetWithText(CheckboxListTile, city));
      }

      await _tap(tester, find.text('Filters'));
      await choose('Pune');
      await _tap(tester, find.text('Apply'));
      expect(asked.last['city'], ['Pune']);
      expect(find.text('Nobody found'), findsOneWidget);
      await _tap(tester, find.text('Filters (1)'));
      await choose('Nagpur');
      await _tap(tester, find.text('Apply'));
      expect(asked.last['city'], ['Pune', 'Nagpur']);
      expect(find.text('Filters (2)'), findsOneWidget);
      await _tap(tester, find.byTooltip('Remove Nagpur'));
      expect(asked.last['city'], ['Pune']);

      // Closed without "Apply": nothing changes.
      final before = asked.length;
      await _tap(tester, find.text('Filters (1)'));
      await _tap(tester, find.text('Clear all'));
      await _tap(tester, find.byTooltip('Close'));
      expect(asked, hasLength(before));
      await _tap(tester, find.byTooltip('Remove Pune'));
      expect(asked.last['city'], isNull);

      // Reading needs no account, writing does.
      await _tap(tester, find.text('Register'));
      expect(find.text('Log in to add a listing.'), findsOneWidget);
      await _tap(tester, find.text('Message').hitTestable().first);
      expect(find.text('Log in to send a message.'), findsOneWidget);
    });
  });

  testWidgets('a card has the place, the matches, the fee and a chat', (
    tester,
  ) async {
    final server = _server(listed: true);
    server.routes['$_api/community/people'] = {
      'items': [
        for (var i = 0; i < 3; i++) _person('p$i', matches: 1200 - i * 1200),
      ],
      'nextOffset': null,
    };
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(
        tester,
        state,
        const CommunityListScreen(category: CommunityCategory.scorers),
        height: 1000,
      );
      expect(find.text('Matches scored: 1,200'), findsOneWidget);
      expect(find.text('₹1,60,000/day · ₹1,25,000/match'), findsNWidgets(3));
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing, reason: 'no matches, no place');

      await _tap(tester, find.text('Message').first);
      expect(find.text('Request $_name'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      await _tap(tester, find.text('Your profile'));
      expect(find.byType(PersonListingScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a short list is put in order on the phone', (tester) async {
    final server = _server();
    server.routes['$_api/grounds'] = {
      'items': [
        for (final (name, city, matches) in [
          ('Oval', 'Mumbai', 9),
          ('azad Maidan', 'Mumbai', 4),
          ('Shivaji Park', 'Pune', 0),
        ])
          {'name': name, 'city': city, 'pitch': 'Turf', 'matches': matches},
      ],
    };
    await server.run(() async {
      final state = await startApp(signedIn: true);
      List<String> shown() => [
        for (final name in ['azad Maidan', 'Oval', 'Shivaji Park'])
          if (find.text(name).evaluate().isNotEmpty) name,
      ]..sort(
        (a, b) => tester
            .getTopLeft(find.text(a))
            .dy
            .compareTo(tester.getTopLeft(find.text(b)).dy),
      );
      await _pump(
        tester,
        state,
        const CommunityListScreen(category: CommunityCategory.grounds),
      );
      expect(shown(), ['Oval', 'azad Maidan', 'Shivaji Park']);
      await _tap(tester, find.text('Sort by'));
      await _tap(tester, find.text('Name: Z to A'));
      expect(shown(), ['Shivaji Park', 'Oval', 'azad Maidan']);

      // The server also names grounds of other cities; the filter does not.
      await _tap(tester, find.text('Filters'));
      await tester.enterText(find.byType(TextField), 'mumbai');
      await tester.pump();
      await _tap(tester, find.widgetWithText(CheckboxListTile, 'Mumbai'));
      await _tap(tester, find.text('Apply'));
      expect(shown(), ['Oval', 'azad Maidan']);

      Object? added;
      server.routes['POST $_api/grounds'] = (http.Request request) {
        added = server.bodies.last;
        return {'ground': <String, Object?>{}};
      };
      await _tap(tester, find.text('Register'));
      await tester.enterText(find.byType(TextField), 'Cross Maidan');
      await _tap(tester, find.text('Choose your city'));
      await tester.enterText(find.byType(TextField).last, 'mumbai');
      await tester.pump();
      await _tap(tester, find.text('Mumbai').hitTestable().last);
      await _tap(tester, find.text('Save'));
      expect(added, {'name': 'Cross Maidan', 'city': 'Mumbai'});
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a request carries the job, the date and the ground', (
    tester,
  ) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(
        tester,
        state,
        PersonListingScreen(
          person: CommunityPerson.fromJson(_person('p0')),
          role: CommunityRole.scorer,
        ),
      );
      expect(find.text('Scorer: 128 matches in ActiScore'), findsOneWidget);
      expect(find.text('Umpire: no matches in ActiScore'), findsOneWidget);
      expect(find.text('12 years in all (self-declared)'), findsOneWidget);
      expect(find.text('Mon, Sat, Sun'), findsOneWidget);

      await _tap(tester, find.text('Send request'));
      final send = find.widgetWithText(FilledButton, 'Send request').last;
      await _tap(tester, send);
      expect(
        find.text('Choose a date or write a message first.'),
        findsOneWidget,
      );
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Umpire'));
      await _tap(tester, find.text('Match date'));
      await _tap(tester, find.text('OK'));
      await tester.enterText(find.byType(TextField).first, 'Shivaji Park');
      await tester.enterText(find.byType(TextField).last, 'Two matches');
      await _tap(tester, send);
      final body = server.bodies.whereType<Map>().firstWhere(
        (body) => body.containsKey('role'),
      );
      expect(body['role'], 'umpire');
      expect(
        body['text'],
        matches(RegExp(r'^Date: \w{3}, .+\nGround: Shivaji Park\nTwo matches$')),
      );
      expect(find.byType(ChatScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a chat from the Community names the person, not an organiser', (
    tester,
  ) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, const ChatScreen(conversationId: 'c1'));
      expect(find.text('Ravi did not accept your request.'), findsOneWidget);
      await _tap(tester, find.text('Ask again'));
      expect(find.text('Request $_name'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'And on Sunday?');
      await _tap(tester, find.text('Send request'));
      expect(
        server.requests,
        contains('POST $_api/community/people/p0/messages'),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('matches suggest a job; nothing is public before saving', (
    tester,
  ) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp(signedIn: true);
      Map<String, Object?>? saved;
      server.routes['PUT $_api/me/community'] = (http.Request request) {
        saved = server.bodies.last as Map<String, Object?>;
        return {'person': _person('u1')};
      };
      await _pump(tester, state, const CommunityScreen());
      expect(find.text('You have scored 12 matches'), findsOneWidget);
      await _tap(tester, find.text('List me'));
      await _tap(tester, find.text('Save'));
      expect(find.text('Choose your city.'), findsOneWidget);
      expect(saved, isNull);

      await _tap(tester, find.text('Choose your city'));
      await tester.enterText(find.byType(TextField), 'pune');
      await tester.pump();
      await _tap(tester, find.text('Pune'));
      await _tap(tester, find.text('Sun'));
      await _tap(tester, find.text('Sat'));
      await _tap(tester, find.text('Evening'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Per match'),
        '1000',
      );
      await _settle(tester);
      await _tap(tester, find.text('Save'));
      expect(saved, {
        'roles': ['scorer'],
        'city': 'Pune',
        'days': [6, 7],
        'times': ['evening'],
        'experienceYears': null,
        'rateMatch': 1000,
        'rateDay': null,
        'about': '',
        'visible': true,
      });
      expect(find.byType(PersonForm), findsNothing);

      // "Not now" is remembered.
      await _tap(tester, find.text('Not now'));
      await _pump(tester, state, const CommunityScreen());
      expect(find.text('List me'), findsNothing);
    });
  });

  testWidgets('a place waits for an admin and can be removed', (tester) async {
    final server = _server(listed: true);
    server.routes['DELETE $_api/community/places/a1'] = {'ok': true};
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, const MyListingsScreen());
      expect(find.text('Shown'), findsOneWidget);
      expect(find.text('Waiting for approval'), findsOneWidget);
      await _tap(tester, find.byTooltip('Remove').first);
      await _tap(tester, find.text('Remove'));
      expect(
        server.requests,
        contains('DELETE $_api/community/places/a1'),
      );
    });
  });

  testWidgets('an older server says that the lists come later', (tester) async {
    await FakeServer({
      '/api/health': {'ok': true},
      '/api/state': <String, Object?>{},
    }).run(() async {
      final state = await startApp(signedIn: true);
      await _pump(tester, state, const CommunityScreen());
      expect(tester.takeException(), isNull);
      await _tap(tester, find.text('Scorers'));
      expect(find.text('Coming soon'), findsOneWidget);
      await _pump(tester, state, const PersonForm());
      expect(find.text('Coming soon'), findsOneWidget);
      await _pump(tester, state, const MyListingsScreen());
      expect(find.text('Coming soon'), findsOneWidget);
    });
  });

  group('contacts', () {
    testWidgets('are read only after a tap', (tester) async {
      final server = _server();
      await server.run(() async {
        final state = await startApp(signedIn: true);
        final contacts = _Contacts();
        await _pump(
          tester,
          state,
          DiscoverScreen(startWithContacts: true, contacts: contacts),
        );
        expect(contacts.asked, 0);
        await _tap(tester, find.text('Find my contacts'));
        expect(
          server.bodies.whereType<Map>().firstWhere(
            (body) => body.containsKey('phones'),
          ),
          {
            'phones': ['+919876543210', '+919876543211'],
          },
        );
        expect(find.text('Invite friends to ActiScore'), findsOneWidget);
        expect(find.text('Follow'), findsWidgets);
        expect(find.byTooltip('Dismiss'), findsNothing);
      });
    });

    for (final (problem, button) in [
      (ContactsProblem.denied, 'Find my contacts'),
      (ContactsProblem.blocked, 'Open settings'),
    ]) {
      testWidgets('may stay private: ${problem.name}', (tester) async {
        await _server().run(() async {
          final state = await startApp(signedIn: true);
          await _pump(
            tester,
            state,
            DiscoverScreen(
              startWithContacts: true,
              contacts: _Contacts(problem: problem),
            ),
          );
          await _tap(tester, find.text('Find my contacts'));
          expect(
            find.textContaining('may not read your contacts'),
            findsOneWidget,
          );
          expect(find.text(button), findsOneWidget);
        });
      });
    }

    testWidgets('numbers get their country code and appear once', (
      tester,
    ) async {
      const channel = MethodChannel('actiscore/contacts');
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => ['98765 43210', '+91 98765-43210', '09876543210', '100'],
      );
      expect(await const PhoneContacts().numbers(), ['+919876543210']);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'blocked'),
      );
      await expectLater(
        const PhoneContacts().numbers(),
        throwsA(ContactsProblem.blocked),
      );
    });
  });
}
