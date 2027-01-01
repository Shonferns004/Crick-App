import 'dart:convert';

import 'package:actiscore/data/cricket_career.dart';
import 'package:actiscore/domain/duel.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/cricket_profile_screen.dart';
import 'package:actiscore/ui/cricketer_avatar.dart';
import 'package:actiscore/ui/player_performance_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_server.dart';

const _statusBar = 30.0;
const _path = '/api/me/cricket-profile';

/// The sample with short names. "Demo 1" bats in the live match and in the
/// finished one, which is of the year before.
Map<String, dynamic> _short() {
  final state =
      jsonDecode(
            jsonEncode(sampleState('Mumbai Champions Cup'))
                .replaceAll('Venkatanarasimharajuvaripeta Lakshminarayan', 'Demo')
                .replaceAll(longTeamA, 'Tala Warriors')
                .replaceAll(longTeamB, 'Ticker Titans'),
          )
          as Map<String, dynamic>;
  final finished = (state['matches'] as List).firstWhere(
    (match) => (match as Map)['id'] == 'm_old0',
  );
  finished['created_at'] = DateTime(2025, 3, 5).millisecondsSinceEpoch;
  return state;
}

/// The server side of a cricket profile: what is saved is there afterwards.
class _Account {
  _Account([Map<String, Object?> changes = const {}]) {
    profile.addAll(changes);
  }

  final Map<String, Object?> profile = {
    'id': 'u1',
    'username': 'asha',
    'name': 'Asha',
    'city': 'Mumbai',
    'bio': '',
    'avatarUrl': 'https://x.example/avatars/male-1.webp',
    'coverUrl': '',
    'role': 'All-rounder',
    'battingStyle': 'Right-handed',
    'bowlingStyle': 'Right-arm medium',
    'playerId': 'ta1',
    'playerIds': ['ta1'],
    'galleries': <Object?>[],
    'followerCount': 0,
    'followingCount': 0,
  };
  final List<Map<String, dynamic>> saved = [];
  String? refuse;

  late final server = FakeServer({
    '/api/health': {'ok': true},
    '/api/state': _short(),
    'GET $_path': (_) => profile,
    'PATCH $_path': (request) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (refuse != null) {
        return FakeServer.error(409, 'CONFLICT', refuse!);
      }
      saved.add(body);
      profile.addAll(body);
      if (body['playerId'] case final String id) profile['playerIds'] = [id];
      return profile;
    },
    '/api/v1/designs': {
      'covers': [
        {'name': 'Night ground', 'url': 'https://x.example/designs/night.webp'},
      ],
      'banners': [
        {'name': 'Night ground', 'url': 'https://x.example/designs/night.webp'},
      ],
    },
    '/api/v1/highlights': {'items': <Object?>[], 'nextCursor': null},
  });
}

void main() {
  setUpAll(loadAppFonts);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<AppState> open(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(360, 760),
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = const FakeViewPadding(top: _statusBar);
    addTearDown(tester.view.reset);
    final state = await startApp(signedIn: true);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: page,
        ),
      ),
    );
    await settle(tester);
    return state;
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await settle(tester);
  }

  /// Without the pictures, which have no server here.
  void noErrors(WidgetTester tester, [String? reason]) =>
      expect(tester.takeException(), isNull, reason: reason);

  group('Insights', () {
    for (final (name, size, scale) in [
      ('a usual phone', const Size(360, 760), 1.0),
      ('a small phone with large text', const Size(320, 568), 1.6),
      ('a wide screen', const Size(800, 600), 1.0),
    ]) {
      testWidgets('the header lies in line below the buttons on $name', (
        tester,
      ) async {
        final account = _Account();
        await account.server.run(() async {
          await open(
            tester,
            const PlayerPerformanceScreen(),
            size: size,
            scale: scale,
          );
          final bar = tester.getRect(find.byTooltip('Back'));
          final tabs = tester.getRect(find.byType(TabBar));
          final title = tester.getRect(find.text('Asha'));
          expect(bar.top, greaterThanOrEqualTo(_statusBar));
          expect(title.top, greaterThanOrEqualTo(bar.bottom - 1));
          Rect? before;
          for (final line in ['Mumbai', 'Role', 'Bats', 'Bowls']) {
            final rect = tester.getRect(find.textContaining(line).first);
            expect(rect.left, moreOrLessEquals(title.left, epsilon: 1));
            expect(rect.top, greaterThanOrEqualTo((before ?? title).bottom - 2));
            before = rect;
          }
          expect(before!.bottom, lessThanOrEqualTo(tabs.top));
          noErrors(tester);
        });
      });
    }

    testWidgets('every tab begins right below the tabs after scrolling', (
      tester,
    ) async {
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const PlayerPerformanceScreen());
        await tester.drag(
          find.byType(PlayerPerformanceScreen),
          const Offset(0, -560),
        );
        await settle(tester);
        final tabs = tester.getRect(find.byType(TabBar));
        expect(tabs.top, _statusBar + kToolbarHeight);
        await tester.tap(find.text('Bowling'));
        await settle(tester);
        final first = tester.getRect(find.text('Current form'));
        expect(first.top, greaterThan(tabs.bottom));
        expect(first.top, lessThan(tabs.bottom + 60));
        expect(tester.getRect(find.byType(TabBar)), tabs);
        noErrors(tester);
      });
    });

    testWidgets('a player is found, compared, and met in the middle', (
      tester,
    ) async {
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const PlayerPerformanceScreen());
        await tester.tap(find.byTooltip('Search a player to compare'));
        await settle(tester);
        await tester.enterText(find.byType(TextField), 'nobody like this');
        await tester.pump();
        expect(find.text('No players found'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'titans');
        await tester.pump();
        expect(find.text('Ticker Titans · Batter'), findsWidgets);
        expect(find.text('Tala Warriors · Batter'), findsNothing);
        await tester.tap(find.text('Demo 1').last);
        await settle(tester);
        await tester.tap(find.text('Face off'));
        await settle(tester);
        // Four, dot and out, in both matches.
        final duel = find.textContaining('8 (4) · out 2×');
        await tester.scrollUntilVisible(
          duel,
          200,
          scrollable: find
              .descendant(
                of: find.byType(TabBarView),
                matching: find.byWidgetPredicate(
                  (w) => w is Scrollable && w.axis == Axis.vertical,
                ),
              )
              .last,
        );
        expect(duel, findsOneWidget);
        noErrors(tester);
      });
    });

    testWidgets('share and help answer, and a form row opens its match', (
      tester,
    ) async {
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const PlayerPerformanceScreen());
        await tester.tap(find.byTooltip('Share'));
        await settle(tester);
        expect(find.textContaining('Runs 34'), findsWidgets);
        Navigator.of(tester.element(find.textContaining('Runs 34').first)).pop();
        await settle(tester);
        await tester.tap(find.byIcon(Icons.help_outline_rounded).first);
        await settle(tester);
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('OK'));
        await settle(tester);
        await tap(tester, find.textContaining('Tala Warriors vs').first);
        expect(find.byType(PlayerPerformanceScreen), findsNothing);
        noErrors(tester);
      });
    });

    testWidgets('my player is linked on the page itself', (tester) async {
      final account = _Account({'playerId': null, 'playerIds': <String>[]});
      await account.server.run(() async {
        await open(tester, const PlayerPerformanceScreen());
        expect(find.text('No player linked'), findsOneWidget);
        await tester.tap(find.text('Link player'));
        await settle(tester);
        await tester.enterText(find.byType(TextField), 'warriors');
        await tester.pump();
        await tester.tap(find.text('Demo 1'));
        await settle(tester);
        expect(account.saved, [
          {'playerId': 'ta1'},
        ]);
        expect(find.text('No player linked'), findsNothing);
        expect(find.text('Current form'), findsOneWidget);
        expect(find.text('34'), findsWidgets);
      });
    });
  });

  group('My profile', () {
    testWidgets('has a wide cover behind the round picture', (tester) async {
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const CricketProfileScreen());
        final cover = tester.getRect(find.byTooltip('Change cover photo'));
        final picture = tester.getRect(
          find.bySemanticsLabel('Change profile picture').first,
        );
        final name = tester.getRect(find.text('Asha'));
        // The picture hangs over the lower edge of the cover.
        expect(picture.top, lessThan(cover.bottom));
        expect(picture.bottom, greaterThan(cover.bottom));
        expect(name.top, greaterThanOrEqualTo(picture.bottom));
        noErrors(tester);
      });
    });

    testWidgets('the cover is chosen, matched to the avatar and removed', (
      tester,
    ) async {
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const CricketProfileScreen());
        Future<void> choose(String option) async {
          await tester.tap(find.byTooltip('Change cover photo'));
          await settle(tester);
          await tester.tap(find.text(option));
          await settle(tester);
        }

        await tester.tap(find.byTooltip('Change cover photo'));
        await settle(tester);
        expect(find.text('Remove cover photo'), findsNothing);
        await tester.tap(find.text('Select from gallery'));
        await settle(tester);
        expect(find.text('Select a cover photo'), findsOneWidget);
        await tester.tap(find.text('Night ground'));
        await settle(tester);
        expect(account.profile['coverUrl'], 'https://x.example/designs/night.webp');
        expect(find.text('Cover photo changed'), findsOneWidget);

        await choose('Match my avatar');
        expect(account.profile['coverUrl'], account.profile['avatarUrl']);
        expect(find.byType(CricketerCover), findsOneWidget);

        await choose('Remove cover photo');
        expect(account.profile['coverUrl'], '');
        expect(find.byType(CricketerCover), findsNothing);
        expect(account.saved, hasLength(3));
      });
    });

    testWidgets('an older server is told apart from a cover that is saved', (
      tester,
    ) async {
      final account = _Account()..profile.remove('coverUrl');
      await account.server.run(() async {
        await open(tester, const CricketProfileScreen());
        await tester.tap(find.byTooltip('Change cover photo'));
        await settle(tester);
        expect(
          find.text('Cover photos work as soon as the server has the new version.'),
          findsOneWidget,
        );
        expect(account.saved, isEmpty);
      });
    });

    testWidgets('editing keeps what was typed until it is saved', (
      tester,
    ) async {
      final account = _Account()
        ..refuse = 'This player is linked to another account already.';
      await account.server.run(() async {
        await open(tester, const CricketProfileScreen());
        await tester.tap(find.byTooltip('Edit profile'));
        await settle(tester);
        await tester.enterText(find.widgetWithText(TextField, 'Mumbai'), 'Pune');
        await tap(tester, find.text('Save'));
        expect(find.text('Pune'), findsOneWidget);
        expect(
          find.textContaining('linked to another account'),
          findsOneWidget,
        );
        account.refuse = null;
        await tap(tester, find.text('Save'));
        expect(find.text('Edit cricket profile'), findsNothing);
        expect(account.profile['city'], 'Pune');
        expect(find.textContaining('Pune'), findsWidgets);
        noErrors(tester);
      });
    });

    testWidgets('matches are filtered, and a year opens its innings', (
      tester,
    ) async {
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const CricketProfileScreen(), size: const Size(360, 1400));
        final live = find.textContaining('20-Dec-26');
        final finished = find.textContaining('05-Mar-25');
        Future<void> sort(String option) async {
          await tester.tap(find.byTooltip('Sort and year').first);
          await settle(tester);
          await tester.tap(find.text(option), warnIfMissed: false);
          await settle(tester);
        }

        double top(Finder what) => tester.getTopLeft(what).dy;
        expect(top(live), lessThan(top(finished)));
        await sort('Oldest first');
        expect(top(live), greaterThan(top(finished)));
        await tester.tap(find.text('Results'));
        await settle(tester);
        expect(live, findsNothing);
        expect(finished, findsOneWidget);
        await tester.tap(find.text('All').first);
        await settle(tester);
        await sort('2026');
        expect(live, findsOneWidget);
        expect(finished, findsNothing);

        await tap(tester, find.text('Profile').first);
        await tap(tester, find.byTooltip('Show the innings of 2025'));
        expect(find.text('Career stats'), findsOneWidget);
        await tester.drag(find.byType(TabBarView), const Offset(0, -900));
        await settle(tester);
        expect(find.text('05/03/25'), findsOneWidget);
        expect(find.text('20/12/26'), findsNothing);
        noErrors(tester);
      });
    });

    testWidgets('the code of my profile can be scanned and shared', (
      tester,
    ) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'].toString());
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const CricketProfileScreen());
        await tester.tap(find.byTooltip('QR code'));
        await settle(tester);
        expect(find.textContaining('/p/asha'), findsOneWidget);
        await tester.tap(find.text('Share profile'));
        await settle(tester);
        final copy = find.textContaining('Copy');
        expect(copy, findsWidgets);
        await tester.tap(copy.first);
        await settle(tester);
        expect(copied.single, contains('/p/asha'));
        noErrors(tester);
      });
    });

    testWidgets('every tab begins right below the tabs after scrolling', (
      tester,
    ) async {
      final account = _Account();
      await account.server.run(() async {
        await open(tester, const CricketProfileScreen(), size: const Size(360, 560));
        await tester.drag(
          find.byType(CricketProfileScreen),
          const Offset(0, -700),
        );
        await settle(tester);
        final tabs = tester.getRect(find.byType(TabBar));
        expect(tabs.top, _statusBar + kToolbarHeight);
        await tester.tap(find.text('Stats'));
        await settle(tester);
        final first = tester.getRect(find.text('Intelligence'));
        expect(first.top, greaterThan(tabs.bottom));
        expect(first.top, lessThan(tabs.bottom + 60));
        noErrors(tester);
      });
    });
  });

  test('one career of my players in all teams, and a duel of two', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final account = _Account();
    // In the finished match the same person played as somebody else, "tc1".
    final state = account.server.routes['/api/state'] as Map<String, dynamic>;
    (state['players'] as List).add({
      ...(state['players'] as List).first as Map,
      'id': 'tc1',
    });
    for (final entry in state['matchPlayers'] as List) {
      if (entry['match_id'] == 'm_old0' && entry['player_id'] == 'ta1') {
        entry['player_id'] = 'tc1';
      }
    }
    for (final ball in state['events'] as List) {
      if (ball['innings_id'] != 'm_old0_i1') continue;
      for (final key in ['batter_id', 'dismissed_player_id']) {
        if (ball[key] == 'ta1') ball[key] = 'tc1';
      }
    }
    await account.server.run(() async {
      final repo = (await startApp()).repository;
      Future<CricketCareer> of(String? linked, List<String> all) =>
          CricketCareer.ofProfile(
            repo: repo,
            profile: {'playerId': linked, 'playerIds': all},
          );
      final one = await of('ta1', ['ta1']);
      final second = await of(null, ['tc1']);
      final both = await of('ta1', ['ta1', 'tc1']);
      expect([one.runs, one.matches], [17, 1]);
      expect([second.runs, second.matches], [17, 1], reason: 'not linked');
      expect([both.runs, both.matches], [34, 2]);
      final bowler = await of('tb1', ['tb1']);
      final duel = await Duel.between(repo, batter: both, bowler: bowler);
      expect(duel.text, '8 (4) · out 2×');
      final none = await Duel.between(repo, batter: bowler, bowler: one);
      expect(none.text, '0 (0)');
    });
  });
}
