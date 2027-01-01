import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/state/unread.dart';
import 'package:actiscore/ui/chat_screen.dart';
import 'package:actiscore/ui/gallery.dart';
import 'package:actiscore/ui/home_screen.dart';
import 'package:actiscore/ui/message_organiser.dart';
import 'package:actiscore/ui/messages_screen.dart';
import 'package:actiscore/ui/notifications_screen.dart';
import 'package:actiscore/ui/organiser_profile_screen.dart';
import 'package:actiscore/ui/share_sheet.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournament_detail_screen.dart';
import 'package:actiscore/ui/tournament_insights_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers/fake_server.dart';

const _api = '/api/v1';
const _team = 'Chhatrapati Sambhajinagar Weekend Warriors';
const _cup = 'Maharashtra Inter-District Twilight Premier League Championship';
const _person = 'Venkatanarasimharajuvaripeta Lakshminarayan';
const _time = 1798600000000;
final _long = 'Can our team still get a place, and what is the entry fee? ' * 5;

Map<String, Object?> _chat(
  String id, {
  String status = 'accepted',
  String role = 'organiser',
  bool blocked = false,
  int unread = 0,
}) => {
  'id': id,
  'status': status,
  'role': role,
  'tournament': {'id': 'cup1', 'name': _cup},
  'other': {'id': 'u2', 'name': _person, 'avatarUrl': ''},
  'blockedByMe': blocked,
  'canSend': status == 'accepted' && !blocked,
  'unread': unread,
  'lastSeq': 3,
  'lastMessage': _long,
  'lastFromMe': false,
  'lastMessageAt': _time,
  'askAgainAt': status == 'rejected' ? 4102444800000 : null,
  'whatsapp': {'sharedByMe': true, 'otherNumber': '919999999999'},
};

final _chats = {
  'accepted': _chat('accepted'),
  'request': _chat('request', status: 'pending'),
  'waiting': _chat('waiting', status: 'pending', role: 'requester'),
  'rejected': _chat('rejected', status: 'rejected', role: 'requester'),
  'blocked': _chat('blocked', blocked: true),
};

FakeServer _server({required bool owner}) {
  const cup = '$_api/tournaments/cup1';
  final organiser = {
    'id': 'org1',
    'userId': 'org1',
    'name': _person,
    'city': 'Chhatrapati Sambhajinagar',
    'bio': 'Weekend cricket for every company in the district. ' * 5,
    'tournamentsOrganised': 1284,
    'rating': 4.5,
    'reviewCount': 12873,
  };
  return FakeServer({
    '/api/health': {'ok': true},
    '/api/state': sampleState(_cup),
    '/api/live': <Object?>[],
    '$_api/me/unread': {'messages': 128, 'requests': 40, 'notifications': 300},
    '$_api/conversations': (http.Request request) => {
      'items': [
        for (var i = 0; i < 9; i++)
          _chat(
            'c$i',
            status: request.url.queryParameters['box'] == 'requests'
                ? 'pending'
                : 'accepted',
            unread: i.isEven ? 128 : 0,
          ),
      ],
    },
    for (final MapEntry(key: id, value: chat) in _chats.entries) ...{
      '$_api/conversations/$id': {
        'conversation': chat,
        'messages': [
          for (final (i, text) in ['Hello', _long, 'https://${'long' * 40}'].indexed)
            {
              'id': 'm$i',
              'seq': i + 1,
              'clientId': 'client$i',
              'kind': 'text',
              'text': text,
              'fromMe': i == 1,
              'createdAt': _time + i,
            },
          {
            'id': 'm3',
            'seq': 4,
            'kind': 'whatsapp',
            'text': '',
            'fromMe': false,
            'createdAt': _time,
          },
        ],
        'hasOlder': false,
      },
      'POST $_api/conversations/$id/read': {'ok': true},
    },
    'POST /api/notifications/read': {'ok': true},
    '/api/notifications': {
      'items': [
        for (var i = 0; i < 6; i++)
          {
            'id': 'n$i',
            'type': i.isEven ? 'message.request' : 'message.new',
            'title': '$_person wants to message you',
            'message': _long,
            'entityId': 'accepted',
            'createdAt': _time,
          },
      ],
    },
    cup: {
      'tournament': {
        'id': 'cup1',
        'name': _cup,
        'city': 'Chhatrapati Sambhajinagar',
        'ground': 'Jawaharlal Nehru International Cricket Stadium',
        'organiserName': _person,
        'organiserNumber': '9999999999',
      },
    },
    '$cup/access': {
      'access': {
        'role': owner ? 'owner' : 'viewer',
        'owner': owner,
        'permissions': owner ? ['manage_tournament', 'manage_gallery'] : [],
      },
    },
    '$cup/summary': {
      'status': 'ongoing',
      'followerCount': 12873,
      'viewCount': 98765432,
      'isFollowing': false,
      'canMessage': !owner,
      'organiser': organiser,
    },
    'POST $cup/view': {'ok': true},
    '$cup/teams': {'items': <Object?>[]},
    '$cup/announcements': {'items': <Object?>[]},
    '$cup/fixtures': {
      'items': [
        {
          'id': 'f1',
          'stageId': 's1',
          'round': 'Round 1',
          'slot': 0,
          'teamA': {'id': 't1', 'name': _team},
          'teamB': {'id': 't2', 'name': 'Roaring Tigers'},
          'status': 'scheduled',
        },
      ],
      'stages': [
        {'id': 's1', 'name': 'League', 'kind': 'league'},
      ],
    },
    '$cup/standings': {
      'rows': [
        for (final (i, name) in [
          _team,
          'Roaring Tigers',
          'Marina Marvels Twilight',
          'Fervent XI',
        ].indexed)
          {
            'teamName': name,
            'played': 13,
            'won': 12 - i,
            'lost': 1 + i,
            'tied': 0,
            'noResult': 10,
            'points': 24 - 2 * i,
            'basePoints': 24 - 2 * i,
            'bonusPoints': 0,
            'nrrText': i.isEven ? '+10.682' : '-1.576',
            'runsFor': 2130 - i * 90,
            'ballsFor': 1560,
            'runsAgainst': 1980,
            'ballsAgainst': 1553,
            'matches': [
              {'opponentName': _team, 'result': 'won', 'base': 2, 'bonus': 1},
              {'opponentName': 'Bears', 'result': 'none', 'base': 1, 'bonus': 0},
            ],
          },
      ],
    },
    '$cup/media': {
      'items': [
        for (var i = 0; i < 24; i++)
          {
            'id': 'p$i',
            'url': 'https://storage.test/p$i.jpg',
            'thumbUrl': 'https://storage.test/p${i}_t.jpg',
            'width': 1600,
            'height': 900,
            'caption': i == 0 ? 'The final on Sunday evening. ' * 9 : '',
            'addedBy': _person,
          },
      ],
      'canEdit': owner,
    },
    '$cup/insights': {
      'days': [
        for (var i = 0; i < 30; i++)
          {
            'date': DateTime(2026, 12, 1 + i).millisecondsSinceEpoch,
            'views': i * 71234,
            'followers': i % 4,
          },
      ],
      'topMatches': [
        for (var i = 0; i < 5; i++)
          {'id': 'm$i', 'teamA': longTeamA, 'teamB': longTeamB, 'views': 987654 - i},
      ],
      'registrations': {
        'approved': 1288,
        'waiting': 2345,
        'rejected': 1,
        'withdrawn': 1200,
      },
      'totals': {
        'views': 98765432,
        'followers': 12873,
        'photos': 2000,
        'enquiries': 54321,
      },
      'updatedAt': _time,
    },
    '$_api/organisers/org1': {
      'organiser': organiser,
      'canReview': true,
      'myReview': {'rating': 4, 'text': _long},
    },
    '$_api/organisers/org1/reviews': {
      'items': [
        for (var i = 0; i < 5; i++)
          {
            'id': 'r$i',
            'rating': 1 + i,
            'text': i == 1 ? '' : _long,
            'reviewer': {'name': _person},
            'updatedAt': _time,
          },
      ],
    },
    '$_api/organisers/org1/tournaments': {
      'items': [
        for (var i = 0; i < 6; i++)
          {
            'id': 'cup$i',
            'name': _cup,
            'status': 'past',
            'city': 'Chhatrapati Sambhajinagar',
            'followerCount': 12873,
          },
      ],
    },
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUpAll(loadAppFonts);
  tearDown(() => unread.value = (messages: 0, requests: 0, notifications: 0));

  for (final width in [320.0, 360.0, 412.0]) {
    for (final scale in [1.0, 1.3]) {
      final where = '${width.toInt()} px, text x$scale';

      Future<void> pump(WidgetTester tester, AppState state, Widget home) async {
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

      /// Nothing overflows now, nor further down the page.
      Future<void> check(WidgetTester tester, String page, String seen) async {
        expect(tester.takeException(), isNull, reason: '$page, $where');
        expect(find.textContaining(seen), findsWidgets, reason: '$page, $where');
        final list = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.vertical,
            )
            .hitTestable();
        if (list.evaluate().isEmpty) return;
        for (var i = 0; i < 3; i++) {
          await tester.drag(
            list.last,
            const Offset(0, -500),
            warnIfMissed: false,
          );
          await _settle(tester);
          expect(tester.takeException(), isNull, reason: '$page down, $where');
        }
      }

      Future<void> tab(WidgetTester tester, String name) async {
        await tester.tap(
          find.descendant(
            of: find.byType(TabBar),
            matching: find.textContaining(name),
          ),
        );
        await _settle(tester);
      }

      testWidgets('messages fit at $where', (tester) async {
        await _server(owner: true).run(() async {
          final state = await startApp(signedIn: true);
          unread.value = (messages: 128, requests: 40, notifications: 300);
          await pump(tester, state, const MessagesScreen());
          await check(tester, 'Chats', _person);
          await tab(tester, 'Requests');
          await check(tester, 'Requests', _person);
          for (final (id, seen) in [
            ('accepted', 'WhatsApp'),
            ('request', 'Accept'),
            ('waiting', 'with the organiser'),
            ('rejected', 'ask again'),
            ('blocked', 'Unblock'),
          ]) {
            await pump(tester, state, ChatScreen(conversationId: id));
            await check(tester, 'Chat $id', seen);
          }
          await pump(tester, state, const NotificationsScreen());
          await check(tester, 'Notifications', _person);
          await pump(tester, state, const HomeScreen());
          // The stories come first; on a small phone the results are below.
          await tester.scrollUntilVisible(
            find.textContaining('Recent results'),
            120,
            scrollable: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.vertical,
            ).first,
          );
          await check(tester, 'Home', 'Recent results');
        });
      });

      testWidgets('photos, sharing and the organiser fit at $where', (
        tester,
      ) async {
        await _server(owner: false).run(() async {
          final state = await startApp(signedIn: true);
          final model = GalleryModel(
            tournamentId: 'cup1',
            tournamentName: _cup,
          );
          addTearDown(model.dispose);
          await model.load();
          await pump(tester, state, GalleryScreen(model: model));
          await check(tester, 'Photos', 'Photos');
          await pump(tester, state, PhotoViewer(model: model, photoId: 'p0'));
          await check(tester, 'One photo', '1 of 24');

          Widget opener(void Function(BuildContext) open) => Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context),
                child: const Text('Open'),
              ),
            ),
          );
          await pump(
            tester,
            state,
            opener(
              (context) => showShareSheet(
                context,
                title: _cup,
                lines: const ['$longTeamA vs $longTeamB', _person],
                link: 'https://ticker.example/t/cup1${'0' * 40}',
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await _settle(tester);
          await check(tester, 'Share sheet', 'Copy link');

          await pump(
            tester,
            state,
            opener(
              (context) => messageOrganiser(
                context,
                tournamentId: 'cup1',
                tournamentName: _cup,
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await _settle(tester);
          await check(tester, 'First message', 'Send');

          await pump(
            tester,
            state,
            const OrganiserProfileScreen(
              userId: 'org1',
              messageAbout: (id: 'cup1', name: _cup),
            ),
          );
          await check(tester, 'Organiser', _person);
          await tab(tester, 'Reviews');
          await check(tester, 'Reviews', _person);
          await tab(tester, 'Tournaments');
          await check(tester, 'Tournaments', _cup.toUpperCase());
        });
      });

      testWidgets('the tournament page and Insights fit at $where', (
        tester,
      ) async {
        for (final owner in [true, false]) {
          await _server(owner: owner).run(() async {
            final state = await startApp(signedIn: true);
            await pump(
              tester,
              state,
              TournamentDetailScreen(
                tournament: Tournament.fromJson(const {
                  'id': 'cup1',
                  'name': _cup,
                  'city': 'Chhatrapati Sambhajinagar',
                }),
                initialTab: 'Profile',
              ),
            );
            await check(tester, 'Tournament, owner $owner', 'views');
            // Scrolled up, the name is in the top bar.
            await check(tester, 'Tournament up, owner $owner', _cup);
            await pump(
              tester,
              state,
              TournamentDetailScreen(
                tournament: Tournament.fromJson(const {
                  'id': 'cup1',
                  'name': _cup,
                  'startDate': 1798000000000,
                  'endDate': 1799000000000,
                }),
                initialTab: 'Points Table',
              ),
            );
            await tester.drag(
              find.byType(NestedScrollView),
              const Offset(0, -260),
            );
            await _settle(tester);
            await tester.tap(find.text(_team));
            await _settle(tester);
            await check(tester, 'Points table, owner $owner', _team);
            await tester.ensureVisible(find.text('NRR calculator'));
            await _settle(tester);
            await tester.tap(find.text('NRR calculator'));
            await _settle(tester);
            await check(tester, 'Calculator, owner $owner', 'Team to pass');
            if (!owner) return;
            await pump(
              tester,
              state,
              const TournamentInsightsScreen(
                tournamentId: 'cup1',
                tournamentName: _cup,
              ),
            );
            await check(tester, 'Insights', 'Views');
          });
        }
      });
    }
  }
}
