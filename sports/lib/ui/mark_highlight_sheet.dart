import 'package:flutter/material.dart';

import '../data/highlight_api.dart';
import 'clip_times.dart';
import 'highlight_widgets.dart';
import 'theme.dart';

/// What the scorer chose. The clip starts [leadSeconds] before the ball was
/// entered and is [clipSeconds] long.
typedef MarkedMoment = ({
  HighlightEvent event,
  Named player,
  int leadSeconds,
  int clipSeconds,
});

/// Marks the last ball while scoring. Everything is filled in already, so one
/// tap saves it.
class MarkHighlightSheet extends StatefulWidget {
  const MarkHighlightSheet({
    super.key,
    required this.event,
    required this.player,
    required this.where,
    required this.scoredAt,
    required this.loadPlayers,
    required this.loadMatch,
  });

  final HighlightEvent? event;
  final Named player;

  /// Such as "Over 4.3 · Lions 45/2".
  final String where;

  /// When the ball was entered, on this phone's clock.
  final DateTime? scoredAt;
  final Future<List<Named>> Function() loadPlayers;
  final Future<MatchHighlights> Function() loadMatch;

  @override
  State<MarkHighlightSheet> createState() => _MarkHighlightSheetState();
}

class _MarkHighlightSheetState extends State<MarkHighlightSheet> {
  late HighlightEvent? _event = widget.event;
  late Named _player = widget.player;

  /// Seconds from the ball; the same as on the server.
  int _start = -12;
  int _end = 8;

  /// The second of the video in which the ball was entered.
  int? _into;

  /// Null until the server has answered.
  bool? _hasVideo;

  @override
  void initState() {
    super.initState();
    _findVideo();
  }

  Future<void> _findVideo() async {
    try {
      final match = await widget.loadMatch();
      if (!mounted) return;
      final video =
          match.videos.where((video) => video.startKnown).firstOrNull ??
          match.videos.firstOrNull;
      final at = widget.scoredAt;
      setState(() {
        _hasVideo = video != null;
        _into = at == null
            ? null
            : video?.secondAt(at.millisecondsSinceEpoch + match.serverAhead);
      });
    } catch (_) {
      // Marking works without knowing the place in the video.
    }
  }

  String _time(int second) {
    if (_into case final into?) {
      return clipTime(into + second < 0 ? 0 : into + second);
    }
    return second == 0
        ? '0 s'
        : '${second < 0 ? '−' : '+'}${second.abs()} s';
  }

  String _note(int second) => second == 0
      ? 'when you entered the ball'
      : '${second.abs()} s ${second < 0 ? 'before' : 'after'} the ball';

  @override
  Widget build(BuildContext context) {
    final event = _event;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MomentBanner(
                    event: event,
                    title: _player.name,
                    text: widget.where,
                  ),
                  const SizedBox(height: 14),
                  HighlightWhat(
                    event: event,
                    player: _player,
                    loadPlayers: widget.loadPlayers,
                    onEvent: (event) => setState(() => _event = event),
                    onPlayer: (player) => setState(() => _player = player),
                  ),
                  const SizedBox(height: 14),
                  ClipTimes(
                    start: _start,
                    end: _end,
                    from: -60,
                    to: 30,
                    lowest: -ClipTimes.longest,
                    latestStart: 0,
                    ball: 0,
                    timeOf: _time,
                    noteOf: _note,
                    onChanged: (start, end) => setState(() {
                      _start = start;
                      _end = end;
                    }),
                  ),
                  if (_into == null && _hasVideo != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 17,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _hasVideo!
                                  ? 'The clip is kept. Set the time of one '
                                        'ball in the video, the others follow.'
                                  : 'This match has no video yet. The clip is '
                                        'kept, and shows when you add the '
                                        'YouTube link.',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: FilledButton.icon(
              onPressed: event == null
                  ? null
                  : () => Navigator.pop<MarkedMoment>(context, (
                      event: event,
                      player: _player,
                      leadSeconds: -_start,
                      clipSeconds: _end - _start,
                    )),
              icon: const Icon(Icons.star_rounded, size: 20),
              label: const Text('Mark highlight'),
            ),
          ),
        ],
      ),
    );
  }
}
