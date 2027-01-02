import 'dart:convert';
import 'dart:io';

import 'package:actiscore/data/contact_player.dart';
import 'package:actiscore/data/shared_link.dart';
import 'package:actiscore/data/support.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/change_photo.dart';
import 'package:actiscore/ui/cricket_profile_screen.dart';
import 'package:actiscore/ui/cricketer_avatar.dart';
import 'package:actiscore/ui/person_avatar.dart';
import 'package:actiscore/ui/profile_screen.dart';
import 'package:actiscore/ui/qr_code.dart';
import 'package:actiscore/ui/settings_pages.dart';
import 'package:actiscore/ui/support_sheet.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_server.dart';

const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

Map<String, Object?> _routes() => {
  '/api/health': {'ok': true},
  '/api/state': sampleState('Demo Cup'),
  '/api/v1/support': {'email': 'help@example.com', 'phone': '+919800000000'},
  '/api/me/cricket-profile': {
    'name': 'Asha',
    'username': 'asha',
    'followerCount': 12,
    'avatarUrl': '',
  },
  '/api/v1/me/notification-preferences': {
    'preferences': {
      'whatsapp': true,
      'categories': {'teams': false},
    },
  },
};

Future<AppState> _open(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(390, 1700),
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final state = await startApp(signedIn: true);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        theme: AppTheme.build(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            // Still pictures, so that the test can wait for the page.
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

void main() {
  late List<String> opened;
  var works = true;

  setUpAll(loadAppFonts);
  setUp(() {
    opened = [];
    works = true;
    SupportContact.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_launcher, (call) async {
          opened.add('${(call.arguments as Map)['url']}');
          return works;
        });
  });

  testWidgets('support opens WhatsApp and the mail app directly', (
    tester,
  ) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const ProfileScreen());
      Future<void> contact(String way) async {
        await tester.tap(find.textContaining('Contact (WhatsApp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(way));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Support'));
      await tester.pumpAndSettle();
      await contact('Chat on WhatsApp');
      await contact('Send an email');
      expect(opened, hasLength(2));
      expect(opened.first, startsWith('https://wa.me/919800000000?text='));
      expect(
        opened.last,
        'mailto:help@example.com?subject=ActiScore%20support',
      );
      // The sheet is closed, and nothing was copied.
      expect(find.text('Contact support'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      // A phone without a mail app: the address is copied instead.
      works = false;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = '${(call.arguments as Map)['text']}';
          }
          return null;
        },
      );
      await contact('Send an email');
      expect(copied, 'help@example.com');
      expect(find.textContaining('No mail app was found'), findsOneWidget);
    });
  });

  testWidgets('without a number there is only the email', (tester) async {
    final routes = _routes()..remove('/api/v1/support');
    await FakeServer(routes).run(() async {
      await _open(tester, const Scaffold(body: SupportOptions()));
      expect(find.text('Chat on WhatsApp'), findsNothing);
      expect(find.text('support@acticossportsandevents.com'), findsOneWidget);
    });
  });

  testWidgets('the settings have only what works', (tester) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const ProfileScreen());
      expect(find.text('12 Followers'), findsOneWidget);
      for (final row in ['Support', 'Others', 'Account Settings']) {
        await tester.tap(find.text(row));
        await tester.pumpAndSettle();
      }
      for (final gone in [
        'Associations',
        'Blog',
        'Change Language',
        'Purchase History',
        'App code',
        'Paid Service Terms',
        'ActiScore Store',
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      await tester.tap(find.text('Rate us'));
      await tester.pumpAndSettle();
      expect(opened, ['market://details?id=com.actiscore.acticos']);
      await tester.tap(find.byTooltip('Show player QR code'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<QrCodeView>(find.byType(QrCodeView)).data,
        publicLink('/p/asha'),
      );
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Awards'));
      await tester.pumpAndSettle();
      expect(
        DefaultTabController.of(
          tester.element(find.byType(TabBarView)),
        ).index,
        CricketProfileTab.trophies.index,
      );
    });
  });

  testWidgets('logging out asks first and says what is lost', (tester) async {
    await FakeServer(_routes()).run(() async {
      final state = await _open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
            ),
            child: const Text('open'),
          ),
        ),
      );
      Future<void> tapLogout() async {
        await tester.tap(find.text('Logout'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account Settings'));
      await tester.pumpAndSettle();
      await tapLogout();
      expect(find.text('Log out?'), findsOneWidget);
      expect(find.textContaining('phone numbers'), findsNothing);
      expect(find.textContaining('not saved yet'), findsNothing);
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(state.isLoggedIn, isTrue);
      // A tap beside the question is not a yes either.
      await tapLogout();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(state.isLoggedIn, isTrue);
      expect(find.text('Logout'), findsOneWidget);

      await PlayerPhones.saveNumbers({'p1': '+919800000000'});
      await PlayerPhones.saveUnsent('t1', [
        ContactPlayer(name: 'Ravi', phone: '+919800000001'),
      ]);
      await tapLogout();
      expect(find.textContaining('phone numbers of players'), findsOneWidget);
      expect(find.textContaining('not saved yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(state.isLoggedIn, isFalse);
      expect(find.text('open'), findsOneWidget);
      expect(await PlayerPhones.kept(), (numbers: false, unsent: false));
    });
  });

  testWidgets('choose an avatar as the profile picture', (tester) async {
    final server = FakeServer({
      ..._routes(),
      'PATCH /api/v1/me': {
        'user': {'id': 'u1'},
      },
    });
    await server.run(() async {
      final state = await _open(tester, const ProfileScreen());
      await tester.tap(find.byTooltip('Change profile picture'));
      await tester.pumpAndSettle();
      expect(find.text('Remove picture'), findsNothing);
      await tester.tap(find.text('Choose a cricket avatar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Female'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is CricketerAvatar && w.id == 'female-3',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(CricketerAvatars.label('female-3')), findsOneWidget);
      server.routes['/api/me/cricket-profile'] = {
        'username': 'asha',
        'avatarUrl': publicLink('/avatars/female-3.webp'),
      };
      await tester.tap(find.text('Use this avatar'));
      await tester.pumpAndSettle();
      expect(server.bodies, [
        {'avatarUrl': publicLink('/avatars/female-3.webp')},
      ]);
      expect(state.avatarUrl, publicLink('/avatars/female-3.webp'));
      expect(find.text('Profile picture changed'), findsOneWidget);
      expect(
        tester.widget<CricketerAvatar>(find.byType(CricketerAvatar)).id,
        'female-3',
      );
      // It is still there after the app was closed.
      final again = AppState(state.repository);
      await again.load();
      expect(again.avatarUrl, state.avatarUrl);

      server.routes['PATCH /api/v1/me'] = FakeServer.error(
        500,
        'INTERNAL',
        'x',
      );
      await tester.tap(find.byTooltip('Change profile picture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove picture'));
      await tester.pumpAndSettle();
      expect(state.avatarUrl, isNotEmpty, reason: 'it was not saved');
    });
  });

  test('every avatar the app draws is a picture on the server', () {
    final all = [...CricketerAvatars.male, ...CricketerAvatars.female];
    expect(all.toSet(), hasLength(12));
    for (final id in all) {
      expect(
        File('../backend/public/avatars/$id.webp').existsSync(),
        isTrue,
        reason: id,
      );
      expect(CricketerAvatars.idOf(publicLink('/avatars/$id.webp')), id);
    }
    expect(CricketerAvatars.idOf('https://x.example/avatars/other.webp'), null);
    expect(CricketerAvatars.idOf(''), null);
  });

  testWidgets('an avatar moves only where it should', (tester) async {
    Future<void> show({required bool still}) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: CricketerAvatar('male-1', animate: true),
          ),
        ),
      ),
    );
    await show(still: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await show(still: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);
    // In a list they stay still, which keeps scrolling smooth.
    await tester.pumpWidget(
      MaterialApp(
        home: PersonAvatar(
          name: 'Asha',
          url: publicLink('/avatars/male-1.webp'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('notification switches are kept on the server', (tester) async {
    final server = FakeServer(_routes());
    server.routes['PATCH /api/v1/me/notification-preferences'] = {'ok': true};
    await server.run(() async {
      await _open(tester, const NotificationSettingsScreen());
      bool on(String title) => tester
          .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title))
          .value;
      expect((on('Matches'), on('Teams')), (true, false));
      await tester.tap(find.text('Matches'));
      await tester.pumpAndSettle();
      expect(server.bodies.last, {
        'categories': {'teams': false, 'matches': false},
      });
      await tester.tap(find.text('Also on WhatsApp'));
      await tester.pumpAndSettle();
      expect(server.bodies.last, {'whatsapp': false});
      // Not saved: the switch goes back.
      server.routes['PATCH /api/v1/me/notification-preferences'] =
          FakeServer.error(500, 'INTERNAL', 'x');
      await tester.tap(find.text('Teams'));
      await tester.pumpAndSettle();
      expect(on('Teams'), isFalse);
    });
  });

  testWidgets('deleting the account needs a clear yes', (tester) async {
    final server = FakeServer(_routes());
    server.routes['DELETE /api/v1/me'] = FakeServer.error(
      503,
      'UNAVAILABLE',
      'x',
    );
    await server.run(() async {
      final state = await _open(tester, const DeleteAccountScreen());
      await tester.tap(find.text('Yes, delete my account'));
      await tester.pumpAndSettle();
      expect(server.bodies, isEmpty);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes, delete my account'));
      await tester.pumpAndSettle();
      expect(state.isLoggedIn, isTrue, reason: 'the server did not do it');
      server.routes['DELETE /api/v1/me'] = {'ok': true};
      await tester.tap(find.text('Yes, delete my account'));
      await tester.pumpAndSettle();
      expect(jsonEncode(server.bodies.last), '{"confirm":"DELETE"}');
      expect(state.isLoggedIn, isFalse);
      expect(state.accessToken, isEmpty);
    });
  });

  for (final (size, scale) in [
    (const Size(320, 640), 1.6),
    (const Size(844, 390), 1.3),
  ]) {
    for (final MapEntry(key: name, value: page) in <String, Widget>{
      'settings': const ProfileScreen(),
      'choose avatar': const ChooseAvatarScreen(),
      'notifications': const NotificationSettingsScreen(),
      'delete account': const DeleteAccountScreen(),
      'privacy': InfoScreen.privacy,
    }.entries) {
      testWidgets('$name fits at $size, text x$scale', (tester) async {
        await FakeServer(_routes()).run(() async {
          await _open(tester, page, size: size, scale: scale);
          expect(tester.takeException(), isNull);
          final list = find.byType(Scrollable).first;
          await tester.fling(list, const Offset(0, -900), 2000);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      });
    }
  }
}
