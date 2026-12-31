import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/match_video.dart';
import 'package:actiscore/ui/live_videos.dart';
import 'package:actiscore/ui/match_video_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/video_link_screen.dart';
import 'package:actiscore/ui/youtube_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _a = 'aaaaaaaaaaa';
const _b = 'bbbbbbbbbbb';

MatchVideo _video(String id, {String status = 'live', int version = 1}) =>
    MatchVideo(
      matchId: '1',
      title: 'Tigers vs Lions',
      provider: 'youtube',
      playbackUrl: youtubeWatchUrl(id),
      videoId: id,
      status: status,
      version: version,
    );

const _score = RemoteLive(
  matchId: '1',
  teamA: 'Tigers',
  teamB: 'Lions',
  battingTeamId: 't',
  runs: 42,
  wickets: 3,
  overs: '5.2',
  runRate: 7.88,
);

/// Answers like the server, without one.
class _FakeApi extends MatchVideoApi {
  _FakeApi({this.video, this.canManage = true});

  MatchVideo? video;
  final bool canManage;
  final saved = <Map<String, Object?>>[];

  @override
  Future<MatchVideoState> load(String matchId) async =>
      (video: video, canManage: canManage);

  @override
  Future<MatchVideoState> save(
    String matchId, {
    required int version,
    String? url,
    String? state,
  }) async {
    saved.add({'match': matchId, 'version': version, 'url': url, 'state': state});
    if (version != (video?.version ?? 0)) {
      throw const ApiException(
        'Someone else changed this video link. Check it and try again.',
        code: 'STREAM_CHANGED',
      );
    }
    video = _video(
      url == null ? video!.videoId! : youtubeVideoId(url)!,
      status: state ?? video?.status ?? 'scheduled',
      version: version + 1,
    );
    return (video: video, canManage: canManage);
  }
}

Future<void> _pump(WidgetTester tester, Widget page) async {
  await tester.binding.setSurfaceSize(const Size(430, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(theme: AppTheme.build(), home: page));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// The LIVE dot never stops moving, so pumpAndSettle would wait for ever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Widget _player(String id, ValueChanged<String> onProblem) => TextButton(
  onPressed: () => onProblem(youtubeProblem('150')),
  child: Text('player $id'),
);

void main() {
  test('reads the id of one YouTube video and nothing else', () {
    for (final link in [
      'https://www.youtube.com/watch?v=$_a&t=5',
      'https://youtube.com/live/$_a?si=x',
      'https://youtu.be/$_a?si=x',
      'm.youtube.com/watch?v=$_a',
      ' youtu.be/$_a ',
    ]) {
      expect(youtubeVideoId(link), _a, reason: link);
    }
    for (final link in [
      '',
      _a,
      'http://youtu.be/$_a',
      'https://youtube.com.evil.com/watch?v=$_a',
      'https://www.youtube.com/playlist?list=PL1',
      'https://www.youtube.com/@club/live',
      'https://youtu.be/$_a/more',
      'Watch https://youtu.be/$_a now',
      'https://www.youtube.com/watch?v=$_a"><script>',
    ]) {
      expect(youtubeVideoId(link), isNull, reason: link);
    }
  });

  testWidgets('shows the video of the match and keeps the score going', (
    tester,
  ) async {
    var current = _video(_a);
    await _pump(
      tester,
      MatchVideoScreen(
        matchId: '1',
        title: 'Tigers vs Lions',
        video: current,
        player: _player,
        loadVideo: () async => current,
        loadLive: () async => [_score],
      ),
    );
    expect(find.text('player $_a'), findsOneWidget);
    expect(find.text('42/3  (5.2 ov)'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);

    // The player reports an error: the score stays, YouTube can be opened.
    await tester.tap(find.text('player $_a'));
    await tester.pump();
    expect(find.text('player $_a'), findsNothing);
    expect(
      find.text('The channel does not allow this video outside YouTube.'),
      findsOneWidget,
    );
    expect(find.text('42/3  (5.2 ov)'), findsOneWidget);
    expect(find.text('Open in YouTube'), findsOneWidget);

    // The organiser replaces the link: the new video starts by itself.
    current = _video(_b, version: 2);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(find.text('player $_b'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('batters, bowler and target follow every ball', (tester) async {
    RemoteLive after(int runs, int balls) => RemoteLive(
      matchId: '1',
      teamA: 'Tigers',
      teamB: 'Lions',
      battingTeamId: 't',
      battingTeam: 'Tigers',
      runs: runs,
      wickets: 0,
      overs: '0.$balls',
      runRate: runs * 6 / balls,
      batters: [
        LiveBatter(
          name: 'Asha',
          runs: runs,
          balls: balls,
          strikeRate: runs * 100 / balls,
          onStrike: true,
        ),
      ],
      bowler: LiveBowler(
        name: 'Bala',
        overs: '0.$balls',
        runs: runs,
        wickets: 0,
        economy: runs * 6 / balls,
      ),
      thisOver: const ['4'],
      runsNeeded: 20 - runs,
      ballsLeft: 12 - balls,
    );
    var live = after(4, 1);
    await _pump(
      tester,
      MatchVideoScreen(
        matchId: '1',
        title: 'Tigers vs Lions',
        video: _video(_a),
        player: _player,
        loadVideo: () async => _video(_a),
        loadLive: () async => [live],
      ),
    );
    expect(find.text('Tigers batting'), findsOneWidget);
    expect(find.text('Asha *'), findsOneWidget);
    expect(find.text('SR 400.0'), findsOneWidget);
    expect(find.text('0/4 (0.1)'), findsOneWidget);
    expect(find.text('This over: 4'), findsOneWidget);
    expect(find.textContaining('Need 16 runs from 11 balls.'), findsOneWidget);

    live = after(5, 2);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('5/0  (0.2 ov)'), findsOneWidget);
    expect(find.text('5 (2)'), findsOneWidget);
    expect(find.text('SR 250.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a video there is only the score', (tester) async {
    await _pump(
      tester,
      MatchVideoScreen(
        matchId: '1',
        title: 'Tigers vs Lions',
        player: _player,
        loadVideo: () async => null,
        loadLive: () async => [_score],
      ),
    );
    expect(find.textContaining('There is no video'), findsOneWidget);
    expect(find.text('Open in YouTube'), findsNothing);
    expect(find.text('42/3  (5.2 ov)'), findsOneWidget);
  });

  testWidgets('the organiser saves a link, marks it live and ends it', (
    tester,
  ) async {
    final api = _FakeApi();
    await _pump(
      tester,
      VideoLinkScreen(
        matchId: '1',
        title: 'Tigers vs Lions',
        api: api,
        player: _player,
      ),
    );
    await tester.enterText(find.byType(TextField), 'https://vimeo.com/1');
    await tester.tap(find.text('Save for later'));
    await tester.pump();
    expect(find.textContaining('Paste the share link of one'), findsOneWidget);
    expect(api.saved, isEmpty);

    await tester.enterText(find.byType(TextField), 'https://youtu.be/$_a?si=x');
    await tester.pump();
    await tester.tap(find.text('Preview'));
    await tester.pump();
    expect(find.text('player $_a'), findsOneWidget);

    await tester.ensureVisible(find.text('Save for later'));
    await tester.tap(find.text('Save for later'));
    await _settle(tester);
    expect(find.textContaining('even if it is unlisted'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(api.saved.single, {
      'match': '1',
      'version': 0,
      'url': youtubeWatchUrl(_a),
      'state': 'scheduled',
    });
    expect(find.text('NOT LIVE YET'), findsOneWidget);

    await tester.tap(find.text('Mark as live'));
    await _settle(tester);
    expect(api.saved.last['version'], 1);
    expect(find.text('LIVE'), findsOneWidget);

    await tester.tap(find.text('End video'));
    await _settle(tester);
    await tester.tap(find.text('End video').last);
    await _settle(tester);
    expect(find.text('ENDED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one tap saves the link and shows the match as live', (
    tester,
  ) async {
    final api = _FakeApi();
    await _pump(
      tester,
      VideoLinkScreen(matchId: '1', title: 'Tigers vs Lions', api: api, player: _player),
    );
    await tester.enterText(find.byType(TextField), 'https://youtube.com/live/$_a?feature=share');
    await tester.pump();
    await tester.tap(find.text('Go live now'));
    await _settle(tester);
    await tester.tap(find.text('Go live'));
    await _settle(tester);
    expect(api.saved.single, {
      'match': '1',
      'version': 0,
      'url': youtubeWatchUrl(_a),
      'state': 'live',
    });
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('End video'), findsOneWidget);
  });

  testWidgets('a match with a live video can be watched, and only that one', (
    tester,
  ) async {
    LiveVideos.clear();
    LiveVideos.load = () async => [_video(_a)];
    addTearDown(() {
      LiveVideos.load = const MatchVideoApi().live;
      LiveVideos.clear();
    });
    await _pump(
      tester,
      const Scaffold(
        body: Column(
          children: [WatchLiveButton(matchId: '1'), WatchLiveButton(matchId: '2')],
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('Watch live'), findsOneWidget);
  });

  testWidgets('a change made on another phone is shown, not overwritten', (
    tester,
  ) async {
    final api = _FakeApi(video: _video(_a, status: 'scheduled'));
    await _pump(
      tester,
      VideoLinkScreen(matchId: '1', title: 'Tigers vs Lions', api: api),
    );
    api.video = _video(_b, version: 5);
    await tester.tap(find.text('Mark as live'));
    await _settle(tester);
    expect(find.textContaining('Someone else changed'), findsOneWidget);
    expect(find.text(youtubeWatchUrl(_b)), findsOneWidget);
  });

  testWidgets('others are told who can add the video', (tester) async {
    await _pump(
      tester,
      VideoLinkScreen(
        matchId: '1',
        title: 'Tigers vs Lions',
        api: _FakeApi(canManage: false),
      ),
    );
    expect(find.text('Only the organiser can add a video'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
