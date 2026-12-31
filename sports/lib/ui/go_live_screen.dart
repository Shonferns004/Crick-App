import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/api.dart';
import '../data/live_settings.dart';
import '../state/whip_publisher.dart';
import '../state/app_state.dart';
import 'coming_soon.dart';
import 'skeletons.dart';
import 'theme.dart';

class GoLiveScreen extends StatefulWidget {
  const GoLiveScreen({super.key});

  @override
  State<GoLiveScreen> createState() => _GoLiveScreenState();
}

class _GoLiveScreenState extends State<GoLiveScreen> {
  final _store = LiveSettingsStore();
  LiveSettings? _settings;
  VideoPlayerController? _player;
  bool _loading = true;
  bool _started = false;
  bool _unlocking = false;
  bool _playerLoading = false;
  String? _playerError;
  int _mode = 0;
  late final WhipPublisher _whip = WhipPublisher()..addListener(_onWhip);

  void _onWhip() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final s = await _store.load();
    if (!mounted) return;
    setState(() {
      _settings = s;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _whip.removeListener(_onWhip);
    _whip.dispose();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() => _unlocking = true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await AppScope.of(context).setPro(true);
    if (!mounted) return;
    setState(() => _unlocking = false);
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('$label copied'),
          duration: const Duration(milliseconds: 1200),
        ),
      );
  }

  Future<void> _startPreview() async {
    final s = _settings;
    if (s == null) return;
    await _player?.dispose();
    _player = null;
    setState(() {
      _playerLoading = true;
      _playerError = null;
    });
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(s.playlistUrl),
    );
    try {
      await controller.initialize().timeout(const Duration(seconds: 12));
      await controller.setLooping(true);
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _player = controller;
        _playerLoading = false;
      });
    } on TimeoutException {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _playerLoading = false;
        _playerError = 'Timed out. Is the encoder pushing?';
      });
    } catch (_) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _playerLoading = false;
        _playerError = 'No signal yet. Start OBS, then retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPro = AppScope.of(context).isPro;
    return Scaffold(
      appBar: AppBar(title: const Text('Go Live')),
      body: _loading
          ? const GoLiveSkeleton()
          : !isPro
          ? _paywall(context)
          : _studio(context),
    );
  }

  // ---------------------------------------------------------------- paywall
  Widget _paywall(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Container(
          height: 150,
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Center(
            child: Icon(Icons.podcasts_rounded, size: 64, color: AppColors.red),
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Go Live is a Pro feature',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Stream from a proper camera through OBS, or any RTMP encoder, and watch it inside the app.',
          style: TextStyle(
            fontSize: 13.5,
            color: scheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 20),
        ...const [
          (
            'OBS / DSLR ingest',
            'Push RTMP from OBS with the capture card or camera of your choice.',
          ),
          (
            'Low-latency playback',
            'HLS out of the box, WebRTC endpoint available on MediaMTX.',
          ),
          (
            'Shareable watch link',
            'One playlist URL for the team group and the app preview.',
          ),
          ('Score overlay', 'Live scoreboard stays visible while you stream.'),
        ].map(
          (f) => Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.tealSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 14,
                    color: AppColors.teal,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.$1,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      Text(
                        f.$2,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _unlocking
              ? null
              : kProLive
              ? _unlock
              : () => showComingSoon(
                  context,
                  feature: 'Go Live with PRO',
                  body:
                      'Streaming with PRO will be live in an upcoming update. '
                      'Until then you can still use Record with overlay on '
                      'your match.',
                ),
          icon: Icon(kProLive ? Icons.workspace_premium_rounded : Icons.lock_rounded),
          label: Text(
            _unlocking
                ? 'Activating...'
                : kProLive
                ? 'Unlock Pro'
                : 'Coming soon',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'PRO plans will be available soon. No payment is taken today.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
        if (!kProLive && canUnlockProForTesting)
          TextButton(
            onPressed: _unlocking ? null : _unlock,
            child: const Text('Unlock PRO for testing (debug build only)'),
          ),
      ],
    );
  }

  // ----------------------------------------------------------------- studio
  Widget _studio(BuildContext context) {
    final s = _settings!;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: 0,
              label: Text('OBS / DSLR'),
              icon: Icon(Icons.videocam_outlined, size: 16),
            ),
            ButtonSegment(
              value: 1,
              label: Text('Phone camera'),
              icon: Icon(Icons.smartphone, size: 16),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (v) => setState(() => _mode = v.first),
        ),
        const SizedBox(height: 12),
        if (_mode == 1)
          _phoneCameraPanel(context)
        else ...[
          _previewCard(context, s),
          const SizedBox(height: 14),
          _ingestCard(context, s, scheme),
          const SizedBox(height: 14),
          _stepsCard(context, s),
        ],
      ],
    );
  }

  Widget _previewCard(BuildContext context, LiveSettings s) {
    final ready = _player != null && _player!.value.isInitialized;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(16),
      ),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (ready)
              VideoPlayer(_player!)
            else
              Container(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Center(
                  child: _playerLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.videocam_off_outlined,
                              size: 36,
                              color: Colors.white38,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _playerError ?? 'Preview idle',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 40),
                              ),
                              onPressed: _playerLoading ? null : _startPreview,
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: const Text('Start preview'),
                            ),
                          ],
                        ),
                ),
              ),
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: ready ? AppColors.red : Colors.white38,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      ready ? 'LIVE' : 'OFFLINE',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (ready)
              Positioned(
                right: 8,
                top: 8,
                child: IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    await _player?.pause();
                    await _player?.dispose();
                    if (!mounted) return;
                    setState(() => _player = null);
                  },
                  icon: const Icon(Icons.close, size: 16),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _ingestCard(BuildContext context, LiveSettings s, ColorScheme scheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Stream credentials',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ],
            ),
            _copyRow(context, 'Server', s.rtmpUrl, false),
            const Divider(height: 18),
            _copyRow(context, 'Stream key', s.streamKey, true),
            const Divider(height: 18),
            _copyRow(context, 'Watch URL', s.playlistUrl, false),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _copy(
                      'OBS settings',
                      'Service: Custom...\nServer: ${s.rtmpUrl}\nStream Key: ${s.streamKey}',
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy for OBS'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: _playerLoading ? null : _startPreview,
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: const Text('Watch'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _copyRow(BuildContext context, String label, String value, bool mask) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            mask ? _mask(value) : value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => _copy(label, value),
          icon: const Icon(Icons.copy_rounded, size: 16),
        ),
      ],
    );
  }

  String _mask(String key) {
    if (key.length <= 6) return key;
    return '${key.substring(0, 3)}••••••${key.substring(key.length - 3)}';
  }

  Widget _stepsCard(BuildContext context, LiveSettings s) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'OBS in 30 seconds',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            const SizedBox(height: 10),
            ...[
              'OBS → Settings → Stream → Service: Custom…',
              'Server: ${s.rtmpUrl}',
              'Stream Key: tap Copy above',
              'Add a Video Capture Device (DSLR via capture card, or webcam)',
              'Start Streaming — this preview turns LIVE',
            ].asMap().entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${e.key + 1}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        e.value,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: scheme.onSurface.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.dns_outlined,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Server host is ${s.host}. On the same Wi-Fi use the LAN IP; on 4G use a public VPS or tunnel. '
                      'The repo ships a docker-compose for MediaMTX in server/.',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _phoneCameraPanel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = _settings!;
    final renderer = _whip.renderer;
    final previewing = renderer?.srcObject != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(16),
          ),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: previewing
                ? RTCVideoView(
                    renderer!,
                    mirror: false,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  )
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.videocam_outlined,
                          size: 40,
                          color: Colors.white38,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _whip.isConnecting
                              ? 'Connecting to the server…'
                              : 'Phone camera',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        if (_whip.error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _whip.error!,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: _whip.isLive ? AppColors.red : null,
            foregroundColor: _whip.isLive ? Colors.white : null,
          ),
          onPressed: _whip.isConnecting
              ? null
              : (_whip.isLive ? () => _whip.stop() : _startCamera),
          icon: Icon(
            _whip.isLive ? Icons.stop_circle_outlined : Icons.videocam_rounded,
          ),
          label: Text(
            _whip.isLive
                ? 'Stop stream'
                : (_whip.isConnecting ? 'Starting…' : 'Go live from camera'),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Streams to http://${s.host}:$kWebrtcPort/live/${s.streamKey}/whip and republishes on '
          'http://${s.host}:${s.hlsPort}/live/${s.streamKey}/index.m3u8. '
          'Needs your MediaMTX server — this will not work against Render.',
          style: TextStyle(
            fontSize: 11,
            height: 1.45,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Future<void> _startCamera() async {
    final s = _settings!;
    await _whip.start(
      whipUrl: 'http://${s.host}:$kWebrtcPort/live/${s.streamKey}/whip',
    );
  }
}
