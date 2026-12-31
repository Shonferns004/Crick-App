import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/friendly_error.dart';
import '../data/highlight_api.dart';
import '../state/app_state.dart';
import 'clip_times.dart';
import 'highlight_widgets.dart';
import 'match_center_screen.dart';
import 'share_sheet.dart';
import 'theme.dart';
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
    this.queue = const [],
    this.api = const HighlightApi(),
    this.player,
  }) : assert(highlight != null || video != null);

  final String matchId;

  /// Null to mark a new moment of [video].
  final Highlight? highlight;
  final HighlightVideo? video;
  final bool editing;

  /// What plays after this one; the rest of the match when it is empty.
  final List<Highlight> queue;
  final HighlightApi api;

  /// Replaced in tests, which have no web view.
  final Widget Function(
    String videoId,
    int? start,
    int? end,
    VoidCallback onEnded,
  )?
  player;

  @override
  State<HighlightScreen> createState() => _HighlightScreenState();
}

class _HighlightScreenState extends State<HighlightScreen> {
  final _seeker = YouTubeSeeker();
  late Highlight? _highlight = widget.highlight;
  late bool _editing = widget.editing || widget.highlight == null;
  bool _canEdit = false;
  late List<Highlight> _queue = widget.queue;
  String? _problem;

  /// Goes on with the next one at the end of a clip.
  bool _playOn = true;

  /// Goes up to play a clip again from its beginning.
  int _round = 0;

  HighlightVideo? get _video => _highlight?.video ?? widget.video;
  String get _matchId => _highlight?.matchId ?? widget.matchId;

  int get _place => _queue.indexWhere((item) => item.id == _highlight?.id);

  void _show(Highlight next) {
    final other = next.matchId != _matchId;
    setState(() {
      _highlight = next;
      _problem = null;
      _round++;
      // Each match has its own scorers.
      if (other) _canEdit = false;
    });
    if (other) _loadMatch();
  }

  void _step(int by) {
    final at = _place + by;
    if (at >= 0 && at < _queue.length) _show(_queue[at]);
  }

  void _ended() {
    if (mounted && !_editing && _playOn) _step(1);
  }

  @override
  void initState() {
    super.initState();
    if (!_editing) _loadMatch();
  }

  /// The rest of the match, and whether this person may change it.
  Future<void> _loadMatch() async {
    final id = _matchId;
    try {
      final match = await widget.api.ofMatch(id);
      if (!mounted || id != _matchId) return;
      setState(() {
        _canEdit = match.canEdit;
        if (widget.queue.isEmpty) {
          _queue = match.items.where((h) => h.playable).toList();
        }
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
          widget.player?.call(video.youtubeId, start, end, _ended) ??
          YouTubePlayer(
            // Another clip of the same video is a new page as well.
            key: ValueKey('$_round ${video.youtubeId} $start $end'),
            videoId: video.youtubeId,
            start: start,
            end: end,
            seeker: _seeker,
            autoplay: !_editing,
            onEnded: _ended,
            onProblem: (text) {
              if (mounted) setState(() => _problem = text);
            },
          ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.iosCardElevated,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _details(Highlight h) {
    final muted = TextStyle(fontSize: 13, color: AppColors.textMuted);
    final place = _place;
    return [
      Row(
        children: [
          MomentBadge(h.event),
          if (h.length case final length?) ...[
            const SizedBox(width: 8),
            Text('$length s', style: muted),
          ],
          const Spacer(),
          SaveHighlightButton(h.id),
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
      const SizedBox(height: 4),
      Text(
        h.headline,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      for (final line in [h.when, h.matchTitle, ?h.tournament?.name])
        if (line.isNotEmpty) Text(line, style: muted),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _action(Icons.replay_rounded, 'Again', () => _show(h)),
            _action(Icons.chat_rounded, 'WhatsApp', () => _whatsApp(h)),
            _action(Icons.ios_share_rounded, 'Share', () async {
              if (!await shareWithPhone(h.shareText) && mounted) await _copy(h);
            }),
            _action(Icons.link_rounded, 'Copy link', () => _copy(h)),
            _action(
              Icons.open_in_new_rounded,
              'YouTube',
              () => openInYouTube(
                context,
                h.video!.youtubeId,
                h.startSeconds ?? 0,
              ),
            ),
            _action(
              Icons.scoreboard_outlined,
              'Scorecard',
              () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MatchCenterScreen(matchId: _matchId),
                ),
              ),
            ),
          ],
        ),
      ),
      if (_queue.any((other) => other.id != h.id)) ...[
        const SizedBox(height: 14),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Up next',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: 'Previous highlight',
              onPressed: place > 0 ? () => _step(-1) : null,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton(
              tooltip: 'Next highlight',
              onPressed: place + 1 < _queue.length ? () => _step(1) : null,
              icon: const Icon(Icons.skip_next_rounded),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _playOn,
          onChanged: (value) => setState(() => _playOn = value),
          title: const Text(
            'Play the next one by itself',
            style: TextStyle(fontSize: 13.5),
          ),
        ),
        const SizedBox(height: 6),
        for (final other in _queue)
          HighlightCard(
            key: ValueKey(other.id),
            highlight: other,
            playing: other.id == h.id,
            showMatch: other.matchId != h.matchId,
            onTap: () => _show(other),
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
                          matchId: _matchId,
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
  late HighlightEvent? _event = widget.highlight?.event;
  late Named? _player = widget.highlight?.player;

  /// Null until the place in the video is chosen.
  late int? _start = widget.highlight?.startSeconds;
  late int _end = widget.highlight?.endSeconds ?? (_start ?? 0) + _usual;
  late (int, int) _window = _around();

  /// How long a new clip is.
  static const _usual = 20;

  /// The part of the video on the line: the clip with a minute around it.
  (int, int) _around() {
    final start = _start ?? 0;
    return (start < 60 ? 0 : start - 60, _end + 60);
  }

  /// A ball knows when it was scored, so putting it right tells where every
  /// other marked ball of the video is.
  late final bool _canApply = widget.highlight?.ballRef != null;
  late bool _apply =
      _canApply &&
      (widget.highlight!.automaticTime ||
          widget.highlight!.startSeconds == null);
  bool _saving = false;

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Takes the place where the video is now as the start or the end.
  Future<void> _useCurrent({required bool start}) async {
    final at = await widget.seeker.position();
    if (!mounted) return;
    if (at == null) return _toast('Start the video first.');
    final from = _start;
    if (!start && from != null && at < from + ClipTimes.shortest) {
      return _toast('The end has to be after the start.');
    }
    if (!start && at - from! > ClipTimes.longest) {
      return _toast('A highlight can be up to five minutes long.');
    }
    setState(() {
      if (start) {
        // A clip that ends later keeps its end; otherwise it gets the usual length.
        final keep =
            from != null &&
            _end >= at + ClipTimes.shortest &&
            _end <= at + ClipTimes.longest;
        _start = at;
        if (!keep) _end = at + _usual;
      } else {
        _end = at;
      }
      _window = _around();
    });
  }

  Future<void> _save() async {
    final event = _event;
    if (event == null) return _toast('Choose what happened.');
    final start = _start;
    if (start == null) {
      return _toast('Play the video, then tap Start here.');
    }
    if (_saving) return;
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
          endSeconds: _end,
        );
      } else {
        await widget.api.update(
          old.id,
          event: event,
          playerId: _player?.id,
          startSeconds: start,
          endSeconds: _end,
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
    final repo = AppScope.of(context).repository;
    if (widget.video == null) return const SizedBox.shrink();
    final start = _start;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (start == null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.iosCardElevated,
              borderRadius: BorderRadius.circular(AppRadii.lg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Play the video to just before the ball, then tap the '
                  'button.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, height: 1.35),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _useCurrent(start: true),
                  icon: const Icon(Icons.play_circle_rounded, size: 20),
                  label: const Text('Start here'),
                ),
              ],
            ),
          )
        else ...[
          ClipTimes(
            start: start,
            end: _end,
            from: _window.$1,
            to: _window.$2,
            timeOf: clipTime,
            canType: true,
            onPickStart: () => _useCurrent(start: true),
            onPickEnd: () => _useCurrent(start: false),
            onChanged: (a, b) => setState(() {
              _start = a;
              _end = b;
              // A typed time can be far away.
              if (a < _window.$1 || b > _window.$2) _window = _around();
            }),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => widget.seeker.play(start, _end),
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            label: const Text('Play this clip'),
          ),
        ],
        const SizedBox(height: 18),
        const Text(
          'What happened',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        HighlightWhat(
          event: _event,
          player: _player,
          loadPlayers: () => matchPlayers(repo, widget.matchId),
          onEvent: (event) => setState(() => _event = event),
          onPlayer: (player) => setState(() => _player = player),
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
