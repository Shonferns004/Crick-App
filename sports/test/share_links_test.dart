import 'package:actiscore/app.dart';
import 'package:actiscore/data/shared_link.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/app_link.dart';
import 'package:actiscore/ui/guest_browse_screen.dart';
import 'package:actiscore/ui/match_center_screen.dart';
import 'package:actiscore/ui/organiser_profile_screen.dart';
import 'package:actiscore/ui/public_tournament_screen.dart';
import 'package:actiscore/ui/share_sheet.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournament_collab_screens.dart';
import 'package:actiscore/ui/tournament_detail_screen.dart';
import 'package:actiscore/ui/tournament_insights_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers/fake_server.dart';

const _api = '/api/v1';

FakeServer _server({bool owner = false, Object? review}) {
  Object? mine = review;
  return FakeServer({
    '/api/health': {'ok': true},
    '/api/state': sampleState('Monsoon Cup'),
    '/api/live': <Object?>[],
    '$_api/tournaments/cup1': {
      'tournament': {'id': 'cup1', 'name': 'Monsoon Cup', 'city': 'Pune'},
    },
    '$_api/tournaments/cup1/access': {
      'access': {'role': owner ? 'owner' : 'viewer', 'owner': owner},
    },
    '$_api/tournaments/cup1/summary': {
      'status': 'ongoing',
      'followerCount': 12,
      'viewCount': 6275,
      'isFollowing': false,
      'canMessage': !owner,
      'organiser': {
        'userId': 'org1',
        'name': 'Ravi Kumar',
        'city': 'Pune',
        'tournamentsOrganised': 4,
        'rating': 4.5,
        'reviewCount': 2,
      },
    },
    'POST $_api/tournaments/cup1/view': {'ok': true},
    'POST $_api/matches/m_live/view': {'ok': true},
    '$_api/tournaments/cup1/insights': {
      'days': [
        for (var i = 0; i < 30; i++)
          {
            'date': DateTime(2026, 12, 1 + i).millisecondsSinceEpoch,
            'views': i * 7,
            'followers': 0,
          },
      ],
      'topMatches': [
        {'id': 'm_live', 'teamA': 'Lions', 'teamB': 'Tigers', 'views': 90},
      ],
      'registrations': {'approved': 8, 'waiting': 2, 'rejected': 1, 'withdrawn': 0},
      'totals': {'views': 6275, 'followers': 12, 'photos': 3, 'enquiries': 5},
      'updatedAt': 1798600000000,
    },
    '$_api/organisers/org1': (http.Request _) => {
      'organiser': {
        'id': 'org1',
        'name': 'Ravi Kumar',
        'city': 'Pune',
        'bio': 'Weekend cricket since 2015.',
        'tournamentsOrganised': 4,
        'rating': 4.5,
        'reviewCount': 2,
      },
      'canReview': true,
      'myReview': mine,
    },
    '$_api/organisers/org1/reviews': {
      'items': [
        {
          'id': 'r1',
          'rating': 5,
          'text': 'Well run',
          'reviewer': {'name': 'Asha'},
          'updatedAt': 1798600000000,
        },
      ],
      'nextCursor': null,
    },
    '$_api/organisers/org1/tournaments': {
      'items': [
        {'id': 'cup7', 'name': 'Winter Cup', 'status': 'past'},
      ],
      'nextOffset': null,
    },
    'PUT $_api/organisers/org1/review': (http.Request _) {
      mine = {'rating': 4, 'text': 'Good grounds'};
      return {'review': mine};
    },
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _show(WidgetTester tester, AppState state, Widget page) async {
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.build(), home: page),
    ),
  );
  await _settle(tester);
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final shared = <Map<Object?, Object?>>[];
  final copied = <String>[];
  final opened = <String>[];

  setUpAll(loadAppFonts);
  setUp(() {
    shared.clear();
    copied.clear();
    opened.clear();
    messenger
      ..setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          shared.add(call.arguments as Map);
          return 'done';
        },
      )
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => '.dart_tool',
      )
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          opened.add('${(call.arguments as Map)['url']}');
          return true;
        },
      )
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      });
  });

  test('links are for everybody, and the app knows its own', () {
    expect(publicLink('/t/cup1'), startsWith('https://'));
    expect(publicLink('/t/cup1'), endsWith('/t/cup1'));
    expect(routeFromSharedText('Match: ${publicLink('/m/m_1-a')} !'), '/m/m_1-a');
    expect(routeFromSharedText('https://x.example/scorebug/abc'), isNull);
    expect(pageForLink('/t/cup1'), isA<PublicTournamentScreen>());
    expect(pageForLink('/m/m1'), isA<MatchCenterScreen>());
    expect(pageForLink('/invite/team/tok'), isA<TournamentInvitationAcceptScreen>());
    expect(pageForLink('/invite/tok'), isA<TournamentInvitationAcceptScreen>());
    expect(pageForLink('/p/asha'), isNull);
    expect(pageForLink('/t'), isNull);
  });

  testWidgets('a match link opens the match, also over an open page', (
    tester,
  ) async {
    await _server().run(() async {
      final state = await startApp(signedIn: true);
      await tester.pumpWidget(AppScope(state: state, child: const CricketApp()));
      await _settle(tester);
      Future<void> tapLink(String link) async {
        await tester.binding.handlePushRoute(link);
        await _settle(tester);
      }

      await tapLink('https://ticker.example/m/m_live');
      expect(find.byType(MatchCenterScreen), findsOneWidget);
      // Short names: a long one was cut off beside the buttons.
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('RCBH v SGWX')), findsOneWidget);
      expect(state.pendingRoute, isNull);
      await tapLink('https://ticker.example/t/cup1');
      expect(find.byType(PublicTournamentScreen), findsOneWidget);
      expect(find.text('Monsoon Cup'), findsWidgets);
    });
  });

  testWidgets('a link that starts the app is opened', (tester) async {
    // Android hands over the whole address.
    tester.platformDispatcher.defaultRouteNameTestValue =
        'https://ticker.example/m/m_live';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    await _server().run(() async {
      final state = await startApp(signedIn: true);
      await tester.pumpWidget(AppScope(state: state, child: const CricketApp()));
      await _settle(tester);
      await _settle(tester);
      expect(find.byType(MatchCenterScreen), findsOneWidget);
    });
  });

  testWidgets('a guest can open shared links, invitations wait', (tester) async {
    final server = _server();
    await server.run(() async {
      final state = await startApp();
      await _show(tester, state, const GuestBrowseScreen());
      await state.setPendingRoute('/invite/team/abc');
      await _settle(tester);
      expect(state.pendingRoute, '/invite/team/abc');
      await state.setPendingRoute('/t/cup1');
      await _settle(tester);
      expect(find.byType(PublicTournamentScreen), findsOneWidget);
      // Counted for this phone, without an account.
      final at = server.requests
          .where((r) => !r.startsWith('GET'))
          .toList()
          .indexOf('POST $_api/tournaments/cup1/view');
      expect((server.bodies[at]! as Map)['deviceId'], isNotEmpty);
    });
  });

  testWidgets('copy, WhatsApp, picture and the phone’s own sheet', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showShareSheet(
                context,
                title: 'Lions vs Tigers',
                lines: const ['Lions: 120/4 (15.0)', ''],
                link: 'https://cups.example/m/m1',
              ),
              child: const Text('Share'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Share'));
    await _settle(tester);
    expect(find.bySemanticsLabel('QR code'), findsOneWidget);

    await tester.tap(find.text('Copy link'));
    await _settle(tester);
    expect(copied, ['https://cups.example/m/m1']);
    expect(find.text('Link copied'), findsOneWidget);

    await tester.tap(find.text('WhatsApp'));
    await _settle(tester);
    expect(opened.single, startsWith('https://wa.me/?text=Lions'));

    const text =
        'Lions vs Tigers\nLions: 120/4 (15.0)\nhttps://cups.example/m/m1';
    await tester.tap(find.text('More'));
    await _settle(tester);
    expect(shared.single['text'], text);

    await tester.runAsync(() async {
      await tester.tap(find.text('Image'));
      for (var i = 0; i < 100 && shared.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await _settle(tester);
    expect(shared.last['text'], text);
    expect((shared.last['paths']! as List).single, endsWith('.png'));
  });

  testWidgets('views, Message and the organiser’s page', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = _server();
    await server.run(() async {
      final state = await startApp(signedIn: true);
      final tournament = Tournament.fromJson(const {
        'id': 'cup1',
        'name': 'Monsoon Cup',
      });
      await _show(
        tester,
        state,
        TournamentDetailScreen(tournament: tournament, initialTab: 'Profile'),
      );
      // The sample data on the phone has 14 matches of a Monsoon Cup.
      expect(
        find.text('6,275 views · 12 followers · 14 matches'),
        findsOneWidget,
      );
      expect(find.byTooltip('Message the organiser'), findsOneWidget);
      expect(
        server.requests.where((r) => r == 'POST $_api/tournaments/cup1/view'),
        hasLength(1),
      );

      await tester.tap(find.text('Ravi Kumar'));
      await _settle(tester);
      expect(find.byType(OrganiserProfileScreen), findsOneWidget);
      expect(find.text('Weekend cricket since 2015.'), findsOneWidget);
      await tester.tap(find.text('Reviews'));
      await _settle(tester);
      expect(find.text('Well run'), findsOneWidget);
      await tester.tap(find.text('Write a review'));
      await _settle(tester);
      await tester.tap(find.text('Save review'));
      await _settle(tester);
      expect(find.text('Tap a star first.'), findsOneWidget);
      await tester.tap(find.byTooltip('4 stars'));
      await tester.enterText(find.byType(TextField), 'Good grounds');
      await tester.tap(find.text('Save review'));
      await _settle(tester);
      await _settle(tester);
      expect(
        server.bodies,
        contains(equals({'rating': 4, 'text': 'Good grounds'})),
      );
      expect(find.text('Your review: 4/5 · Change'), findsOneWidget);
      await tester.tap(find.text('Tournaments'));
      await _settle(tester);
      expect(find.text('WINTER CUP'), findsOneWidget);
    });
  });

  testWidgets('only the organiser has Insights', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final owner in [false, true]) {
      await _server(owner: owner).run(() async {
        final state = await startApp(signedIn: true);
        final tournament = Tournament.fromJson(const {
          'id': 'cup1',
          'name': 'Monsoon Cup',
        });
        await _show(
          tester,
          state,
          TournamentDetailScreen(key: UniqueKey(), tournament: tournament),
        );
        expect(find.text('Follow'), findsOneWidget);
        expect(find.text('Insights'), owner ? findsOneWidget : findsNothing);
        if (!owner) return;
        await tester.tap(find.text('Insights'));
        await _settle(tester);
        await _settle(tester);
        expect(find.byType(TournamentInsightsScreen), findsOneWidget);
        expect(find.text('6,275'), findsOneWidget);
        expect(find.text('Views per day'), findsOneWidget);
        // A chart without a single follower is a sentence instead.
        await tester.scrollUntilVisible(
          find.text('Nothing yet.'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.scrollUntilVisible(
          find.text('Lions vs Tigers'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
      });
    }
  });
}
