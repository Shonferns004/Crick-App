import 'package:flutter/material.dart';

import '../data/highlight_api.dart';
import '../data/match_video.dart';
import '../data/repository.dart';
import 'theme.dart';
import 'widgets.dart';

Color highlightColor(HighlightEvent event) => switch (event) {
  HighlightEvent.four => AppColors.teal,
  HighlightEvent.six => AppColors.green,
  HighlightEvent.wicket || HighlightEvent.caught => AppColors.red,
  HighlightEvent.milestone => AppColors.amber,
};

/// The picture YouTube shows for a video, with a play sign on it.
class VideoThumbnail extends StatelessWidget {
  const VideoThumbnail({super.key, required this.youtubeId, this.label});

  /// Null while there is no video yet.
  final String? youtubeId;
  final String? label;

  @override
  Widget build(BuildContext context) {
    const blank = ColoredBox(color: Color(0xFF14231C));
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (youtubeId case final id?)
              Image.network(
                youtubeThumbnail(id),
                fit: BoxFit.cover,
                cacheWidth: 320,
                errorBuilder: (_, _, _) => blank,
              )
            else
              blank,
            Center(
              child: Icon(
                youtubeId == null
                    ? Icons.videocam_off_rounded
                    : Icons.play_circle_fill_rounded,
                color: Colors.white.withValues(alpha: 0.9),
                size: 30,
              ),
            ),
            if (label case final text?)
              Positioned(
                right: 5,
                bottom: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One highlight in a list: its picture, the event, the player and the match.
class HighlightCard extends StatelessWidget {
  const HighlightCard({
    super.key,
    required this.highlight,
    required this.onTap,
    this.note,
    this.showMatch = true,
  });

  final Highlight highlight;
  final VoidCallback onTap;

  /// Shown to scorers: what this highlight still needs.
  final String? note;
  final bool showMatch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    final h = highlight;
    Text line(String text, [TextStyle? style]) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style ?? muted,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                SizedBox(
                  width: 128,
                  child: VideoThumbnail(
                    youtubeId: h.video?.youtubeId,
                    label: h.startSeconds == null
                        ? null
                        : clipTime(h.startSeconds!),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Pill(
                        text: h.event.label.toUpperCase(),
                        color: highlightColor(h.event),
                      ),
                      const SizedBox(height: 5),
                      line(
                        h.player?.name ?? h.team?.name ?? h.matchTitle,
                        const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (note case final text?)
                        Text(
                          text,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.amber,
                          ),
                        )
                      else if (showMatch) ...[
                        line(h.matchTitle),
                        if (h.tournament case final cup?) line(cup.name),
                      ] else if (h.team case final team?)
                        line(team.name),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets the person pick one of [options], with a search box for long lists.
/// Null when they close it.
Future<Named?> pickNamed(
  BuildContext context, {
  required String title,
  required List<Named> options,
}) => showModalBottomSheet<Named>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _NamedPicker(title: title, options: options),
);

class _NamedPicker extends StatefulWidget {
  const _NamedPicker({required this.title, required this.options});

  final String title;
  final List<Named> options;

  @override
  State<_NamedPicker> createState() => _NamedPickerState();
}

class _NamedPickerState extends State<_NamedPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final words = _query.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final shown = [
      for (final option in widget.options)
        if (words.every(option.name.toLowerCase().contains)) option,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (widget.options.length > 8)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  onChanged: (text) => setState(() => _query = text),
                  decoration: const InputDecoration(
                    hintText: 'Search',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
              ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('Nothing found'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) => ListTile(
                        title: Text(shown[i].name),
                        onTap: () => Navigator.pop(context, shown[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everyone in the two squads of a match.
Future<List<Named>> matchPlayers(
  CricketRepository repo,
  String matchId,
) async {
  final match = await repo.getMatch(matchId);
  final squad = {
    for (final p in await repo.getMatchPlayers(matchId)) p.playerId,
  };
  return [
    for (final player in await repo.getPlayers())
      if (squad.contains(player.id) ||
          (squad.isEmpty &&
              player.teamId != null &&
              (player.teamId == match?.teamAId ||
                  player.teamId == match?.teamBId)))
        (id: player.id, name: player.name),
  ];
}

/// What happened, and who did it.
class HighlightWhat extends StatelessWidget {
  const HighlightWhat({
    super.key,
    required this.event,
    required this.player,
    required this.loadPlayers,
    required this.onEvent,
    required this.onPlayer,
  });

  final HighlightEvent? event;
  final Named? player;
  final Future<List<Named>> Function() loadPlayers;
  final ValueChanged<HighlightEvent> onEvent;
  final ValueChanged<Named> onPlayer;

  Future<void> _pick(BuildContext context) async {
    final options = await loadPlayers();
    if (!context.mounted) return;
    final picked = await pickNamed(context, title: 'Player', options: options);
    if (picked != null) onPlayer(picked);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final option in HighlightEvent.values)
              ChoiceChip(
                label: Text(option.label),
                selected: event == option,
                showCheckmark: false,
                selectedColor: highlightColor(option).withValues(alpha: 0.28),
                side: BorderSide(
                  color: event == option
                      ? highlightColor(option)
                      : scheme.outlineVariant,
                ),
                onSelected: (_) => onEvent(option),
              ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.person_outline_rounded),
          title: Text(player?.name ?? 'Choose the player'),
          subtitle: const Text('Player'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _pick(context),
        ),
      ],
    );
  }
}
