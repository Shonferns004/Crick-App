import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/replay_api.dart';
import 'flow_widgets.dart';
import 'overlay_event_map.dart';
import 'start_match_shared.dart';

/// Follows and drives the video replay system of one match.
class ReplayDesk extends ChangeNotifier {
  ReplayDesk(this.matchId);

  final String matchId;
  ReplayStatus? status;
  bool busy = false;
  double speed = 1;
  Timer? _poll;
  bool _gone = false;

  bool get connected => status?.connected ?? false;

  void start() {
    unawaited(_look());
    // Without a video replay system there is little to follow.
    _poll ??= Timer.periodic(const Duration(seconds: 2), (timer) {
      if (connected || timer.tick % 10 == 0) unawaited(_look());
    });
  }

  void stop() => _poll?.cancel();

  @override
  void dispose() {
    _gone = true;
    stop();
    super.dispose();
  }

  void _changed() {
    if (!_gone) notifyListeners();
  }

  Future<void> _look() async {
    try {
      status = await ReplayApi().status(matchId);
    } catch (_) {
      status = ReplayStatus.disconnected(matchId);
    }
    _changed();
  }

  void chooseSpeed(double value) {
    speed = value;
    _changed();
  }

  /// Answers what went wrong, or null.
  Future<String?> _ask(Future<ReplayStatus> Function() request) async {
    if (busy) return null;
    busy = true;
    _changed();
    try {
      status = await request();
      return null;
    } catch (err) {
      return friendlyError(err);
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<String?> play({String eventType = ''}) => _ask(
    () => ReplayApi().start(
      matchId: matchId,
      eventType: eventType,
      speed: speed,
      camera: status?.camera ?? 'auto',
      bufferSeconds: status?.bufferSeconds ?? 30,
    ),
  );

  Future<String?> cancel() =>
      _ask(() => ReplayApi().cancel(matchId, requestId: status?.requestId));
}

/// What the scorer can do besides entering balls.
enum ScoringShortcut {
  highlight('Mark highlight', Icons.star_rounded),
  swap('Swap striker', Icons.swap_horiz_rounded),
  bowler('Change bowler', Icons.sports_baseball_rounded),
  scorecard('Scorecard', Icons.table_chart_outlined),
  highlights('Highlights', Icons.video_library_outlined);

  const ScoringShortcut(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The sheet behind "Scoring Shortcuts". Overlay graphics and replays are
/// used from the sheet itself; the rest is answered.
Future<ScoringShortcut?> showScoringShortcuts(
  BuildContext context, {
  required Set<ScoringShortcut> off,
  required ReplayDesk replay,
  required List<RemoteOverlayGraphic> graphics,
  required ValueChanged<RemoteOverlayGraphic> onGraphic,
}) => showFlowSheet<ScoringShortcut>(
  context,
  builder: (context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FlowSheetTitle('Scoring Shortcuts'),
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final shortcut in ScoringShortcut.values)
                  Opacity(
                    opacity: off.contains(shortcut) ? 0.4 : 1,
                    child: IgnorePointer(
                      ignoring: off.contains(shortcut),
                      child: FlowIconCard(
                        key: Key('shortcut-${shortcut.name}'),
                        width: ((box.maxWidth - 20) / 3).floorToDouble(),
                        label: shortcut.label,
                        icon: shortcut.icon,
                        selected: false,
                        onTap: () => Navigator.pop(context, shortcut),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (graphics.isNotEmpty) ...[
            const SizedBox(height: 20),
            const FlowSectionTitle('Overlay templates'),
            const SizedBox(height: 10),
            _OverlayTemplateStrip(graphics: graphics, onTap: onGraphic),
          ],
          // Only useful while a video replay system is connected.
          ListenableBuilder(
            listenable: replay,
            builder: (context, _) {
              if (!replay.connected) return const SizedBox(width: 1);
              Future<void> tell(Future<String?> request) async {
                final wrong = await request;
                if (wrong != null && context.mounted) {
                  await flowTell(context, wrong);
                }
              }

              return Padding(
                padding: const EdgeInsets.only(top: 20),
                child: _ReplayCard(
                  status: replay.status,
                  speed: replay.speed,
                  busy: replay.busy,
                  onSpeed: replay.chooseSpeed,
                  onReplay: () => unawaited(tell(replay.play())),
                  onBoundary: () =>
                      unawaited(tell(replay.play(eventType: 'four'))),
                  onWicket: () =>
                      unawaited(tell(replay.play(eventType: 'wicket'))),
                  onCancel: () => unawaited(tell(replay.cancel())),
                ),
              );
            },
          ),
        ],
      ),
    ),
  ),
);

class _OverlayTemplateStrip extends StatelessWidget {
  const _OverlayTemplateStrip({required this.graphics, required this.onTap});

  final List<RemoteOverlayGraphic> graphics;
  final ValueChanged<RemoteOverlayGraphic> onTap;

  IconData _iconFor(RemoteOverlayGraphic graphic) {
    final name = normalizeOverlayName('${graphic.name} ${graphic.key}');
    bool has(String phrase) => ' $name '.contains(' $phrase ');
    if (has('scoreboard') || has('compact')) {
      return Icons.scoreboard_outlined;
    }
    if (has('ticker')) return Icons.swap_horiz_rounded;
    if (has('intro')) return Icons.person_outline_rounded;
    if (has('hat trick') || has('wicket') || has('out')) {
      return Icons.sports_cricket;
    }
    if (has('six') || has('four') || has('boundary')) {
      return Icons.flash_on_rounded;
    }
    if (has('wide') || has('no ball') || has('bye')) {
      return Icons.error_outline_rounded;
    }
    if (has('milestone') || has('fifty') || has('hundred')) {
      return Icons.military_tech_rounded;
    }
    if (has('team')) return Icons.groups_rounded;
    return Icons.layers_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: graphics.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final graphic = graphics[index];
          return Material(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(graphic),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_iconFor(graphic), size: 16, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      graphic.name,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ReplayCard extends StatelessWidget {
  const _ReplayCard({
    required this.status,
    required this.speed,
    required this.busy,
    required this.onSpeed,
    required this.onReplay,
    required this.onBoundary,
    required this.onWicket,
    required this.onCancel,
  });

  final ReplayStatus? status;
  final double speed;
  final bool busy;
  final ValueChanged<double> onSpeed;
  final VoidCallback onReplay;
  final VoidCallback onBoundary;
  final VoidCallback onWicket;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final connected = s?.connected ?? false;
    final phase = s?.phase ?? 'idle';
    final scheme = Theme.of(context).colorScheme;
    final statusColor = !connected
        ? scheme.outline
        : (s?.playing == true ? scheme.error : scheme.primary);
    final clipSeconds = ((s?.clipDurationMs ?? 0) / 1000).toStringAsFixed(1);
    final active = s?.busy ?? false;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.replay_circle_filled, size: 20, color: statusColor),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Automatic replay',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    connected ? phase : 'disconnected',
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              connected
                  ? '${s?.engineLabel ?? s?.engine ?? 'Video engine'} · ${s?.message ?? ''}'
                  : 'No video engine. Start the local bridge on the OBS/vMix PC.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            if (s?.error != null) ...[
              const SizedBox(height: 4),
              Text(
                s!.error!,
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: connected && !busy && !active ? onReplay : null,
                  icon: const Icon(Icons.replay, size: 18),
                  label: const Text('Replay last ball'),
                ),
                OutlinedButton(
                  onPressed: connected && !busy && !active ? onBoundary : null,
                  child: const Text('Boundary'),
                ),
                OutlinedButton(
                  onPressed: connected && !busy && !active ? onWicket : null,
                  child: const Text('Wicket'),
                ),
                ChoiceChip(
                  label: const Text('Normal'),
                  selected: speed >= 0.99,
                  onSelected: (_) => onSpeed(1),
                ),
                ChoiceChip(
                  label: const Text('Slow motion'),
                  selected: speed < 0.99,
                  onSelected: (_) => onSpeed(0.5),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : onCancel,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('Cancel'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Buffer ${s?.bufferSeconds ?? 30}s · clip ${clipSeconds}s · auto ${s?.autoHighlight ?? 'broadcast'}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
