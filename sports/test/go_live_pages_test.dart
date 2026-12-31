import 'dart:async';

import 'package:actiscore/data/guides.dart';
import 'package:actiscore/data/shared_link.dart';
import 'package:actiscore/data/support.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/go_live_camera_screen.dart';
import 'package:actiscore/ui/go_live_capture_screen.dart';
import 'package:actiscore/ui/go_live_parts.dart';
import 'package:actiscore/ui/go_live_phone_screen.dart';
import 'package:actiscore/ui/guide_film.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/youtube_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'helpers/fake_server.dart';
import 'helpers/fake_video.dart';

const _launcher = MethodChannel('plugins.flutter.io/url_launcher');
const _screen = MethodChannel('actiscore/screen');

Map<String, Object?> _routes() => {
  '/api/health': {'ok': true},
  '/api/state': sampleState('Demo Cup'),
  '/api/live': <Object?>[],
  '/api/v1/support': {'email': 'help@example.com', 'phone': '+919800000000'},
  '/api/v1/guides': {'items': <Object?>[]},
};

Future<void> _open(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(390, 850),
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
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await _wait(tester);
}

/// The films and the carousel never rest, so the tests wait for a while.
Future<void> _wait(WidgetTester tester, [int times = 6]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _show(WidgetTester tester, Finder what) async {
  await tester.scrollUntilVisible(
    what,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(what.first), alignment: 0.5);
  await _wait(tester, 2);
}

/// Closes the page, so that nothing is left running.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _wait(tester, 2);
}

void main() {
  late FakeVideo video;
  late List<String> launched;
  late List<Object?> awake;

  setUp(() {
    Guide.reset();
    SupportContact.reset();
    video = FakeVideo();
    VideoPlayerPlatform.instance = video;
    launched = [];
    awake = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_launcher, (call) async {
      if (call.method == 'launch') launched.add('${call.arguments['url']}');
      return true;
    });
    messenger.setMockMethodCallHandler(_screen, (call) async {
      awake.add(call.arguments);
      return null;
    });
  });

  test('every guide has its words in both languages', () {
    for (final guide in Guide.values) {
      expect(guide.english.steps, hasLength(guide.hindi.steps.length));
      expect(guide.english.steps.length, greaterThan(3));
      expect(guide.film(inHindi: false).url, endsWith('/${guide.id}-en.mp4'));
      expect(guide.film(inHindi: true).url, endsWith('/${guide.id}-hi.mp4'));
      expect(guide.poster, publicLink('/guides/${guide.id}.webp'));
    }
  });

  testWidgets('the pictures of the pages are in the app', (tester) async {
    for (final name in [
      'mobile', 'camera', 'capture', //
      'look-watch', 'look-home', 'look-clips',
      for (final picture in overlayPictures)
        picture.asset.split('/').last.split('.').first,
    ]) {
      final bytes = await rootBundle.load('assets/live/$name.webp');
      expect(bytes.lengthInBytes, greaterThan(5000), reason: name);
    }
  });

  for (final (name, page) in <(String, Widget)>[
    ('phone', const GoLivePhoneScreen()),
    ('camera', const GoLiveCameraScreen()),
    ('capture', const GoLiveCaptureScreen()),
    ('film', const GuideFilmScreen(guide: Guide.goLive)),
  ]) {
    for (final (size, scale) in const [
      (Size(320, 568), 1.6),
      (Size(390, 850), 1.0),
      (Size(850, 390), 1.0),
    ]) {
      testWidgets('the $name page fits ${size.width.round()} × '
          '${size.height.round()} with text × $scale', (tester) async {
        await FakeServer(_routes()).run(() async {
          await _open(tester, page, size: size, scale: scale);
          expect(tester.takeException(), isNull);
          final list = find.byType(ListView).first;
          for (var i = 0; i < 14; i++) {
            await tester.drag(list, const Offset(0, -260), warnIfMissed: false);
            await _wait(tester, 1);
            expect(tester.takeException(), isNull);
          }
          await _close(tester);
        });
      });
    }
  }

  testWidgets('the phone page has the guide, the needs and the questions', (
    tester,
  ) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const GoLivePhoneScreen());
      expect(find.text('Your guide to going live'), findsOneWidget);
      expect(find.text('01'), findsOneWidget);
      expect(find.text('How to go live?'), findsOneWidget);

      await _show(tester, find.text('How to add live streamers?'));
      await _show(tester, find.text('All you need is'));
      await _show(tester, find.text('How does it look?'));
      await _show(tester, find.text('Do I need a YouTube channel?'));
      expect(find.textContaining('at least 50 subscribers'), findsNothing);
      await tester.tap(find.text('Do I need a YouTube channel?'));
      await _wait(tester);
      expect(find.textContaining('at least 50 subscribers'), findsOneWidget);

      await _show(tester, find.text('help@example.com'));
      await tester.tap(find.text('help@example.com'));
      await _wait(tester);
      expect(launched.single, startsWith('mailto:help@example.com'));
      await _close(tester);
    });
  });

  testWidgets('in Hindi the titles and the films are Hindi', (tester) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const GoLivePhoneScreen());
      await tester.tap(find.text('Watch in Hindi · हिन्दी'));
      await _wait(tester, 2);
      expect(find.text('How to go live?'), findsNothing);
      await _show(tester, find.text('लाइव कैसे जाएँ?'));
      await tester.tap(find.text('लाइव कैसे जाएँ?'));
      await _wait(tester);
      expect(video.opened.single, publicLink('/guides/go-live-hi.mp4'));
      expect(video.playing, {0});
      expect(find.text('एक फ़ोन पर स्कोरिंग करें'), findsOneWidget);
      await _close(tester);
      expect(video.alive, isEmpty);
    });
  });

  testWidgets('Start streaming shows YouTube first, then the match', (
    tester,
  ) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const GoLivePhoneScreen());
      await tester.tap(find.text('Start streaming'));
      await _wait(tester);
      await tester.tap(find.text('Go live in YouTube'));
      await _wait(tester);
      expect(launched.single, 'https://www.youtube.com/');
      // The sheet is still there when the person comes back with the link.
      await tester.tap(find.text('Link it to your match'));
      await _wait(tester, 12);
      expect(tester.takeException(), isNull);
      expect(find.text('Go live in YouTube'), findsNothing);
      expect(find.byType(GoLivePhoneScreen), findsNothing);
      await _close(tester);
    });
  });

  testWidgets('the camera page starts streaming with OBS', (tester) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const GoLiveCameraScreen());
      expect(find.text('ActiScore Ticker'), findsOneWidget);
      await tester.tap(find.text('Start streaming'));
      await _wait(tester, 12);
      expect(find.text('OBS Operator'), findsOneWidget);
      await _close(tester);
    });
  });

  testWidgets('the capture page has the set up film', (tester) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const GoLiveCaptureScreen());
      expect(find.text('Features that matter'), findsOneWidget);
      await _show(tester, find.text('Designed for everyone'));
      await _show(tester, find.text('How to install'));
      await _show(tester, find.text('Set up'));
      await tester.tap(find.text('Set up'));
      await _wait(tester);
      expect(video.opened.single, publicLink('/guides/capture-setup-en.mp4'));
      expect(find.text('Connect the camera'), findsOneWidget);
      await _close(tester);
    });
  });

  testWidgets('the film keeps its place in the other language', (tester) async {
    await FakeServer(_routes()).run(() async {
      await _open(tester, const GuideFilmScreen(guide: Guide.goLive));
      expect(video.playing, {0});
      expect(awake.last, true);
      video.positions[0] = const Duration(seconds: 12);
      await _wait(tester, 8);
      expect(find.text('0:12'), findsOneWidget);
      expect(find.text('0:43'), findsOneWidget);

      await tester.tap(find.text('हिन्दी'));
      await _wait(tester);
      expect(video.opened.last, publicLink('/guides/go-live-hi.mp4'));
      expect(video.positions[1], const Duration(seconds: 12));
      expect(video.playing, {1});
      expect(video.alive, {1});

      // A tap on the picture pauses, and the phone may switch its screen off.
      await tester.tapAt(tester.getCenter(find.byType(AspectRatio).first));
      await _wait(tester);
      expect(video.playing, isEmpty);
      expect(awake.last, false);
      await _close(tester);
    });
  });

  testWidgets('quick changes of the language leave one film', (tester) async {
    await FakeServer(_routes()).run(() async {
      final ready = Completer<void>();
      video.wait = ready.future;
      await _open(tester, const GuideFilmScreen(guide: Guide.goLive));
      await tester.tap(find.text('हिन्दी'));
      await _wait(tester, 2);
      await tester.tap(find.text('English'));
      await _wait(tester, 2);
      expect(video.opened, hasLength(3));
      ready.complete();
      await _wait(tester);
      expect(video.alive, {2});
      expect(video.playing, {2});
      expect(video.opened.last, endsWith('go-live-en.mp4'));
      await _close(tester);
      expect(video.alive, isEmpty);
      expect(awake.last, false);
    });
  });

  testWidgets('a film that does not open can be tried again', (tester) async {
    await FakeServer(_routes()).run(() async {
      video.broken = (_) => true;
      await _open(tester, const GuideFilmScreen(guide: Guide.addStreamers));
      expect(tester.takeException(), isNull);
      expect(
        find.text('The video did not open. The steps are below.'),
        findsOneWidget,
      );
      expect(find.text('Open your tournament'), findsOneWidget);
      video.broken = (_) => false;
      await tester.tap(find.text('Try again'));
      await _wait(tester);
      expect(find.textContaining('did not open'), findsNothing);
      expect(video.playing, {1});
      await _close(tester);
    });
  });

  testWidgets('the server can give another film', (tester) async {
    final server = FakeServer({
      ..._routes(),
      '/api/v1/guides': {
        'items': [
          {
            'id': 'go-live',
            'en': {'url': 'https://films.example.com/a.mp4'},
            'hi': {'youtubeId': 'aaaaaaaaaaa'},
          },
          {'id': 'unknown'},
          'nonsense',
        ],
      },
    });
    await server.run(() async {
      await _open(tester, const GuideFilmScreen(guide: Guide.goLive));
      expect(video.opened, ['https://films.example.com/a.mp4']);
      expect(server.count('/api/v1/guides'), 1);
      expect(Guide.goLive.film(inHindi: true).youtubeId, 'aaaaaaaaaaa');
      expect(
        Guide.addStreamers.film(inHindi: true).url,
        publicLink('/guides/add-streamers-hi.mp4'),
      );
      await _close(tester);
    });
    expect(find.byType(YouTubePlayer), findsNothing);
  });

  testWidgets('without an answer from the server the usual films stay', (
    tester,
  ) async {
    final server = FakeServer({..._routes(), '/api/v1/guides': null});
    await server.run(() async {
      await _open(tester, const GuideFilmScreen(guide: Guide.goLive));
      expect(video.opened, [publicLink('/guides/go-live-en.mp4')]);
      expect(video.playing, {0});
      await _close(tester);
    });
  });
}
