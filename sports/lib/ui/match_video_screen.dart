import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../data/match_video.dart';
import 'match_center_screen.dart';
import 'stream_player_screen.dart';
import 'theme.dart';
import 'widgets.dart';
import 'youtube_player.dart';

typedef VideoPlayerBuilder =
    Widget Function(String videoId, ValueChanged<String> onProblem);

/// Opens [video]: YouTube with the score below it, any other stream in the
/// plain player.
void openMatchVideo(BuildContext context, MatchVideo video) {
  final matchId = video.matchId;
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => video.videoId != null && matchId != null
          ? MatchVideoScreen(matchId: matchId, title: video.title, video: video)
          : StreamPlayerScreen(
              title: video.title,
              live: video.isLive,
              url: video.playbackUrl,
            ),
    ),
  );
}

/// The video of one match with its live score. The score has its own timer, so
/// it goes on while the video loads, stops or fails.
class MatchVideoScreen extends StatefulWidget {
  const MatchVideoScreen({
    super.key,
    required this.matchId,
    required this.title,
    this.video,
    this.player,
    this.loadVideo,
    this.loadLive,
  });

  final String matchId;
  final String title;
  final MatchVideo? video;

  /// Replaced in tests, which have no web view and no server.
  final VideoPlayerBuilder? player;
  final Future<MatchVideo?> Function()? loadVideo;
  final Future<List<RemoteLive>> Function()? loadLive;

  @override
  State<MatchVideoScreen> createState() => _MatchVideoScreenState();
}

class _MatchVideoScreenState extends State<MatchVideoScreen> {
  final _playerKey = GlobalKey();
  late MatchVideo? _video = widget.video;
  RemoteLive? _live;
  String? _problem;
  bool _full = false;

  /// Another page is on top, so the video must be silent.
  bool _away = false;
  int _attempt = 0;
  Timer? _scoreTimer;
  Timer? _videoTimer;

  @override
  void initState() {
    super.initState();
    _loadScore();
    _loadVideo();
    _scoreTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _loadScore(),
    );
    _videoTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _loadVideo(),
    );
  }

  @override
  void dispose() {
    _scoreTimer?.cancel();
    _videoTimer?.cancel();
    if (_full) _restoreScreen();
    super.dispose();
  }

  Future<void> _loadScore() async {
    try {
      final all = await (widget.loadLive ?? ApiClient().live)();
      if (!mounted) return;
      final found = all.where((m) => m.matchId == widget.matchId).firstOrNull;
      // An empty answer can be a lost connection: keep the last score.
      if (found != null) setState(() => _live = found);
    } catch (_) {
      // The next tick tries again.
    }
  }

  /// The organiser may replace or end the video while people watch.
  Future<void> _loadVideo() async {
    try {
      final next =
          await (widget.loadVideo?.call() ??
              const MatchVideoApi()
                  .load(widget.matchId)
                  .then((state) => state.video));
      if (!mounted || next == null) return;
      setState(() {
        if (next.videoId != _video?.videoId) _problem = null;
        _video = next;
      });
    } catch (_) {
      // Keep showing what is there.
    }
  }

  void _restoreScreen() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void _setFull(bool full) {
    if (full) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      _restoreScreen();
    }
    setState(() => _full = full);
  }

  void _retry() => setState(() {
    _problem = null;
    _attempt++;
  });

  Future<void> _openScorecard() async {
    setState(() => _away = true);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MatchCenterScreen(matchId: widget.matchId),
      ),
    );
    if (mounted) setState(() => _away = false);
  }

  Widget _player(String videoId) {
    final builder =
        widget.player ??
        (id, onProblem) => YouTubePlayer(videoId: id, onProblem: onProblem);
    return KeyedSubtree(
      // Same key in both layouts: turning the phone must not restart the video.
      key: _playerKey,
      child: KeyedSubtree(
        key: ValueKey(_attempt),
        child: builder(videoId, (problem) {
          if (mounted) setState(() => _problem = problem);
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final videoId = _problem == null && !_away ? video?.videoId : null;
    if (_full && videoId != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _setFull(false);
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Row(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: _player(videoId),
                  ),
                ),
              ),
              SafeArea(
                left: false,
                child: SizedBox(
                  width: 84,
                  child: Column(
                    children: [
                      IconButton(
                        tooltip: 'Leave full screen',
                        color: Colors.white,
                        onPressed: () => _setFull(false),
                        icon: const Icon(Icons.fullscreen_exit_rounded),
                      ),
                      const Spacer(),
                      if (_live case final live?) _sideScore(live),
                      const Spacer(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (video != null && video.isLive)
            Padding(
              padding: EdgeInsets.only(right: 12),
              child: Center(
                child: Pill(text: 'LIVE', color: AppColors.red, dot: true),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          if (videoId != null)
            AspectRatio(aspectRatio: 16 / 9, child: _player(videoId))
          else
            _noVideo(),
          if (video?.videoId != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: () => openInYouTube(context, video!.videoId!),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open in YouTube'),
                  ),
                  if (videoId != null)
                    TextButton.icon(
                      onPressed: () => _setFull(true),
                      icon: const Icon(Icons.fullscreen_rounded, size: 20),
                      label: const Text('Full screen'),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: _score(scheme),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton.icon(
              onPressed: _openScorecard,
              icon: const Icon(Icons.scoreboard_outlined, size: 18),
              label: const Text('Open scorecard'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noVideo() {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 34),
      child: Column(
        children: [
          const Icon(Icons.videocam_off_rounded, color: Colors.white70, size: 38),
          const SizedBox(height: 12),
          Text(
            _problem ??
                (_away
                    ? 'The video is paused.'
                    : 'There is no video for this match. You can follow the '
                          'score here.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }

  /// Next to the video in full screen: YouTube allows nothing on top of it.
  Widget _sideScore(RemoteLive live) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Column(
      children: [
        Text(
          live.score,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          '${live.overs} ov',
          style: const TextStyle(color: Colors.white70, fontSize: 12.5),
        ),
        if (live.runsNeeded case final needed?)
          Text(
            'Need $needed\noff ${live.ballsLeft}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
      ],
    ),
  );

  /// Batters with runs, balls and strike rate, the bowler, and this over.
  List<Widget> _details(RemoteLive live, ColorScheme scheme) {
    final muted = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    Widget row(String name, String figures, String rate, {bool strong = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
              Text(
                figures,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Text(rate, style: muted),
            ],
          ),
        );
    return [
      if (live.batters.isNotEmpty || live.bowler != null)
        const Divider(height: 22),
      for (final batter in live.batters)
        row(
          batter.onStrike ? '${batter.name} *' : batter.name,
          '${batter.runs} (${batter.balls})',
          'SR ${batter.strikeRate.toStringAsFixed(1)}',
          strong: batter.onStrike,
        ),
      if (live.bowler case final bowler?) ...[
        const SizedBox(height: 6),
        row(
          bowler.name,
          '${bowler.wickets}/${bowler.runs} (${bowler.overs})',
          'Econ ${bowler.economy.toStringAsFixed(1)}',
        ),
      ],
      if (live.thisOver.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('This over: ${live.thisOver.join('  ')}', style: muted),
      ],
    ];
  }

  Widget _score(ColorScheme scheme) {
    final live = _live;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: live == null
          ? Text(
              'The live score appears here while the match is being scored.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${live.teamA} vs ${live.teamB}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                if (live.battingTeam.isNotEmpty)
                  Text(
                    '${live.battingTeam} batting',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                Text(
                  '${live.score}  (${live.overs} ov)',
                  style: const TextStyle(
                    fontFamily: AppFonts.mono,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    'Run rate ${live.runRate.toStringAsFixed(2)}.',
                    if (live.runsNeeded case final needed?)
                      'Need $needed runs from ${live.ballsLeft} balls.',
                    if (_video?.isLive ?? false)
                      'The video runs a little behind the score.',
                  ].join(' '),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                ..._details(live, scheme),
              ],
            ),
    );
  }
}
