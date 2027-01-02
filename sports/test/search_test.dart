import 'package:actiscore/data/search_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/search_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_server.dart';

const _api = '/api/v1';
const _name = 'Venkatanarasimharajuvaripeta Lakshminarayan';
const _city = 'Chhatrapati Sambhajinagar';

Map<String, Object?> _team(String id, String name) => {
  'id': id,
  'name': name,
  'shortName': 'LIO',
  'color': 4279592384,
  'city': _city,
  'logoUrl': '',
  'captainPlayerId': null,
};

Map<String, Object?> _player(int i, {int teams = 2}) => {
  'playerId': 'p$i',
  'userId': 'u$i',
  'name': '$_name $i',
  'username': 'venkat',
  'city': _city,
  'avatarUrl': '',
  'role': 'wicketKeeper',
  'teams': [for (var t = 0; t < teams; t++) _team('t$t', 'Team number $t of $_city')],
};

Map<String, Object?> _place(String kind) => {
  'id': 'a1',
  'kind': kind,
  'name': 'Shri Chhatrapati Shivaji Maharaj Cricket Coaching Academy',
  'city': _city,
  'address': 'Near the old bus stand, opposite the municipal swimming pool',
  'photoUrl': 'https://ticker.acticossportsandevents.com/designs/banner-pitch.webp',
  'owner': {'id': 'u9', 'name': _name},
};

FakeServer _server() => FakeServer({
  '/api/health': {'ok': true},
  '/api/state': sampleState('Demo Cup'),
  '/api/live': <Object?>[],
  '$_api/players/search': (http.Request request) {
    final query = request.url.queryParameters;
    if (query['q'] == 'nobody') {
      return {'items': <Object?>[], 'nextOffset': null};
    }
    final from = int.parse(query['offset']!);
    return {
      'items': [for (var i = from; i < from + 20; i++) _player(i, teams: i % 3)],
      'nextOffset': from == 0 ? 20 : null,
    };
  },
  '$_api/tournaments/browse': {'items': <Object?>[], 'nextOffset': null},
  '$_api/community/people': {
    'items': [
      {
        'id': 'u5',
        'name': _name,
        'city': _city,
        'roles': ['scorer', 'umpire', 'commentator', 'streamer'],
        'verified': true,
        'matches': {'scorer': 1280, 'umpire': 128, 'commentator': 12800},
      },
    ],
    'nextOffset': null,
  },
  '$_api/community/organisers': {'items': <Object?>[], 'nextOffset': null},
  '$_api/community/places': (http.Request request) => {
    'items': [_place(request.url.queryParameters['kind']!)],
    'nextOffset': null,
  },
  '$_api/grounds': {
    'items': [
      {'name': 'Jawaharlal Nehru International Stadium', 'city': _city, 'pitch': 'Turf', 'matches': 64},
    ],
  },
});

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _pump(
  WidgetTester tester,
  AppState state, {
  double width = 360,
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 740);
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
        home: const SearchScreen(),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await _settle(tester);
}

Future<void> _choose(WidgetTester tester, SearchTab tab) async {
  final row = find.text('in: ${tab.label}', findRichText: true);
  await tester.scrollUntilVisible(
    row,
    120,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey('places')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(row);
  await tester.pump();
  await tester.tap(row);
  await _settle(tester);
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => RecentSearches.all.value = const []);

  for (final width in [320.0, 412.0]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('every tab fits ${width.toInt()} px, text x$scale', (
        tester,
      ) async {
        await _server().run(() async {
          final state = await startApp(signedIn: true);
          for (final tab in SearchTab.values) {
            await _pump(tester, state, width: width, scale: scale);
            await _type(tester, 'chhatrapati');
            await _choose(tester, tab);
            expect(tester.takeException(), isNull, reason: tab.label);
            expect(find.widgetWithText(Tab, tab.label), findsOneWidget);
          }
        });
      });
    }
  }

  testWidgets('a name can be searched in every place', (tester) async {
    final server = _server();
    await server.run(() async {
      await _pump(tester, await startApp(signedIn: true));
      expect(find.text('Go to'), findsOneWidget);
      await _type(tester, 'royal');
      for (final tab in SearchTab.values.take(8)) {
        expect(
          find.text('in: ${tab.label}', findRichText: true),
          findsOneWidget,
        );
      }
      expect(server.requests.any((r) => r.contains('search')), isFalse, reason: 'nothing is asked while typing');

      // Teams are on the phone.
      await _choose(tester, SearchTab.teams);
      expect(find.text(longTeamA), findsWidgets);

      // The keyboard's button starts with the players; paging goes on below.
      await tester.tap(find.byType(TextField));
      await _settle(tester);
      expect(find.text('in: Players', findRichText: true), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _settle(tester);
      expect(find.text('$_name 0'), findsOneWidget);
      expect(server.count('$_api/players/search'), 1);
      await tester.drag(find.text('$_name 1'), const Offset(0, -2600));
      await _settle(tester);
      expect(server.count('$_api/players/search'), 2);

      // The cross empties the field, and the search is remembered.
      await tester.tap(find.byTooltip('Clear'));
      await _settle(tester);
      expect(find.text('Recent'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'royal'));
      await _settle(tester);
      expect(find.text('$_name 0'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('recent_searches'), ['royal']);
    });
  });

  testWidgets('a player in two teams shows both, nothing found offers the list', (tester) async {
    await _server().run(() async {
      await _pump(tester, await startApp(signedIn: true));
      await _type(tester, 'venkat');
      await _choose(tester, SearchTab.players);
      expect(find.text('Team'), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, 'Teams').first);
      await _settle(tester);
      expect(find.text('Teams of $_name 2'), findsOneWidget);
      await tester.tapAt(const Offset(180, 20));
      await _settle(tester);

      await _type(tester, 'nobody');
      await _choose(tester, SearchTab.players);
      expect(find.text('No players found'), findsOneWidget);
      expect(find.text('Find cricketers'), findsOneWidget);
    });
  });

  testWidgets('an older server: the players on this phone', (tester) async {
    final server = _server()..routes.remove('$_api/players/search');
    await server.run(() async {
      final state = await startApp(signedIn: true);
      final player = (await state.repository.getPlayers()).first;
      await _pump(tester, state);
      await _type(tester, player.name);
      await _choose(tester, SearchTab.players);
      expect(find.text(player.name), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
