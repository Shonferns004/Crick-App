import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'live_videos.dart';
import 'match_center_screen.dart';
import 'match_video_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Live ticker fed by the Express backend (`GET /api/live`).
/// Renders nothing when the backend is not configured or unreachable, so the
/// offline app never shows a broken strip.
class LiveStrip extends StatefulWidget {
  const LiveStrip({super.key, this.onTap});

  final void Function(RemoteLive match)? onTap;

  @override
  State<LiveStrip> createState() => _LiveStripState();
}

class _LiveStripState extends State<LiveStrip> {
  final _client = ApiClient();
  List<RemoteLive> _matches = [];
  Timer? _timer;
  bool _visible = false;

  /// False while another tab or page covers this one: nothing is fetched then.
  bool _onScreen = false;
  int _seenRevision = -1;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_onScreen && appInFront()) _refresh();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final revision = AppScope.of(context).backendRevision;
    final onScreen = TickerMode.valuesOf(context).enabled;
    if (onScreen && (!_onScreen || revision != _seenRevision)) {
      _seenRevision = revision;
      _refresh();
    }
    _onScreen = onScreen;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final matches = await _client.live();
    if (!mounted) return;
    setState(() {
      _matches = matches;
      _visible = matches.isNotEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
            child: Row(
              children: [
                const PulseDot(),
                const SizedBox(width: 6),
                Text(
                  'LIVE NOW',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_matches.length} match${_matches.length == 1 ? '' : 'es'}',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 74,
            child: LiveVideosBuilder(builder: (context, videos) => ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _matches.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final m = _matches[i];
                final video = videos[m.matchId];
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    if (widget.onTap != null) {
                      widget.onTap!(m);
                    } else if (video != null) {
                      openMatchVideo(context, video);
                    } else {
                      showModalBottomSheet<void>(
                        context: context,
                        showDragHandle: true,
                        isScrollControlled: true,
                        builder: (_) => SafeArea(
                          top: false,
                          child: _RemoteMatchSheet(match: m),
                        ),
                      );
                    }
                  },
                  child: Container(
                    width: 216,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: AppColors.red,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${m.teamA} v ${m.teamB}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            if (video != null) ...const [
                              SizedBox(width: 6),
                              VideoTag(),
                            ],
                          ],
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              m.score,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                height: 1,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '(${m.overs})',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'RR ${m.runRate.toStringAsFixed(1)}',
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            )),
          ),
        ],
      ),
    );
  }
}

class _RemoteMatchSheet extends StatelessWidget {
  const _RemoteMatchSheet({required this.match});
  final RemoteLive match;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${match.teamA} v ${match.teamB}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Live score',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Text(
                match.score,
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '(${match.overs} ov)',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Run rate ${match.runRate.toStringAsFixed(2)}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          // The video may begin while this is open.
          WatchLiveButton(
            matchId: match.matchId,
            padding: const EdgeInsets.only(bottom: 8),
          ),
          OutlinedButton.icon(
            onPressed: () {
              final navigator = Navigator.of(context)..pop();
              navigator.push(
                MaterialPageRoute(
                  builder: (_) => MatchCenterScreen(matchId: match.matchId),
                ),
              );
            },
            icon: const Icon(Icons.scoreboard_outlined, size: 18),
            label: const Text('Open scorecard'),
          ),
        ],
      ),
    );
  }
}
