import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../data/guides.dart';
import '../data/highlight_api.dart' show clipTime;
import '../data/screen_awake.dart';
import 'theme.dart';
import 'youtube_player.dart';

/// A guide as a picture with a play button; a tap opens the film.
class GuideFilmCard extends StatelessWidget {
  const GuideFilmCard({
    super.key,
    required this.guide,
    required this.inHindi,
    this.number,
  });

  final Guide guide;
  final bool inHindi;

  /// Such as 01, on pages with more than one film.
  final String? number;

  @override
  Widget build(BuildContext context) {
    final words = guide.words(inHindi: inHindi);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => GuideFilmScreen(guide: guide, inHindi: inHindi),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF0F3D2C), Color(0xFF07130E)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                    ),
                    Image.network(
                      guide.poster,
                      fit: BoxFit.cover,
                      cacheWidth: 900,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                    Center(
                      child: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 36,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Row(
                  children: [
                    if (number case final number?) ...[
                      Text(
                        number,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: AppColors.teal,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            words.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            words.text,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Plays a guide, with its steps to read below.
class GuideFilmScreen extends StatefulWidget {
  const GuideFilmScreen({super.key, required this.guide, this.inHindi = false});

  final Guide guide;
  final bool inHindi;

  @override
  State<GuideFilmScreen> createState() => _GuideFilmScreenState();
}

class _GuideFilmScreenState extends State<GuideFilmScreen> {
  late bool _inHindi = widget.inHindi;
  VideoPlayerController? _video;
  bool _failed = false;
  bool _full = false;

  /// Counts the films opened: only the last one may play.
  int _turn = 0;

  FilmSource get _film => widget.guide.film(inHindi: _inHindi);

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _video?.dispose();
    keepScreenOn(false);
    if (_full) _restoreScreen();
    super.dispose();
  }

  /// Opens the film of the chosen language, at the same place as before.
  Future<void> _open() async {
    final turn = ++_turn;
    bool late() => !mounted || turn != _turn;
    final before = _video;
    final from = before?.value.position;
    setState(() {
      _video = null;
      _failed = false;
    });
    before?.removeListener(_watch);
    await before?.dispose();
    await Guide.load();
    if (late()) return;
    // Now it is known whether the film is somewhere else.
    setState(() {});
    final url = _film.url;
    if (url == null) return;
    final video = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await video.initialize().timeout(const Duration(seconds: 20));
      if (from != null && from < video.value.duration) await video.seekTo(from);
      if (late()) return await video.dispose();
      video.addListener(_watch);
      setState(() => _video = video);
      await video.play();
    } catch (_) {
      if (late()) return await video.dispose().catchError((_) {});
      video.removeListener(_watch);
      setState(() {
        _video = null;
        _failed = true;
      });
      await video.dispose().catchError((_) {});
    }
  }

  bool _awake = false;

  /// The screen stays on while the film plays; a broken film shows a message.
  void _watch() {
    final value = _video?.value;
    if (value == null || !mounted) return;
    if (value.isPlaying != _awake) {
      _awake = value.isPlaying;
      keepScreenOn(_awake);
    }
    if (value.hasError && !_failed) setState(() => _failed = true);
  }

  void _choose(bool inHindi) {
    if (inHindi == _inHindi) return;
    _inHindi = inHindi;
    _open();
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

  Widget _message(String text, {Widget? action}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          ?action,
        ],
      ),
    ),
  );

  Widget _player() {
    final video = _video;
    if (_failed) {
      return _message(
        'The video did not open. The steps are below.',
        action: TextButton(
          onPressed: _open,
          child: const Text('Try again', style: TextStyle(color: Colors.white)),
        ),
      );
    }
    if (_film.youtubeId case final id?) {
      return YouTubePlayer(
        key: ValueKey(id),
        videoId: id,
        autoplay: true,
        onProblem: (_) => setState(() => _failed = true),
      );
    }
    if (video == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    return _FilmControls(
      video: video,
      full: _full,
      onFull: () => _setFull(!_full),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_full) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _setFull(false);
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: AspectRatio(aspectRatio: 16 / 9, child: _player()),
          ),
        ),
      );
    }
    final words = widget.guide.words(inHindi: _inHindi);
    return Scaffold(
      appBar: AppBar(title: Text(words.title)),
      body: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            ColoredBox(
              color: Colors.black,
              child: ConstrainedBox(
                // On its side the phone still shows some of the steps.
                constraints: BoxConstraints(maxHeight: box.maxHeight * 0.65),
                child: Center(
                  heightFactor: 1,
                  child: AspectRatio(aspectRatio: 16 / 9, child: _player()),
                ),
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: false, label: Text('English')),
                          ButtonSegment(value: true, label: Text('हिन्दी')),
                        ],
                        selected: {_inHindi},
                        onSelectionChanged: (choice) => _choose(choice.first),
                      ),
                    ),
                    const SizedBox(height: 16),
                    for (final (i, step) in words.steps.indexed)
                      _StepRow(number: i + 1, step: step),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.step});

  final int number;
  final GuideStep step;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.tealSoft,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.teal,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                step.title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                step.text,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Play, pause, the time line and full screen, over the film.
class _FilmControls extends StatelessWidget {
  const _FilmControls({
    required this.video,
    required this.full,
    required this.onFull,
  });

  final VideoPlayerController video;
  final bool full;
  final VoidCallback onFull;

  void _toggle() {
    if (video.value.isPlaying) {
      video.pause();
    } else {
      if (video.value.isCompleted) video.seekTo(Duration.zero);
      video.play();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: video,
    builder: (context, value, picture) => Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          button: true,
          label: value.isPlaying ? 'Pause' : 'Play',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: picture,
          ),
        ),
        if (!value.isPlaying)
          IgnorePointer(
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  value.isCompleted
                      ? Icons.replay_rounded
                      : Icons.play_arrow_rounded,
                  size: 40,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        Align(
          alignment: Alignment.bottomCenter,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.transparent, Colors.black87],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                children: [
                  Text(
                    clipTime(value.position.inSeconds),
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: VideoProgressIndicator(
                      video,
                      allowScrubbing: true,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      colors: const VideoProgressColors(
                        playedColor: Color(0xFFC6FF2E),
                        bufferedColor: Colors.white38,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    clipTime(value.duration.inSeconds),
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  IconButton(
                    tooltip: full ? 'Leave full screen' : 'Full screen',
                    color: Colors.white,
                    onPressed: onFull,
                    icon: Icon(
                      full
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    child: VideoPlayer(video),
  );
}
