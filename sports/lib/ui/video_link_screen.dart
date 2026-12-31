import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/match_video.dart';
import 'live_videos.dart';
import 'match_video_screen.dart';
import 'theme.dart';
import 'widgets.dart';
import 'youtube_player.dart';

/// The organiser connects a YouTube broadcast to one match.
class VideoLinkScreen extends StatefulWidget {
  const VideoLinkScreen({
    super.key,
    required this.matchId,
    required this.title,
    this.api = const MatchVideoApi(),
    this.player,
  });

  final String matchId;
  final String title;
  final MatchVideoApi api;

  /// Replaced in tests, which have no web view.
  final VideoPlayerBuilder? player;

  @override
  State<VideoLinkScreen> createState() => _VideoLinkScreenState();
}

class _VideoLinkScreenState extends State<VideoLinkScreen> {
  final _link = TextEditingController();
  MatchVideo? _video;
  bool _canManage = false;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _linkError;
  String? _previewId;
  String? _previewProblem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _show(MatchVideoState state) {
    _video = state.video;
    _canManage = state.canManage;
    final id = state.video?.videoId;
    _link.text = id == null ? '' : youtubeWatchUrl(id);
    _linkError = null;
    _previewId = null;
    _previewProblem = null;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final state = await widget.api.load(widget.matchId);
      if (!mounted) return;
      setState(() {
        _show(state);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = friendlyError(error);
      });
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return _toast('Copy the link in YouTube first.');
    setState(() {
      _link.text = text;
      _linkError = null;
      _previewId = null;
    });
  }

  /// The video id typed in, or null after showing what is wrong.
  String? _checkLink() {
    final id = youtubeVideoId(_link.text);
    setState(
      () => _linkError = id == null
          ? 'Paste the share link of one YouTube video or live stream.'
          : null,
    );
    return id;
  }

  void _preview() {
    final id = _checkLink();
    if (id == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _previewId = id;
      _previewProblem = null;
    });
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  /// Saves the link. With [live] everybody sees the match as live video at
  /// once; otherwise that waits until it is marked as live.
  Future<void> _saveLink({required bool live}) async {
    final id = _checkLink();
    if (id == null) return;
    final replacing = _video != null;
    final sure = await _confirm(
      replacing ? 'Replace the video?' : 'Show this video in ActiScore?',
      'Everyone who opens ${widget.title} can watch it here, even if it is '
          'unlisted on YouTube.',
      live
          ? 'Go live'
          : replacing
          ? 'Replace'
          : 'Save',
    );
    if (!sure) return;
    await _save(
      url: youtubeWatchUrl(id),
      state: live ? 'live' : 'scheduled',
      done: live
          ? 'The match is now shown as live video'
          : 'Link saved. Mark it as live when the stream begins.',
    );
  }

  Future<void> _end() async {
    final sure = await _confirm(
      'End the video?',
      'It leaves the Watch tab. Stop the broadcast in YouTube as well. '
          'The recording stays on the match page.',
      'End video',
    );
    if (sure) await _save(state: 'ended', done: 'Video ended');
  }

  Future<void> _save({String? url, String? state, required String done}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final next = await widget.api.save(
        widget.matchId,
        version: _video?.version ?? 0,
        url: url,
        state: state,
      );
      if (!mounted) return;
      setState(() => _show(next));
      _toast(done);
      unawaited(LiveVideos.refresh(force: true));
    } catch (error) {
      if (!mounted) return;
      _toast(friendlyError(error));
      // Another phone changed it: show what is saved now.
      if (error is ApiException && error.code == 'STREAM_CHANGED') await _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('YouTube live')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? EmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'Could not open this match',
              body: _loadError!,
              action: FilledButton(
                onPressed: _load,
                child: const Text('Try again'),
              ),
            )
          : !_canManage
          ? const EmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'Only the organiser can add a video',
              body:
                  'Ask the person who runs this match to add the YouTube link.',
            )
          : _form(context),
    );
  }

  Widget _form(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 12.5,
      height: 1.45,
      color: scheme.onSurfaceVariant,
    );
    final video = _video;
    final typed = youtubeVideoId(_link.text);
    final changed = video == null || typed != video.videoId;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (video != null)
              Pill(
                text: video.isLive
                    ? 'LIVE'
                    : video.isEnded
                    ? 'ENDED'
                    : 'NOT LIVE YET',
                color: video.isLive ? AppColors.red : AppColors.grey,
                dot: video.isLive,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '1. Start or schedule the live stream in the YouTube app, or send it from OBS.\n'
          '2. In YouTube tap Share and copy the link.\n'
          '3. Paste it here. The camera phone can keep streaming.',
          style: muted,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _link,
          keyboardType: TextInputType.url,
          autocorrect: false,
          minLines: 1,
          maxLines: 3,
          onChanged: (_) => setState(() {
            _linkError = null;
            _previewId = null;
          }),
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
        if (_previewId != null) ...[
          if (_previewProblem != null)
            Text(
              '$_previewProblem You can still save the link. Viewers get a '
              'button that opens YouTube.',
              style: muted,
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: _previewPlayer(_previewId!),
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (changed) ...[
          OutlinedButton.icon(
            onPressed: _saving ? null : _preview,
            icon: const Icon(Icons.play_circle_outline_rounded, size: 20),
            label: const Text('Preview'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: _saving ? null : () => _saveLink(live: true),
            icon: const Icon(Icons.sensors_rounded, size: 20),
            label: const Text('Go live now'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _saving ? null : () => _saveLink(live: false),
            child: Text(video == null ? 'Save for later' : 'Replace the link, not live yet'),
          ),
          Text(
            'Go live now: people see "Watch live" on Home, in the Cricket and Watch tabs and on the match page.',
            textAlign: TextAlign.center,
            style: muted,
          ),
        ] else ...[
          if (!video.isLive)
            FilledButton.icon(
              onPressed: _saving
                  ? null
                  : () => _save(
                      state: 'live',
                      done: 'The match is now shown as live video',
                    ),
              icon: const Icon(Icons.sensors_rounded, size: 20),
              label: const Text('Mark as live'),
            )
          else
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: _saving ? null : _end,
              icon: const Icon(Icons.stop_circle_outlined, size: 20),
              label: const Text('End video'),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => openMatchVideo(context, video),
            icon: const Icon(Icons.visibility_outlined, size: 20),
            label: const Text('See it as a viewer'),
          ),
          const SizedBox(height: 12),
          Text(
            video.isLive
                ? 'People see it on Home, in the Cricket and Watch tabs and on the match page.'
                : 'Mark it as live when the picture is running in YouTube.',
            style: muted,
          ),
        ],
      ],
    );
  }

  Widget _previewPlayer(String id) {
    void problem(String text) {
      if (mounted) setState(() => _previewProblem = text);
    }

    return widget.player?.call(id, problem) ??
        YouTubePlayer(key: ValueKey(id), videoId: id, onProblem: problem);
  }
}
