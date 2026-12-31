import 'package:flutter/material.dart';

import '../data/highlight_api.dart';
import '../data/match_video.dart';
import '../data/repository.dart';
import '../data/saved_highlights.dart';
import 'theme.dart';

/// The colours of a moment, the same in every theme, like on a television
/// graphic. White text can be read on both.
({Color light, Color deep}) momentColors(HighlightEvent? event) =>
    switch (event) {
      HighlightEvent.four => (
        light: const Color(0xFF1668E3),
        deep: const Color(0xFF072A66),
      ),
      HighlightEvent.six => (
        light: const Color(0xFF7A35E8),
        deep: const Color(0xFF2A0C5E),
      ),
      HighlightEvent.wicket => (
        light: const Color(0xFFD3271B),
        deep: const Color(0xFF560C10),
      ),
      HighlightEvent.caught => (
        light: const Color(0xFFBF5200),
        deep: const Color(0xFF552300),
      ),
      HighlightEvent.milestone => (
        light: const Color(0xFF8F6A00),
        deep: const Color(0xFF3F2E00),
      ),
      null => (light: const Color(0xFF4B5563), deep: const Color(0xFF1F2937)),
    };

/// 4, 6, W, a hand or a star.
class MomentMark extends StatelessWidget {
  const MomentMark(this.event, {super.key, this.size = 30});

  final HighlightEvent? event;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = switch (event) {
      HighlightEvent.four => '4',
      HighlightEvent.six => '6',
      HighlightEvent.wicket => 'W',
      _ => null,
    };
    if (text == null) {
      return Icon(
        event == HighlightEvent.caught
            ? Icons.back_hand_rounded
            : Icons.star_rounded,
        size: size,
        color: Colors.white,
      );
    }
    return Text(
      text,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: AppFonts.display,
        fontSize: size * 1.1,
        height: 1,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    );
  }
}

/// The name of an event on its colour.
class MomentBadge extends StatelessWidget {
  const MomentBadge(this.event, {super.key});

  final HighlightEvent event;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: momentColors(event).light,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      event.label.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        letterSpacing: 0.5,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
    ),
  );
}

/// What is being marked, large and in its colour.
class MomentBanner extends StatelessWidget {
  const MomentBanner({
    super.key,
    required this.event,
    required this.title,
    required this.text,
  });

  final HighlightEvent? event;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = momentColors(event);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [colors.light, colors.deep]),
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.6),
                width: 2,
              ),
            ),
            child: MomentMark(event, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event == null
                      ? 'WHAT HAPPENED?'
                      : event!.label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                if (text.isNotEmpty)
                  Text(
                    text,
                    style: const TextStyle(fontSize: 12.5, color: Colors.white),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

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

/// The picture of a moment like a television graphic: the video behind, the
/// event and the player on its colour, and how long the clip is.
class MomentPicture extends StatelessWidget {
  const MomentPicture({
    super.key,
    required this.event,
    this.youtubeId,
    this.asset,
    this.name = '',
    this.team = '',
    this.length,
    this.small = false,
    this.playing = false,
  });

  MomentPicture.of(
    Highlight highlight, {
    Key? key,
    bool small = false,
    bool playing = false,
  }) : this(
         key: key,
         event: highlight.event,
         youtubeId: highlight.video?.youtubeId,
         name: highlight.player?.name ?? '',
         team: highlight.team?.name ?? '',
         length: highlight.length,
         small: small,
         playing: playing,
       );

  final HighlightEvent event;

  /// Null while there is no video yet.
  final String? youtubeId;

  /// A picture of the app instead of the one of a video.
  final String? asset;
  final String name;
  final String team;
  final int? length;

  /// Only the event, for a row in a list.
  final bool small;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final colors = momentColors(event);
    final blank = ColoredBox(color: colors.deep);
    final video = youtubeId;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: MediaQuery.withNoTextScaling(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (asset case final path?)
              Image.asset(path, fit: BoxFit.cover)
            else if (video != null)
              Image.network(
                youtubeThumbnail(video),
                fit: BoxFit.cover,
                cacheWidth: small ? 320 : 720,
                errorBuilder: (_, _, _) => blank,
              )
            else
              blank,
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colors.deep.withValues(alpha: 0.96),
                    colors.light.withValues(alpha: 0.78),
                    colors.light.withValues(alpha: 0),
                  ],
                  stops: small ? const [0, 0.34, 0.72] : const [0, 0.4, 0.84],
                ),
              ),
            ),
            if (small)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 11),
                  child: MomentMark(event, size: 27),
                ),
              )
            else
              _text(),
            Align(
              alignment: small
                  ? const Alignment(0.62, -0.42)
                  : const Alignment(0.72, 0),
              child: Container(
                width: small ? 28 : 54,
                height: small ? 28 : 54,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.85),
                    width: small ? 1.4 : 2,
                  ),
                ),
                child: Icon(
                  video == null && asset == null
                      ? Icons.videocam_off_rounded
                      : playing
                      ? Icons.graphic_eq_rounded
                      : Icons.play_arrow_rounded,
                  size: small ? 17 : 32,
                  color: Colors.white,
                ),
              ),
            ),
            if (length case final seconds?)
              Positioned(
                right: small ? 6 : 10,
                bottom: small ? 6 : 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    clipTime(seconds),
                    style: TextStyle(
                      fontSize: small ? 10 : 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _text() => Align(
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: 0.62,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MomentMark(event, size: 34),
                const SizedBox(width: 9),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      event.label.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 15,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (name.isNotEmpty) ...[
              Container(
                width: 34,
                height: 3,
                margin: const EdgeInsets.symmetric(vertical: 8),
                color: Colors.white,
              ),
              Flexible(
                child: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 19,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
            if (team.isNotEmpty)
              Text(
                team,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: Colors.white),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The bookmark of a highlight.
class SaveHighlightButton extends StatelessWidget {
  const SaveHighlightButton(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SavedHighlights.ids,
    builder: (context, ids, _) {
      final saved = ids.contains(id);
      return IconButton(
        tooltip: saved ? 'Remove from saved' : 'Save',
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final kept = await SavedHighlights.toggle(id);
          messenger
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 2),
                content: Text(
                  kept
                      ? 'Saved. Find it in Cricket, Highlights, Saved.'
                      : 'Removed from saved',
                ),
              ),
            );
        },
        icon: Icon(
          saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
          color: saved ? AppColors.teal : null,
        ),
      );
    },
  );
}

/// One highlight in a list: large with its picture on top, or a row.
class HighlightCard extends StatelessWidget {
  const HighlightCard({
    super.key,
    required this.highlight,
    required this.onTap,
    this.note,
    this.showMatch = true,
    this.compact = true,
    this.playing = false,
    this.onShare,
  });

  final Highlight highlight;
  final VoidCallback onTap;

  /// Shown to scorers: what this highlight still needs.
  final String? note;
  final bool showMatch;
  final bool compact;

  /// The one that is on now, in a list below the player.
  final bool playing;
  final VoidCallback? onShare;

  Text _line(String text, [TextStyle? style, int lines = 1]) => Text(
    text,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: style ?? TextStyle(fontSize: 12, color: AppColors.textMuted),
  );

  List<String> get _facts => [
    [
      highlight.when,
      if (showMatch) highlight.matchTitle else ?highlight.team?.name,
    ].where((part) => part.isNotEmpty).join(' · '),
    if (showMatch) ?highlight.tournament?.name,
  ].where((line) => line.isNotEmpty).toList();

  Widget _row() => Padding(
    padding: const EdgeInsets.all(10),
    child: Row(
      children: [
        SizedBox(
          width: 128,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: MomentPicture.of(highlight, small: true, playing: playing),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _line(
                highlight.headline,
                const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                2,
              ),
              const SizedBox(height: 3),
              for (final fact in _facts) _line(fact),
              if (note case final text?)
                Text(
                  text,
                  style: TextStyle(fontSize: 12, color: AppColors.amber),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _large() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MomentPicture.of(highlight),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _line(
                    highlight.headline,
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    2,
                  ),
                  const SizedBox(height: 3),
                  for (final fact in _facts) _line(fact),
                ],
              ),
            ),
            SaveHighlightButton(highlight.id),
            if (onShare != null)
              IconButton(
                tooltip: 'Share',
                onPressed: onShare,
                icon: const Icon(Icons.ios_share_rounded, size: 21),
              ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: compact ? 10 : 16),
    child: Material(
      color: playing ? AppColors.tealSoft : AppColors.iosCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 14 : 18),
        side: BorderSide(
          color: playing ? AppColors.teal : AppColors.iosHairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: compact ? _row() : _large()),
    ),
  );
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final all = HighlightEvent.values;
            final wide =
                box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
            final columns = wide >= 300 ? all.length : 3;
            final width = (box.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in all)
                  SizedBox(
                    width: width.floorToDouble(),
                    child: _EventTile(
                      event: option,
                      selected: option == event,
                      onTap: () => onEvent(option),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 4),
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

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.selected,
    required this.onTap,
  });

  final HighlightEvent event;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = momentColors(event).light;
    return Semantics(
      button: true,
      selected: selected,
      label: event.label,
      excludeSemantics: true,
      child: Material(
        color: selected ? color : AppColors.iosCardElevated,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 9),
            child: Column(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.2)
                        : color,
                    shape: BoxShape.circle,
                  ),
                  child: MomentMark(event, size: 17),
                ),
                const SizedBox(height: 5),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    event.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.textPrimary,
                    ),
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
