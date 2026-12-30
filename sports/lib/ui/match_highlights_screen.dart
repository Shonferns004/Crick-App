import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/friendly_error.dart';
import '../data/highlight_api.dart';
import '../data/match_video.dart';
import 'highlight_screen.dart';
import 'highlight_widgets.dart';
import 'widgets.dart';

/// The highlights of one match. Its organiser and scorers also add the YouTube
/// link here, correct the times and mark moments by hand.
class MatchHighlightsScreen extends StatefulWidget {
  const MatchHighlightsScreen({
    super.key,
    required this.matchId,
    required this.title,
    this.api = const HighlightApi(),
  });

  final String matchId;
  final String title;
  final HighlightApi api;

  @override
  State<MatchHighlightsScreen> createState() => _MatchHighlightsScreenState();
}

class _MatchHighlightsScreenState extends State<MatchHighlightsScreen> {
  MatchHighlights? _match;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final match = await widget.api.ofMatch(widget.matchId);
      if (mounted) setState(() => _match = match);
    } catch (error) {
      if (!mounted) return;
      if (_match == null) {
        setState(() => _error = friendlyError(error));
      } else {
        _toast(friendlyError(error));
      }
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Runs one change and shows what the server has afterwards.
  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (error) {
      if (mounted) _toast(friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addVideo() async {
    final added = await showModalBottomSheet<_NewVideo>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _AddVideoSheet(),
    );
    if (added == null || !mounted) return;
    await _change(
      () => widget.api.addVideo(
        widget.matchId,
        url: added.url,
        recorded: added.recorded,
        startedAt: added.startedAt,
      ),
    );
  }

  Future<void> _removeVideo(HighlightVideo video) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this video?'),
        content: const Text(
          'Its highlights are hidden until you add a video again. The video '
          'on YouTube stays.',
        ),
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
    if (sure != true) return;
    await _change(() => widget.api.removeVideo(widget.matchId, video.id));
  }

  Future<void> _open(Highlight? highlight, HighlightVideo? video) async {
    if (highlight != null && highlight.video == null) {
      return _toast('Add the YouTube link of this match first.');
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => HighlightScreen(
          matchId: widget.matchId,
          highlight: highlight,
          video: video,
          editing: highlight != null && !highlight.playable,
          api: widget.api,
        ),
      ),
    );
    if (changed == true && mounted) await _load();
  }

  String? _noteFor(Highlight h) => h.video == null
      ? 'Waiting for the YouTube link'
      : h.startSeconds == null
      ? 'Tap to set the time'
      : h.automaticTime
      ? 'Automatic time'
      : null;

  Widget _videoCard(HighlightVideo video) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final offset = video.offsetSeconds;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 110,
                  child: VideoThumbnail(youtubeId: video.youtubeId),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.recorded ? 'Recorded video' : 'Live stream',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        video.startKnown
                            ? 'Marked balls get their time by themselves.'
                            : 'Set the time of one marked ball; the others '
                                  'follow.',
                        style: muted,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove video',
                  onPressed: _busy ? null : () => _removeVideo(video),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            if (video.startKnown)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      offset == 0
                          ? 'Clips start too early or late?'
                          : 'Clips moved by ${offset > 0 ? '+' : '−'}${offset.abs()} s',
                      style: muted,
                    ),
                  ),
                  for (final step in [-5, 5])
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _change(
                              () => widget.api.shiftVideo(
                                widget.matchId,
                                video.id,
                                offset + step,
                              ),
                            ),
                      child: Text(step > 0 ? '+5 s' : '−5 s'),
                    ),
                ],
              ),
            TextButton.icon(
              onPressed: () => _open(null, video),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Mark a moment in this video'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(MatchHighlights match) => [
    Text(
      widget.title,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 14),
    if (match.canEdit) ...[
      for (final video in match.videos) _videoCard(video),
      OutlinedButton.icon(
        onPressed: _busy ? null : _addVideo,
        icon: const Icon(Icons.smart_display_outlined, size: 20),
        label: Text(
          match.videos.isEmpty ? 'Add the YouTube link' : 'Add another video',
        ),
      ),
      const SizedBox(height: 18),
    ],
    if (match.items.isEmpty)
      EmptyState(
        icon: Icons.star_outline_rounded,
        title: 'No highlights yet',
        body: match.canEdit
            ? 'Tap Mark highlight while you score, or mark a moment in the '
                  'video here.'
            : 'The organiser and the scorers of this match can add them.',
      )
    else
      SectionHeader(title: 'Highlights (${match.items.length})'),
    for (final item in match.items)
      HighlightCard(
        highlight: item,
        showMatch: false,
        note: match.canEdit ? _noteFor(item) : null,
        onTap: () => _open(item, null),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final match = _match;
    return Scaffold(
      appBar: AppBar(title: const Text('Match highlights')),
      body: match == null
          ? _error == null
                ? const Center(child: CircularProgressIndicator())
                : EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Could not open the highlights',
                    body: _error!,
                    action: FilledButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: _content(match),
              ),
            ),
    );
  }
}

typedef _NewVideo = ({String url, bool recorded, DateTime? startedAt});

class _AddVideoSheet extends StatefulWidget {
  const _AddVideoSheet();

  @override
  State<_AddVideoSheet> createState() => _AddVideoSheetState();
}

class _AddVideoSheetState extends State<_AddVideoSheet> {
  final _link = TextEditingController();
  bool _recorded = false;
  TimeOfDay? _started;
  String? _linkError;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted) setState(() => _link.text = data?.text?.trim() ?? '');
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _started ?? TimeOfDay.now(),
      helpText: 'When did the stream start?',
    );
    if (picked != null && mounted) setState(() => _started = picked);
  }

  void _save() {
    final id = youtubeVideoId(_link.text);
    if (id == null) {
      setState(
        () => _linkError =
            'Paste the share link of one YouTube video or live stream.',
      );
      return;
    }
    DateTime? startedAt;
    if (_started case final time? when !_recorded) {
      final now = DateTime.now();
      startedAt = DateTime(
        now.year,
        now.month,
        now.day,
        time.hour,
        time.minute,
      );
      // 23:50 picked just after midnight was yesterday.
      if (startedAt.isAfter(now)) {
        startedAt = startedAt.subtract(const Duration(days: 1));
      }
    }
    Navigator.pop(context, (
      url: youtubeWatchUrl(id),
      recorded: _recorded,
      startedAt: startedAt,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'YouTube video of this match',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _link,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onChanged: (_) => setState(() => _linkError = null),
              decoration: InputDecoration(
                labelText: 'YouTube link',
                hintText: 'https://youtube.com/live/...',
                errorText: _linkError,
                errorMaxLines: 3,
                suffixIcon: IconButton(
                  tooltip: 'Paste',
                  onPressed: _paste,
                  icon: const Icon(Icons.content_paste_rounded),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final recorded in [false, true])
                  ChoiceChip(
                    label: Text(recorded ? 'Recorded video' : 'Live stream'),
                    showCheckmark: false,
                    selected: _recorded == recorded,
                    onSelected: (_) => setState(() => _recorded = recorded),
                  ),
              ],
            ),
            if (_recorded)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Next, set the time of one marked ball. The others follow.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_rounded),
                title: Text(
                  _started == null
                      ? 'When did the stream start?'
                      : 'Started at ${_started!.format(context)}',
                ),
                subtitle: const Text(
                  'Then marked balls find their place by themselves.',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _pickTime,
              ),
            const SizedBox(height: 14),
            FilledButton(onPressed: _save, child: const Text('Add video')),
          ],
        ),
      ),
    );
  }
}
