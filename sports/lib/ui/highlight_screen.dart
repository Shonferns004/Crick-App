import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/friendly_error.dart';
import '../data/highlight_api.dart';
import '../state/app_state.dart';
import 'highlight_widgets.dart';
import 'match_center_screen.dart';
import 'share_sheet.dart';
import 'widgets.dart';
import 'youtube_player.dart';

/// Plays one highlight from its place in the match video. The organiser and
/// the scorers can set that place here while they watch. Closes with true when
/// something was changed.
class HighlightScreen extends StatefulWidget {
  const HighlightScreen({
    super.key,
    required this.matchId,
    this.highlight,
    this.video,
    this.editing = false,
    this.api = const HighlightApi(),
    this.player,
  }) : assert(highlight != null || video != null);

  final String matchId;

  /// Null to mark a new moment of [video].
  final Highlight? highlight;
  final HighlightVideo? video;
  final bool editing;
  final HighlightApi api;

  /// Replaced in tests, which have no web view.
  final Widget Function(String videoId, int? start, int? end)? player;

  @override
  State<HighlightScreen> createState() => _HighlightScreenState();
}

class _HighlightScreenState extends State<HighlightScreen> {
  final _seeker = YouTubeSeeker();
  late Highlight? _highlight = widget.highlight;
  late bool _editing = widget.editing || widget.highlight == null;
  bool _canEdit = false;
  List<Highlight> _others = const [];
  String? _problem;

  HighlightVideo? get _video => _highlight?.video ?? widget.video;

  @override
  void initState() {
    super.initState();
    if (!_editing) _loadMatch();
  }

  /// The rest of the match, and whether this person may change it.
  Future<void> _loadMatch() async {
    try {
      final match = await widget.api.ofMatch(widget.matchId);
      if (!mounted) return;
      setState(() {
        _canEdit = match.canEdit;
        _others = match.items.where((h) => h.playable).toList();
      });
    } catch (_) {
      // The highlight itself still plays.
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy(Highlight h) async {
    await Clipboard.setData(ClipboardData(text: h.shareText));
    if (mounted) _toast('Highlight link copied');
  }

  Future<void> _whatsApp(Highlight h) async {
    final uri = Uri.https('wa.me', '/', {'text': h.shareText});
    final opened = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!opened && mounted) await _copy(h);
  }

  Future<void> _delete(Highlight h) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this highlight?'),
        content: const Text('The video on YouTube and the score stay.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      await widget.api.remove(h.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) _toast(friendlyError(error));
    }
  }

  Widget _player() {
    final video = _video;
    if (video == null) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(28),
        child: EmptyState(
          icon: Icons.videocam_off_rounded,
          title: 'No video yet',
          body: 'Add the YouTube link of this match to set the time.',
        ),
      );
    }
    final start = _highlight?.startSeconds;
    // While the place is being set the video must not stop at the clip's end.
    final end = _editing ? null : _highlight?.endSeconds;
    if (_problem case final problem?) {
      return SingleChildScrollView(
        child: EmptyState(
          icon: Icons.videocam_off_rounded,
          title: 'The video does not play here',
          body: problem,
          action: FilledButton.icon(
            onPressed: () =>
                openInYouTube(context, video.youtubeId, start ?? 0),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Open in YouTube'),
          ),
        ),
      );
    }
    return AspectRatio(
      aspectRatio: 16 / 9,
      child:
          widget.player?.call(video.youtubeId, start, end) ??
          YouTubePlayer(
            // Another clip of the same video is a new page as well.
            key: ValueKey('${video.youtubeId} $start $end'),
            videoId: video.youtubeId,
            start: start,
            end: end,
            seeker: _seeker,
            onProblem: (text) {
              if (mounted) setState(() => _problem = text);
            },
          ),
    );
  }

  List<Widget> _details(Highlight h) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    return [
      Row(
        children: [
          Pill(
            text: h.event.label.toUpperCase(),
            color: highlightColor(h.event),
          ),
          const Spacer(),
          if (_canEdit) ...[
            IconButton(
              tooltip: 'Change',
              onPressed: () => setState(() => _editing = true),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Remove',
              onPressed: () => _delete(h),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ],
      ),
      const SizedBox(height: 6),
      Text(
        h.player?.name ?? h.matchTitle,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      if (h.player != null) Text(h.matchTitle, style: muted),
      if (h.tournament case final cup?) Text(cup.name, style: muted),
      const SizedBox(height: 6),
      Wrap(
        spacing: 4,
        children: [
          TextButton.icon(
            onPressed: () => _whatsApp(h),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('WhatsApp'),
          ),
          TextButton.icon(
            onPressed: () => _copy(h),
            icon: const Icon(Icons.link_rounded, size: 18),
            label: const Text('Copy link'),
          ),
          TextButton.icon(
            onPressed: () async {
              if (!await shareWithPhone(h.shareText) && mounted) await _copy(h);
            },
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: const Text('Share'),
          ),
          TextButton.icon(
            onPressed: () =>
                openInYouTube(context, h.video!.youtubeId, h.startSeconds ?? 0),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('YouTube'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MatchCenterScreen(matchId: widget.matchId),
              ),
            ),
            icon: const Icon(Icons.scoreboard_outlined, size: 18),
            label: const Text('Scorecard'),
          ),
        ],
      ),
      if (_others.any((other) => other.id != h.id)) ...[
        const SizedBox(height: 12),
        const SectionHeader(title: 'More from this match'),
        for (final other in _others)
          if (other.id != h.id)
            HighlightCard(
              highlight: other,
              showMatch: false,
              onTap: () => setState(() {
                _highlight = other;
                _problem = null;
              }),
            ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final h = _highlight;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          h == null
              ? 'Add a highlight'
              : _editing
              ? 'Change highlight'
              : 'Highlight',
        ),
      ),
      body: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The video stays in view while the rest scrolls.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: box.maxHeight / 2),
              child: _player(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: _editing
                    ? [
                        HighlightEditor(
                          matchId: widget.matchId,
                          highlight: h,
                          video: _video,
                          seeker: _seeker,
                          api: widget.api,
                          onSaved: () => Navigator.of(context).pop(true),
                        ),
                      ]
                    : _details(h!),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sets what a highlight shows and where in the video it is.
class HighlightEditor extends StatefulWidget {
  const HighlightEditor({
    super.key,
    required this.matchId,
    required this.highlight,
    required this.video,
    required this.seeker,
    required this.api,
    required this.onSaved,
  });

  final String matchId;
  final Highlight? highlight;
  final HighlightVideo? video;
  final YouTubeSeeker seeker;
  final HighlightApi api;
  final VoidCallback onSaved;

  @override
  State<HighlightEditor> createState() => _HighlightEditorState();
}

class _HighlightEditorState extends State<HighlightEditor> {
  static const _lengths = [10, 20, 30, 45];

  late HighlightEvent? _event = widget.highlight?.event;
  late Named? _player = widget.highlight?.player;
  late final _start = TextEditingController(
    text: switch (widget.highlight?.startSeconds) {
      final int at => clipTime(at),
      null => '',
    },
  );
  late int _length = switch (widget.highlight) {
    Highlight(:final startSeconds?, :final endSeconds?) =>
      endSeconds - startSeconds,
    _ => 20,
  };

  /// A ball knows when it was scored, so putting it right tells where every
  /// other marked ball of the video is.
  late final bool _canApply = widget.highlight?.ballRef != null;
  late bool _apply =
      _canApply &&
      (widget.highlight!.automaticTime ||
          widget.highlight!.startSeconds == null);
  bool _saving = false;
  String? _startError;

  @override
  void dispose() {
    _start.dispose();
    super.dispose();
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _setStart(int seconds) => setState(() {
    _start.text = clipTime(seconds < 0 ? 0 : seconds);
    _startError = null;
  });

  Future<void> _useCurrent() async {
    final at = await widget.seeker.position();
    if (!mounted) return;
    if (at == null) return _toast('Start the video first.');
    _setStart(at);
  }

  int? _readStart() {
    final at = parseClipTime(_start.text);
    setState(
      () => _startError = at == null
          ? 'Write the time as minutes:seconds, for example 12:45.'
          : null,
    );
    return at;
  }

  Future<void> _save() async {
    final event = _event;
    if (event == null) return _toast('Choose what happened.');
    final start = _readStart();
    if (start == null || _saving) return;
    setState(() => _saving = true);
    try {
      final old = widget.highlight;
      if (old == null) {
        await widget.api.mark(
          widget.matchId,
          event: event,
          playerId: _player?.id,
          videoId: widget.video!.id,
          startSeconds: start,
          endSeconds: start + _length,
        );
      } else {
        await widget.api.update(
          old.id,
          event: event,
          playerId: _player?.id,
          startSeconds: start,
          endSeconds: start + _length,
          applyToVideo: _apply,
        );
      }
      if (mounted) widget.onSaved();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(friendlyError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = AppScope.of(context).repository;
    if (widget.video == null) return const SizedBox.shrink();
    final small = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 38),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HighlightWhat(
          event: _event,
          player: _player,
          loadPlayers: () => matchPlayers(repo, widget.matchId),
          onEvent: (event) => setState(() => _event = event),
          onPlayer: (player) => setState(() => _player = player),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _start,
          keyboardType: TextInputType.datetime,
          onChanged: (_) => setState(() => _startError = null),
          decoration: InputDecoration(
            labelText: 'Starts at',
            hintText: '12:45',
            errorText: _startError,
            errorMaxLines: 2,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: _useCurrent,
              icon: const Icon(Icons.my_location_rounded, size: 18),
              label: const Text('Start here'),
            ),
            for (final step in [-5, -1, 1, 5])
              OutlinedButton(
                style: small,
                onPressed: () {
                  final at = parseClipTime(_start.text);
                  if (at != null) _setStart(at + step);
                },
                child: Text('${step > 0 ? '+' : '−'}${step.abs()} s'),
              ),
            OutlinedButton.icon(
              style: small,
              onPressed: () {
                final at = _readStart();
                if (at != null) widget.seeker.play(at);
              },
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Check'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Play the video to just before the ball, then tap Start here.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Length'),
            for (final seconds in {..._lengths, _length}.toList()..sort())
              ChoiceChip(
                label: Text('$seconds s'),
                showCheckmark: false,
                selected: _length == seconds,
                onSelected: (_) => setState(() => _length = seconds),
              ),
          ],
        ),
        if (_canApply)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _apply,
            onChanged: (value) => setState(() => _apply = value),
            title: const Text('Set the other balls by this one too'),
            subtitle: const Text(
              'Moves every highlight of this video whose time is automatic.',
            ),
          ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save highlight'),
        ),
      ],
    );
  }
}
