import 'package:flutter/material.dart';

import '../data/match_video.dart';
import 'match_video_screen.dart';
import 'poll_while_visible.dart';
import 'theme.dart';

/// The matches people can watch now. Every page that shows a live match uses
/// this one list, so it is read once however many of them are open.
abstract final class LiveVideos {
  /// By match id.
  static final ValueNotifier<Map<String, MatchVideo>> now = ValueNotifier(
    const {},
  );

  /// Replaced in tests, which have no server.
  static Future<List<MatchVideo>> Function() load = const MatchVideoApi().live;

  static DateTime _loadedAt = DateTime(0);
  static Future<void>? _loading;

  static Future<void> refresh({bool force = false}) {
    if (!force &&
        DateTime.now().difference(_loadedAt) < const Duration(seconds: 10)) {
      return Future.value();
    }
    return _loading ??= _read().whenComplete(() => _loading = null);
  }

  static Future<void> _read() async {
    try {
      final videos = await load();
      _loadedAt = DateTime.now();
      now.value = {
        for (final video in videos)
          if (video.matchId case final id?) id: video,
      };
    } catch (_) {
      // The pages work without videos; the next round asks again.
    }
  }

  static void clear() {
    _loadedAt = DateTime(0);
    now.value = const {};
  }
}

/// Builds with the videos that are live now and asks again every 20 seconds
/// while the page can be seen.
class LiveVideosBuilder extends StatefulWidget {
  const LiveVideosBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, Map<String, MatchVideo> videos)
  builder;

  @override
  State<LiveVideosBuilder> createState() => _LiveVideosBuilderState();
}

class _LiveVideosBuilderState extends State<LiveVideosBuilder>
    with PollWhileVisible {
  @override
  Duration get pollEvery => const Duration(seconds: 20);

  @override
  Future<void> poll() async {
    // Tabs that are not shown stay quiet too.
    if (!TickerMode.valuesOf(context).enabled) return;
    await LiveVideos.refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) LiveVideos.refresh();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: LiveVideos.now,
    builder: (context, videos, _) => widget.builder(context, videos),
  );
}

/// A small sign on a match that has a live video.
class VideoTag extends StatelessWidget {
  const VideoTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
    decoration: BoxDecoration(
      color: AppColors.liveRed,
      borderRadius: BorderRadius.circular(AppRadii.full),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.play_arrow_rounded, size: 13, color: Colors.white),
        SizedBox(width: 1),
        Text(
          'WATCH',
          style: TextStyle(
            fontSize: 9.5,
            height: 1.2,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ],
    ),
  );
}

/// "Watch live" for one match; nothing while the match has no live video.
class WatchLiveButton extends StatelessWidget {
  const WatchLiveButton({
    super.key,
    required this.matchId,
    this.padding = EdgeInsets.zero,
  });

  final String matchId;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LiveVideosBuilder(
    builder: (context, videos) {
      final video = videos[matchId];
      if (video == null) return const SizedBox.shrink();
      return Padding(
        padding: padding,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.liveRed,
            foregroundColor: Colors.white,
          ),
          onPressed: () => openMatchVideo(context, video),
          icon: const Icon(Icons.play_circle_fill_rounded, size: 20),
          label: const Text('Watch live'),
        ),
      );
    },
  );
}
