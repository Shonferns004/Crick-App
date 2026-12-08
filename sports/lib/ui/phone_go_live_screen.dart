import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../data/api.dart';
import '../data/api_client.dart';
import '../data/repository.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'ticker_editor.dart';
import 'widgets.dart';

/// Step one of the phone broadcast: choose which match the camera is for.
class PhoneMatchPickerScreen extends StatefulWidget {
  const PhoneMatchPickerScreen({super.key});

  @override
  State<PhoneMatchPickerScreen> createState() => _PhoneMatchPickerScreenState();
}

class _PhoneMatchPickerScreenState extends State<PhoneMatchPickerScreen> {
  List<RemoteMatchOption> _matches = [];
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    List<RemoteMatchOption> matches = [];
    try {
      matches = await ApiClient().matchOptions().timeout(
        const Duration(seconds: 10),
      );
    } catch (_) {
      matches = [];
    }
    if (matches.isEmpty && mounted) {
      matches = await _localMatches(AppScope.of(context).repository);
    }
    if (!mounted) return;
    matches.sort((a, b) {
      if (a.status == b.status) return 0;
      if (a.status == 'live') return -1;
      if (b.status == 'live') return 1;
      return 0;
    });
    setState(() {
      _matches = matches;
      _loading = false;
    });
  }

  Future<List<RemoteMatchOption>> _localMatches(CricketRepository repo) async {
    try {
      final matches = await repo.getMatches();
      final teams = {for (final team in await repo.getTeams()) team.id: team};
      return [
        for (final match in matches)
          RemoteMatchOption(
            matchId: match.id,
            status: match.status.name,
            venue: match.venue,
            overs: match.overs,
            tournament: match.tournament,
            overlaySlug: match.overlaySlug,
            overlayName: match.overlayName,
            teamAName: teams[match.teamAId]?.name ?? 'Team A',
            teamAShort: teams[match.teamAId]?.shortName ?? 'A',
            teamBName: teams[match.teamBId]?.name ?? 'Team B',
            teamBShort: teams[match.teamBId]?.shortName ?? 'B',
            createdAt: match.createdAt,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Go live with phone'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _matches.isEmpty
          ? EmptyState(
              icon: Icons.sports_cricket_outlined,
              title: 'No matches found',
              body:
                  'Start a match first, then come back and pick it for the '
                  'phone camera.',
              action: TextButton(
                onPressed: _load,
                child: const Text('Refresh'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                Text(
                  'Select the match you are recording',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                for (final match in _matches)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _MatchTile(
                      match: match,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PhoneLiveScreen(match: match),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({required this.match, required this.onTap});

  final RemoteMatchOption match;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final live = match.status == 'live';
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${match.teamAName} vs ${match.teamBName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (match.tournament.isNotEmpty) match.tournament,
                        if (match.venue.isNotEmpty) match.venue,
                        if (match.overs > 0) '${match.overs} overs',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Pill(
                text: match.status.toUpperCase(),
                color: live ? AppColors.red : AppColors.grey,
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Landscape phone camera with the live score overlay and controls on the
/// same screen.
class PhoneLiveScreen extends StatefulWidget {
  const PhoneLiveScreen({super.key, required this.match});

  final RemoteMatchOption match;

  @override
  State<PhoneLiveScreen> createState() => _PhoneLiveScreenState();
}

class _PhoneLiveScreenState extends State<PhoneLiveScreen> {
  static const _packagesCacheKey = 'phone_overlay_packages';
  static const _packageCacheKey = 'phone_overlay_package_slug';
  static const _graphicCacheKey = 'phone_overlay_graphic_key';

  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  MediaStream? _stream;
  MediaRecorder? _recorder;
  MediaStream? _captureStream;
  Timer? _clock;
  Timer? _scorePoll;

  RemoteLive? _live;
  String _customTicker = '';
  List<RemoteTicker> _tickerLines = [];
  List<RemoteOverlayPackage> _packages = [];
  String? _packageSlug;
  String? _graphicKey;
  WebViewController? _overlayWeb;
  String? _overlayWebUrl;
  bool _overlayLoading = false;
  bool _savingTicker = false;
  bool _rendererReady = false;
  bool _cameraReady = false;
  bool _front = false;
  bool _showOverlay = true;
  bool _recording = false;
  bool _busy = false;
  bool _chrome = true;
  int _seconds = 0;
  String? _cameraError;
  String? _savedPath;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _openCamera();
    _loadScore();
    _loadTicker();
    _loadCachedPackages();
    _loadPackages();
    // Paint the overlay immediately with the match's own package instead of
    // waiting for the package list round-trip.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncOverlayWeb();
    });
    _scorePoll = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _loadScore(),
    );
  }

  Future<void> _openCamera({bool front = false, bool retry = true}) async {
    try {
      final hadStream = _stream != null;
      if (!_rendererReady) {
        await _renderer.initialize();
        if (!mounted) return;
        _rendererReady = true;
      }
      await _stopStream();
      if (hadStream) {
        // Let the previous camera session close before reopening it.
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {
          'facingMode': front ? 'user' : 'environment',
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
          'frameRate': {'ideal': 30},
        },
      });
      if (!mounted) {
        await stream.dispose();
        return;
      }
      _stream = stream;
      _renderer.srcObject = stream;
      setState(() {
        _cameraReady = true;
        _cameraError = null;
        _front = front;
      });
    } catch (err) {
      if (retry) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (mounted) {
          await _openCamera(front: front, retry: false);
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _cameraError = err.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _stopStream() async {
    final stream = _stream;
    _stream = null;
    _renderer.srcObject = null;
    if (stream != null) {
      try {
        await stream.dispose();
      } catch (_) {}
    }
  }

  Future<void> _flip() async {
    if (_busy) return;
    setState(() => _busy = true);
    await _openCamera(front: !_front);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _loadScore() async {
    try {
      final live = await ApiClient().live();
      if (!mounted) return;
      RemoteLive? found;
      for (final item in live) {
        if (item.matchId == widget.match.matchId) {
          found = item;
          break;
        }
      }
      if (found != null || _live != null) {
        setState(() => _live = found ?? _live);
      }
    } catch (_) {}
  }

  String get _base {
    final base = kApiBaseUrl;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  RemoteOverlayPackage? get _activePackage {
    final slug = _packageSlug;
    if (slug == null) return null;
    for (final package in _packages) {
      if (package.slug == slug) return package;
    }
    return null;
  }

  RemoteOverlayGraphic? get _activeGraphic {
    final package = _activePackage;
    if (package == null || package.graphics.isEmpty) return null;
    for (final graphic in package.graphics) {
      if (graphic.key == _graphicKey) return graphic;
    }
    for (final graphic in package.graphics) {
      if (graphic.key == 'scoreboard') return graphic;
    }
    return package.graphics.first;
  }

  IconData _graphicIcon(String key) {
    final k = key.toLowerCase();
    if (k.contains('scoreboard')) return Icons.scoreboard_rounded;
    if (k.contains('ticker')) return Icons.swap_horiz_rounded;
    if (k.contains('batting')) return Icons.sports_cricket_rounded;
    if (k.contains('bowling')) return Icons.sports_baseball_rounded;
    if (k.contains('xi') || k.contains('player')) return Icons.person_rounded;
    if (k.contains('team') && k.contains('intro')) return Icons.groups_rounded;
    if (k.contains('compare')) return Icons.compare_arrows_rounded;
    if (k.contains('points')) return Icons.table_chart_rounded;
    if (k.contains('toss')) return Icons.casino_rounded;
    if (k.contains('result')) return Icons.emoji_events_rounded;
    if (k.contains('info')) return Icons.info_outline_rounded;
    if (k.contains('four')) return Icons.looks_4_rounded;
    if (k.contains('six')) return Icons.looks_6_rounded;
    if (k.contains('wicket')) return Icons.sports_cricket_outlined;
    if (k.contains('milestone')) return Icons.military_tech_rounded;
    if (k.contains('innings')) return Icons.swap_vert_rounded;
    if (k.contains('timeout')) return Icons.pause_circle_outline_rounded;
    if (k.contains('intro')) return Icons.campaign_rounded;
    return Icons.widgets_rounded;
  }

  Future<void> _loadCachedPackages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_packagesCacheKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      final packages = <RemoteOverlayPackage>[];
      for (final item in list) {
        if (item is! Map) continue;
        final graphics = <RemoteOverlayGraphic>[];
        final rawGraphics = item['graphics'];
        if (rawGraphics is List) {
          for (final g in rawGraphics) {
            if (g is! Map) continue;
            final key = g['key']?.toString() ?? '';
            if (key.isEmpty) continue;
            graphics.add(
              RemoteOverlayGraphic(
                key: key,
                name: g['name']?.toString() ?? key,
                file: g['file']?.toString() ?? '',
              ),
            );
          }
        }
        final slug = item['slug']?.toString() ?? '';
        if (slug.isEmpty || graphics.isEmpty) continue;
        packages.add(
          RemoteOverlayPackage(
            id: item['id']?.toString() ?? slug,
            name: item['name']?.toString() ?? slug,
            slug: slug,
            version: item['version']?.toString() ?? '',
            graphics: graphics,
          ),
        );
      }
      if (!mounted || packages.isEmpty) return;
      final savedSlug = prefs.getString(_packageCacheKey);
      RemoteOverlayPackage? chosen;
      for (final package in packages) {
        if (package.slug == savedSlug) chosen = package;
      }
      chosen ??= packages.first;
      setState(() {
        _packages = packages;
        _packageSlug = chosen?.slug;
        // Always start on the scoreboard so it is instant.
        _graphicKey = null;
      });
      _syncOverlayWeb();
    } catch (_) {}
  }

  Future<void> _cachePackages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _packagesCacheKey,
        jsonEncode([
          for (final package in _packages)
            {
              'id': package.id,
              'name': package.name,
              'slug': package.slug,
              'version': package.version,
              'graphics': [
                for (final graphic in package.graphics)
                  {
                    'key': graphic.key,
                    'name': graphic.name,
                    'file': graphic.file,
                  },
              ],
            },
        ]),
      );
    } catch (_) {}
  }

  Future<void> _cacheSelection() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final slug = _packageSlug;
      if (slug == null) {
        await prefs.remove(_packageCacheKey);
      } else {
        await prefs.setString(_packageCacheKey, slug);
      }
      final graphic = _graphicKey;
      if (graphic == null) {
        await prefs.remove(_graphicCacheKey);
      } else {
        await prefs.setString(_graphicCacheKey, graphic);
      }
    } catch (_) {}
  }

  Future<void> _loadPackages() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final packages = await ApiClient().overlayPackages();
        if (!mounted) return;
        if (packages.isNotEmpty) {
          final matchSlug = widget.match.overlaySlug.trim();
          RemoteOverlayPackage? firstWithGraphics;
          RemoteOverlayPackage? matched;
          for (final package in packages) {
            if (package.graphics.isEmpty) continue;
            firstWithGraphics ??= package;
            if (package.slug == matchSlug) matched = package;
          }
          final chosen = matched ?? firstWithGraphics;
          final previousSlug = _packageSlug;
          setState(() {
            _packages = packages;
            if (chosen != null) {
              _packageSlug = chosen.slug;
              if (previousSlug != chosen.slug) _graphicKey = null;
            }
          });
          await _cachePackages();
          _syncOverlayWeb();
          return;
        }
      } catch (_) {}
      if (attempt < 2 && mounted) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  void _syncOverlayWeb() {
    final package = _activePackage;
    var slug = package?.slug;
    var graphicKey = _activeGraphic?.key;
    if (slug == null) {
      // Use the match's own package right away; the package list only refines
      // which templates are available.
      final matchSlug = widget.match.overlaySlug.trim();
      if (matchSlug.isNotEmpty && matchSlug != 'builtin') {
        slug = matchSlug;
        graphicKey = _graphicKey ?? 'scoreboard';
      }
    }
    // The main scoreboard is drawn natively so it is on screen instantly.
    // Only the extra templates (player intro, FOUR, SIX, etc.) load the
    // package's HTML page in the WebView.
    if (slug == null || graphicKey == null || graphicKey == 'scoreboard') {
      if (_overlayWeb != null || _overlayLoading) {
        setState(() {
          _overlayWeb = null;
          _overlayWebUrl = null;
          _overlayLoading = false;
        });
      }
      return;
    }
    final url =
        '$_base/output/package/$slug/$graphicKey'
        '?match=${Uri.encodeQueryComponent(widget.match.matchId)}';
    if (_overlayWebUrl == url && _overlayWeb != null) return;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _overlayLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _overlayLoading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(url));
    setState(() {
      _overlayWeb = controller;
      _overlayWebUrl = url;
      _overlayLoading = true;
    });
  }

  void _selectGraphic(String key) {
    if (_graphicKey == key) return;
    setState(() => _graphicKey = key);
    _cacheSelection();
    _syncOverlayWeb();
  }

  Future<void> _changePackage() async {
    if (_packages.isEmpty) {
      _toast('No imported overlays on the server yet.');
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(
                  'Overlay package',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                'Same imported overlays as OBS, drawn over the camera.',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.crop_16_9_rounded),
                title: const Text('Simple score bug'),
                trailing: _packageSlug == null
                    ? const Icon(Icons.check_rounded, color: AppColors.teal)
                    : null,
                onTap: () => Navigator.pop(sheetContext, 'none'),
              ),
              for (final package in _packages)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.layers_rounded,
                    color: package.slug == _packageSlug
                        ? AppColors.teal
                        : scheme.onSurfaceVariant,
                  ),
                  title: Text(
                    package.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  subtitle: Text(
                    'v${package.version} · ${package.graphics.length} graphics',
                    style: const TextStyle(fontSize: 10),
                  ),
                  trailing: package.slug == _packageSlug
                      ? const Icon(Icons.check_rounded, color: AppColors.teal)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, package.slug),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _packageSlug = choice == 'none' ? null : choice;
      _graphicKey = null;
    });
    _cacheSelection();
    _syncOverlayWeb();
  }

  Future<void> _loadTicker() async {
    try {
      final tickers = await ApiClient().tickers(matchId: widget.match.matchId);
      if (!mounted) return;
      final customId = 'custom:${widget.match.matchId}';
      String custom = '';
      final lines = <RemoteTicker>[];
      for (final ticker in tickers) {
        if (ticker.id == customId) {
          custom = ticker.text;
        } else {
          lines.add(ticker);
        }
      }
      setState(() {
        _tickerLines = lines;
        _customTicker = custom;
      });
    } catch (_) {}
  }

  Future<void> _changeTicker() async {
    if (_savingTicker) return;
    if (!await ensureProForTicker(context)) return;
    if (!mounted) return;

    final lines = _tickerLines;
    final scheme = Theme.of(context).colorScheme;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(
                  'Ticker',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                'Pick the line the overlay shows for this match.',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.auto_awesome_rounded,
                  color: AppColors.teal,
                ),
                title: const Text('Auto · all active lines'),
                trailing: _customTicker.trim().isEmpty
                    ? const Icon(Icons.check_rounded, color: AppColors.teal)
                    : null,
                onTap: () => Navigator.pop(sheetContext, 'auto'),
              ),
              for (var i = 0; i < lines.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Pill(
                    text: lines[i].kind.toUpperCase(),
                    color: lines[i].kind == 'score'
                        ? AppColors.red
                        : lines[i].kind == 'promo'
                        ? AppColors.amber
                        : AppColors.teal,
                  ),
                  title: Text(
                    lines[i].text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: _customTicker.trim() == lines[i].text.trim()
                      ? const Icon(Icons.check_rounded, color: AppColors.teal)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, 'line:$i'),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.edit_rounded),
                title: const Text('Custom line…'),
                onTap: () => Navigator.pop(sheetContext, 'custom'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == 'custom') {
      final text = await editTickerLine(context, _customTicker);
      if (text == null || !mounted) return;
      await _applyTicker(text);
      return;
    }
    if (choice == 'auto') {
      await _applyTicker('');
      return;
    }
    final index = int.tryParse(choice.split(':').last) ?? -1;
    if (index < 0 || index >= _tickerLines.length) return;
    await _applyTicker(_tickerLines[index].text);
  }

  Future<void> _applyTicker(String text) async {
    setState(() => _savingTicker = true);
    final ok = await ApiClient().setMatchTicker(widget.match.matchId, text);
    if (!mounted) return;
    setState(() {
      _savingTicker = false;
      if (ok) _customTicker = text;
    });
    _toast(
      ok
          ? (text.isEmpty ? 'Ticker line cleared' : 'Ticker updated')
          : 'Could not save the ticker. Check the connection.',
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleRecording() async {
    if (_busy) return;
    if (_recording) {
      setState(() => _busy = true);
      try {
        final path = await _recorder?.stop();
        _recorder = null;
        final capture = _captureStream;
        _captureStream = null;
        if (capture != null) {
          try {
            await capture.dispose();
          } catch (_) {}
        }
        _clock?.cancel();
        if (!mounted) return;
        setState(() {
          _recording = false;
          _busy = false;
          _seconds = 0;
          _chrome = true;
          _savedPath = path is String ? path : _savedPath;
        });
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                _savedPath == null
                    ? 'Recording saved'
                    : 'Recording saved: $_savedPath',
              ),
            ),
          );
      } catch (err) {
        if (!mounted) return;
        setState(() {
          _recording = false;
          _busy = false;
          _chrome = true;
        });
        _showError(err);
      }
      return;
    }

    if (_stream?.getVideoTracks().isEmpty ?? true) {
      _showError('Camera is not ready yet.');
      return;
    }
    setState(() => _busy = true);

    // Screen capture records the camera plus the live overlay in one file.
    MediaStream? capture;
    try {
      capture = await navigator.mediaDevices.getDisplayMedia({
        'video': {'frameRate': 30},
        'audio': false,
      });
    } catch (_) {
      capture = null;
    }
    final screenTrack = capture?.getVideoTracks().firstOrNull;
    if (screenTrack == null) {
      if (capture != null) {
        try {
          await capture.dispose();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(
        'Allow screen capture to record the overlay. Tap record again and '
        'choose Start now.',
      );
      return;
    }

    try {
      final path =
          '${Directory.systemTemp.path}/crikapp_'
          '${DateTime.now().millisecondsSinceEpoch}.mp4';
      final recorder = MediaRecorder();
      await recorder.start(
        path,
        videoTrack: screenTrack,
        audioChannel: RecorderAudioChannel.INPUT,
      );
      if (!mounted) {
        if (capture != null) {
          try {
            await capture.dispose();
          } catch (_) {}
        }
        return;
      }
      _recorder = recorder;
      _captureStream = capture;
      _seconds = 0;
      _clock?.cancel();
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds += 1);
      });
      setState(() {
        _recording = true;
        _busy = false;
        _savedPath = null;
        _chrome = false;
      });
    } catch (err) {
      if (capture != null) {
        try {
          await capture.dispose();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _busy = false);
      _showError(err);
    }
  }

  void _showError(Object err) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
      );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _scorePoll?.cancel();
    if (_recording) {
      _recorder?.stop().catchError((_) => null);
    }
    _captureStream?.dispose();
    _stopStream();
    _renderer.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  String get _clockText {
    final minutes = (_seconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _recording ? () => setState(() => _chrome = !_chrome) : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_cameraReady)
              RTCVideoView(
                _renderer,
                mirror: _front,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else
              Stack(
                fit: StackFit.expand,
                children: [
                  const CustomPaint(painter: _FieldPainter()),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.videocam_outlined,
                          size: 40,
                          color: Colors.white70,
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 40),
                          child: Text(
                            _cameraError ?? 'Opening camera…',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ),
                        if (_cameraError != null) ...[
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: () => _openCamera(front: _front),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry camera'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            // Top bar
            if (_chrome)
              Positioned(top: 0, left: 0, right: 0, child: _topBar()),
            // Every template of the selected overlay package, one icon each.
            if (_showOverlay && _activePackage != null)
              Positioned(top: 62, left: 0, right: 0, child: _templateStrip()),
            // Imported overlay package, rendered exactly like the OBS source.
            if (_showOverlay && _overlayWeb != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: WebViewWidget(controller: _overlayWeb!),
                ),
              ),
            if (_showOverlay && _overlayWeb != null && _overlayLoading)
              Positioned(
                top: 128,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 11,
                          height: 11,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: Colors.white70,
                          ),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Loading overlay…',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            // Simple score bug shows instantly, and stays as a fallback while
            // the package overlay page is still loading.
            if (_showOverlay && (_overlayWeb == null || _overlayLoading))
              Positioned(
                left: 16,
                bottom: _customTicker.isEmpty ? 16 : 40,
                child: _overlayCard(),
              ),
            // Controls
            if (_chrome)
              Positioned(
                right: 16,
                bottom: _customTicker.isEmpty ? 16 : 40,
                child: _controls(),
              ),
            if (_customTicker.isNotEmpty)
              Positioned(left: 0, right: 0, bottom: 0, child: _tickerBar()),
            if (_recording) Positioned(top: 14, right: 18, child: _recBadge()),
          ],
        ),
      ),
    );
  }

  Widget _templateStrip() {
    final package = _activePackage;
    if (package == null || package.graphics.isEmpty) {
      return const SizedBox.shrink();
    }
    final selectedKey = _activeGraphic?.key ?? '';
    return SizedBox(
      height: 58,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        itemCount: package.graphics.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final graphic = package.graphics[index];
          final selected = graphic.key == selectedKey;
          return Tooltip(
            message: graphic.name,
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: () => _selectGraphic(graphic.key),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.teal.withValues(alpha: 0.28)
                      : Colors.black.withValues(alpha: 0.42),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: selected ? AppColors.teal : Colors.white24,
                    width: selected ? 1.6 : 1,
                  ),
                ),
                child: Icon(
                  _graphicIcon(graphic.key),
                  size: 21,
                  color: selected ? AppColors.teal : Colors.white70,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _tickerBar() {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: Colors.black.withValues(alpha: 0.78),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(3),
            ),
            child: const Text(
              'LIVE',
              style: TextStyle(
                color: Colors.black,
                fontSize: 8,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _customTicker,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              '${widget.match.teamAName} vs ${widget.match.teamBName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Pill(
            text: widget.match.status.toUpperCase(),
            color: widget.match.status == 'live'
                ? AppColors.red
                : AppColors.grey,
          ),
        ],
      ),
    );
  }

  Widget _overlayCard() {
    final live = _live;
    final aBatting = live?.aBatting ?? true;
    return Container(
      constraints: const BoxConstraints(maxWidth: 330),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xF21B1B1B), Color(0xF20D0D0D)],
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 3, color: AppColors.teal),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 8, 12, 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.match.teamAName,
                        style: TextStyle(
                          color: aBatting ? Colors.white : Colors.white60,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.match.teamBName,
                        style: TextStyle(
                          color: aBatting ? Colors.white60 : Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        live == null ? '\u2014' : live.score,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        live == null
                            ? (widget.match.overs > 0
                                  ? '${widget.match.overs} ov'
                                  : 'LIVE')
                            : '${live.overs} ov  \u00b7  '
                                  'RR ${live.runRate.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CircleButton(
          tooltip: 'Flip camera',
          icon: Icons.flip_camera_ios_rounded,
          onPressed: _busy ? null : _flip,
        ),
        const SizedBox(width: 10),
        _CircleButton(
          tooltip: 'Overlay package',
          icon: Icons.layers_rounded,
          onPressed: _changePackage,
        ),
        const SizedBox(width: 10),
        _CircleButton(
          tooltip: 'Change ticker',
          icon: Icons.campaign_rounded,
          onPressed: _savingTicker ? null : _changeTicker,
        ),
        const SizedBox(width: 10),
        _CircleButton(
          tooltip: _showOverlay ? 'Hide overlay' : 'Show overlay',
          icon: _showOverlay
              ? Icons.visibility_rounded
              : Icons.visibility_off_rounded,
          onPressed: () => setState(() => _showOverlay = !_showOverlay),
        ),
        const SizedBox(width: 10),
        _CircleButton(
          tooltip: _recording ? 'Stop recording' : 'Start recording',
          icon: _recording ? Icons.stop_rounded : Icons.fiber_manual_record,
          color: _recording ? AppColors.red : null,
          onPressed: _busy ? null : _toggleRecording,
        ),
      ],
    );
  }

  Widget _recBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.circle, size: 9, color: AppColors.red),
          const SizedBox(width: 5),
          Text(
            'REC $_clockText',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldPainter extends CustomPainter {
  const _FieldPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0A2240), Color(0xFF123A5C), Color(0xFF1C5C33)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), sky);

    final centre = Offset(size.width / 2, size.height * 0.62);
    final grass = Paint()
      ..shader =
          const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2F8A3C), Color(0xFF14522A)],
          ).createShader(
            Rect.fromCenter(
              center: centre,
              width: size.width,
              height: size.height * 0.8,
            ),
          );
    canvas.drawOval(
      Rect.fromCenter(
        center: centre,
        width: size.width * 1.15,
        height: size.height * 0.72,
      ),
      grass,
    );

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0x55EAFFEA);
    canvas.drawOval(
      Rect.fromCenter(
        center: centre,
        width: size.width * 0.96,
        height: size.height * 0.58,
      ),
      line,
    );

    final pitch = Rect.fromCenter(
      center: centre,
      width: size.width * 0.18,
      height: size.height * 0.3,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(pitch, const Radius.circular(6)),
      Paint()..color = const Color(0xFFC9A86A),
    );
    canvas.drawLine(
      Offset(pitch.left + 10, pitch.center.dy),
      Offset(pitch.right - 10, pitch.center.dy),
      Paint()
        ..color = const Color(0x99FFFFFF)
        ..strokeWidth = 2,
    );

    final playerBody = Paint()..color = const Color(0xFFE9EEF5);
    final playerShadow = Paint()..color = const Color(0x33000000);
    final players = <Offset>[
      Offset(size.width * 0.42, size.height * 0.6),
      Offset(size.width * 0.46, size.height * 0.58),
      Offset(size.width * 0.56, size.height * 0.58),
      Offset(size.width * 0.6, size.height * 0.6),
      Offset(size.width * 0.5, size.height * 0.74),
      Offset(size.width * 0.53, size.height * 0.76),
      Offset(size.width * 0.32, size.height * 0.7),
      Offset(size.width * 0.68, size.height * 0.7),
      Offset(size.width * 0.24, size.height * 0.76),
      Offset(size.width * 0.76, size.height * 0.76),
    ];
    for (final p in players) {
      canvas.drawOval(
        Rect.fromCenter(center: p + const Offset(0, 12), width: 22, height: 7),
        playerShadow,
      );
      canvas.drawCircle(p - const Offset(0, 12), 6, playerBody);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: p, width: 13, height: 22),
          const Radius.circular(5),
        ),
        playerBody,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: color ?? Colors.white, size: 24),
          ),
        ),
      ),
    );
  }
}
