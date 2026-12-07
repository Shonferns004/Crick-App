import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/api_client.dart';
import '../state/app_state.dart';
import 'go_live_screen.dart';
import 'match_setup_screen.dart';
import 'obs_overlay_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens the go-live chooser. A full screen (not a sheet) so it can never be
/// hidden behind another route or barrier.
Future<void> showGoLiveChooser(BuildContext context) {
  return Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const GoLiveChooserScreen()));
}

class GoLiveChooserScreen extends StatelessWidget {
  const GoLiveChooserScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Go live')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Text(
            'Choose where you want to broadcast from.',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _OptionCard(
                  title: 'Go live on mobile',
                  subtitle: 'Camera stream from this phone',
                  icon: Icons.smartphone_rounded,
                  accent: AppColors.red,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const GoLiveScreen()),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _OptionCard(
                  title: 'Go live on OBS',
                  subtitle: 'Scorebar, ticker and overlays',
                  icon: Icons.desktop_windows_rounded,
                  accent: AppColors.teal,
                  badge: 'PRO',
                  onTap: () async {
                    final app = AppScope.of(context);
                    if (!app.isPro) {
                      final unlocked = await _showProUpsell(context);
                      if (!context.mounted || !unlocked) return;
                    }
                    if (!context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ObsGoLiveScreen(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 13,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Mobile streaming uses your phone. OBS gives the full '
                  'broadcast graphics and needs a PRO account.',
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 104,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accent.withValues(alpha: 0.55),
                      const Color(0xFF15181C),
                    ],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: -18,
                      bottom: -18,
                      child: Icon(
                        icon,
                        size: 92,
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    Center(
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Icon(icon, size: 26, color: Colors.white),
                      ),
                    ),
                    if (badge != null)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            badge!,
                            style: const TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    style: TextStyle(
                      fontSize: 9.5,
                      height: 1.3,
                      color: scheme.onSurfaceVariant,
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
}

Future<bool> _showProUpsell(BuildContext context) async {
  final unlocked = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.workspace_premium_rounded, color: AppColors.amber),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'PRO required for OBS',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'OBS broadcasting unlocks the scorebar, ticker, player intros and '
            'match controls on your stream. Unlock PRO to continue.',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              onPressed: () {
                AppScope.of(sheetContext).setPro(true);
                Navigator.pop(sheetContext, true);
              },
              icon: const Icon(Icons.lock_open_rounded, size: 17),
              label: const Text('Unlock PRO'),
            ),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => Navigator.pop(sheetContext, false),
            child: const Text('Not now'),
          ),
        ],
      ),
    ),
  );
  return unlocked == true;
}

/// OBS setup done inside the app: pick a match, copy the match id, share the
/// overlay link and open the live overlay controls â€” no OBS operator login.
class ObsGoLiveScreen extends StatefulWidget {
  const ObsGoLiveScreen({super.key});

  @override
  State<ObsGoLiveScreen> createState() => _ObsGoLiveScreenState();
}

class _ObsGoLiveScreenState extends State<ObsGoLiveScreen> {
  final _api = ApiClient();
  List<RemoteMatchOption> _matches = [];
  List<RemoteOverlayPackage> _packages = [];
  List<RemoteTicker> _tickers = [];
  String? _selectedId;
  bool _loading = true;
  bool _started = false;
  String? _error;

  String get _base {
    final base = kApiBaseUrl;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  RemoteMatchOption? get _selected {
    for (final match in _matches) {
      if (match.matchId == _selectedId) return match;
    }
    return _matches.isEmpty ? null : _matches.first;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // AppScope lookups (repository) are only legal from here, not initState.
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final hadData = _matches.isNotEmpty;
    if (!hadData) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    // Local pass first: the repository already holds the match list, so the
    // screen renders instantly even when the broadcast server is asleep.
    try {
      final local = await _localOptions();
      if (!mounted) return;
      if (local.isNotEmpty) {
        setState(() {
          _matches = _sorted(local);
          _selectedId =
              _selectedId ?? (_matches.isEmpty ? null : _matches.first.matchId);
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      // Keep whatever we have.
    }

    // Direct HTTP read: no health probe, no cached base. This is the same
    // public endpoint the OBS dashboard uses.
    final remote = await _fetchMatchOptions();
    if (!mounted) return;
    if (remote != null) {
      final matches = _sorted(remote);
      final ids = matches.map((match) => match.matchId).toSet();
      setState(() {
        _matches = matches;
        _selectedId = ids.contains(_selectedId)
            ? _selectedId
            : (matches.isEmpty ? null : matches.first.matchId);
        _loading = false;
        _error = null;
      });
    } else if (_matches.isEmpty) {
      setState(() {
        _loading = false;
        _error =
            'Could not reach the broadcast server. Check your connection and '
            'tap refresh.';
      });
    }

    // Overlay packages and tickers only power the controls; fetch them
    // best-effort so a slow server never blocks the match list.
    try {
      final results = await Future.wait([
        _api.overlayPackages(),
        _api.tickers(),
      ]).timeout(const Duration(seconds: 8));
      if (!mounted) return;
      setState(() {
        _packages = results[0] as List<RemoteOverlayPackage>;
        _tickers = results[1] as List<RemoteTicker>;
      });
    } catch (_) {
      // Controls still work with the built-in overlay.
    }
  }

  /// Returns null when the server could not be reached, [] when it answered
  /// with no matches.
  Future<List<RemoteMatchOption>?> _fetchMatchOptions() async {
    try {
      final res = await http
          .get(Uri.parse('$_base/api/match-options'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final list = jsonDecode(res.body);
      if (list is! List) return null;
      final options = <RemoteMatchOption>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final map = raw.cast<String, dynamic>();
        final teamA = map['teamA'] is Map
            ? (map['teamA'] as Map).cast<String, dynamic>()
            : const <String, dynamic>{};
        final teamB = map['teamB'] is Map
            ? (map['teamB'] as Map).cast<String, dynamic>()
            : const <String, dynamic>{};
        options.add(
          RemoteMatchOption(
            matchId: map['matchId']?.toString() ?? '',
            status: map['status']?.toString() ?? 'setup',
            venue: map['venue']?.toString() ?? '',
            overs: (map['overs'] as num?)?.toInt() ?? 0,
            tournament: map['tournament']?.toString() ?? 'CrikApp League',
            overlaySlug: map['overlaySlug']?.toString() ?? '',
            overlayName: map['overlayName']?.toString() ?? '',
            teamAName: teamA['name']?.toString() ?? 'Team A',
            teamAShort: teamA['shortName']?.toString() ?? '',
            teamBName: teamB['name']?.toString() ?? 'Team B',
            teamBShort: teamB['shortName']?.toString() ?? '',
            createdAt: map['createdAt'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (map['createdAt'] as num).toInt(),
                  )
                : null,
          ),
        );
      }
      return options.where((option) => option.matchId.isNotEmpty).toList();
    } catch (_) {
      return null;
    }
  }

  List<RemoteMatchOption> _sorted(List<RemoteMatchOption> matches) {
    final list = [...matches];
    list.sort((a, b) {
      if (a.status == b.status) return 0;
      if (a.status == 'live') return -1;
      if (b.status == 'live') return 1;
      return 0;
    });
    return list;
  }

  Future<List<RemoteMatchOption>> _localOptions() async {
    final repo = AppScope.of(context).repository;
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
          teamAShort: teams[match.teamAId]?.shortName ?? '',
          teamBName: teams[match.teamBId]?.name ?? 'Team B',
          teamBShort: teams[match.teamBId]?.shortName ?? '',
          createdAt: match.createdAt,
        ),
    ];
  }

  String _overlayUrl(RemoteMatchOption match) {
    final id = Uri.encodeQueryComponent(match.matchId);
    final slug = match.overlaySlug.trim();
    final package = slug.isEmpty || slug == 'builtin'
        ? null
        : _packages.where((item) => item.slug == slug).firstOrNull;
    if (package == null || package.graphics.isEmpty) {
      return '$_base/overlay/?match=$id';
    }
    return '$_base/overlay/controller.html'
        '?slug=${Uri.encodeQueryComponent(package.slug)}&match=$id&base=scoreboard';
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('$label copied'),
          duration: const Duration(milliseconds: 1300),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final match = _selected;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Go live on OBS'),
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
          : _error != null
          ? EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Broadcast server unavailable',
              body: _error!,
              action: FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            )
          : _matches.isEmpty
          ? EmptyState(
              icon: Icons.sports_cricket_outlined,
              title: 'No matches found',
              body:
                  'Start a match first, then come back to set up OBS. If you '
                  'already have matches, refresh to fetch them again.',
              action: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.icon(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const MatchSetupScreen(),
                        ),
                      );
                      if (mounted) _load();
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Start a match'),
                  ),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Refresh matches'),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
              children: [
                const SectionHeader(title: 'Select match'),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _selectedId,
                      dropdownColor: scheme.surfaceContainerHigh,
                      items: [
                        for (final option in _matches)
                          DropdownMenuItem(
                            value: option.matchId,
                            child: Text(
                              _matchLabel(option),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() => _selectedId = value),
                    ),
                  ),
                ),
                if (match != null) ...[
                  const SizedBox(height: 12),
                  _matchSummary(scheme, match),
                  const SizedBox(height: 18),
                  const SectionHeader(title: 'Match ID'),
                  _valueCard(
                    scheme,
                    value: match.matchId,
                    icon: Icons.badge_outlined,
                    actionLabel: 'Copy',
                    onAction: () => _copy('Match ID', match.matchId),
                  ),
                  const SizedBox(height: 18),
                  const SectionHeader(title: 'Overlay link'),
                  _valueCard(
                    scheme,
                    value: _overlayUrl(match),
                    icon: Icons.link_rounded,
                    actionLabel: 'Copy',
                    onAction: () => _copy('Overlay link', _overlayUrl(match)),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ObsOverlayScreen(
                                  match: match,
                                  packages: _packages,
                                  tickers: _tickers,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.tune_rounded, size: 17),
                          label: const Text('Overlay controls'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () =>
                            _copy('Overlay link', _overlayUrl(match)),
                        icon: const Icon(Icons.ios_share_rounded, size: 16),
                        label: const Text('Share'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const SectionHeader(title: 'OBS setup'),
                  _stepsCard(scheme),
                  const SizedBox(height: 12),
                  Text(
                    'No operator login needed: this screen already has the '
                    'match id, overlay link and controls for your PRO account.',
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  String _matchLabel(RemoteMatchOption option) {
    final status = option.status.isEmpty ? '' : ' Â· ${option.status}';
    return '${option.teamAName} vs ${option.teamBName}$status';
  }

  Widget _matchSummary(ColorScheme scheme, RemoteMatchOption match) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${match.teamAName} vs ${match.teamBName}',
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Pill(
                text: match.status.toUpperCase(),
                color: match.status == 'live' ? AppColors.red : AppColors.grey,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (match.tournament.isNotEmpty) match.tournament,
              if (match.venue.isNotEmpty) match.venue,
              if (match.overs > 0) '${match.overs} overs',
            ].join(' Â· '),
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _valueCard(
    ColorScheme scheme, {
    required String value,
    required IconData icon,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              value,
              maxLines: 2,
              style: const TextStyle(fontSize: 11, height: 1.4),
            ),
          ),
          TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }

  Widget _stepsCard(ColorScheme scheme) {
    const steps = <(String, String)>[
      ('1', 'In OBS add a Browser source.'),
      ('2', 'Paste the overlay link above as the URL.'),
      (
        '3',
        'Set the size to 1920 Ã— 1080 and keep "Shutdown source when not visible" off.',
      ),
      ('4', 'Use Overlay controls here to switch graphics live.'),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final step in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.teal.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      step.$1,
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: AppColors.teal,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      step.$2,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
