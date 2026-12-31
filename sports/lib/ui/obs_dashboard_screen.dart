import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'obs_overlay_screen.dart';
import 'obs_shared.dart';
import 'obs_tournament_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class ObsDashboardScreen extends StatefulWidget {
  const ObsDashboardScreen({super.key, this.embedded = false});

  /// True when opened from inside the scorer app. Hides the sign-out action
  /// so the scorer's own session is never ended by the broadcast screen.
  final bool embedded;

  @override
  State<ObsDashboardScreen> createState() => _ObsDashboardScreenState();
}

class _ObsDashboardScreenState extends State<ObsDashboardScreen> {
  List<RemoteMatchOption> _matches = [];
  List<RemoteOverlayPackage> _packages = [];
  List<RemoteTicker> _tickers = [];
  bool _loading = true;
  bool _started = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load({bool initial = false}) async {
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final api = ApiClient();
    final base = await api.baseUrl();
    if (!mounted) return;
    if (base == null) {
      setState(() {
        _loading = false;
        _error = 'Cannot reach the ActiScore server. Check your connection.';
      });
      return;
    }
    final matchesFuture = api.matchOptions();
    final packagesFuture = api.overlayPackages();
    final tickersFuture = api.tickers();
    final matches = await matchesFuture;
    final packages = await packagesFuture;
    final tickers = await tickersFuture;
    if (!mounted) return;
    setState(() {
      _matches = matches;
      _packages = packages;
      _tickers = tickers;
      _loading = false;
      _error = null;
    });
  }

  List<MapEntry<String, List<RemoteMatchOption>>> get _tournamentEntries {
    final groups = <String, List<RemoteMatchOption>>{};
    for (final match in _matches) {
      final name = match.tournament.trim().isEmpty
          ? 'ActiScore League'
          : match.tournament.trim();
      groups.putIfAbsent(name, () => []).add(match);
    }
    final entries = groups.entries.toList();
    entries.sort((a, b) {
      final liveA = a.value.where((match) => match.isLive).length;
      final liveB = b.value.where((match) => match.isLive).length;
      final byLive = liveB.compareTo(liveA);
      if (byLive != 0) return byLive;
      return b.value.length.compareTo(a.value.length);
    });
    return entries;
  }

  Future<void> _signOut() async {
    await AppScope.of(context).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _tournamentEntries;
    final liveCount = _matches.where((match) => match.isLive).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OBS Operator'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => _load(initial: _matches.isEmpty),
            icon: const Icon(Icons.refresh_rounded),
          ),
          if (!widget.embedded)
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout_rounded),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
          children: [
            _heroCard(liveCount, entries.length),
            const SizedBox(height: 20),
            ObsSectionTitle(
              'All tournaments',
              trailing: Text(
                '${entries.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 9),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 50),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                ),
              )
            else if (_error != null && _matches.isEmpty)
              _errorCard()
            else if (entries.isEmpty)
              _emptyCard()
            else
              ...entries.asMap().entries.map((entry) {
                final tournamentMatches = entry.value.value;
                final live = tournamentMatches
                    .where((match) => match.isLive)
                    .length;
                final venues = tournamentMatches
                    .map((match) => match.venue.trim())
                    .where((venue) => venue.isNotEmpty)
                    .toSet();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _TournamentCard(
                    name: entry.value.key,
                    matches: tournamentMatches.length,
                    live: live,
                    venue: venues.isEmpty
                        ? 'Venue not set'
                        : venues.join(' · '),
                    index: entry.key,
                    onTap: () {
                      final page = tournamentMatches.length == 1
                          ? ObsOverlayScreen(
                              match: tournamentMatches.first,
                              packages: _packages,
                              tickers: _tickers,
                            )
                          : ObsTournamentScreen(
                              tournament: entry.value.key,
                              matches: tournamentMatches,
                              packages: _packages,
                              tickers: _tickers,
                            );
                      Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => page));
                    },
                  ),
                );
              }),
            if (!_loading && _matches.isNotEmpty) ...[
              const SizedBox(height: 12),
              _libraryCard(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heroCard(int liveCount, int tournamentCount) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Appearance.palette.isDark ? Colors.black : AppColors.iosCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -26,
            bottom: -30,
            child: Icon(
              Icons.podcasts_rounded,
              size: 150,
              color: scheme.primary.withValues(alpha: 0.07),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.red.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        Icons.sensors_rounded,
                        color: AppColors.red,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Broadcast control',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'OBS operator access',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Pill(text: 'OBS', color: AppColors.red),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        value: '$tournamentCount',
                        label: 'Tournaments',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Stat(
                        value: '${_matches.length}',
                        label: 'Matches',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Stat(value: '$liveCount', label: 'Live now'),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorCard() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 38, color: AppColors.red),
          const SizedBox(height: 10),
          const Text(
            'Broadcast server unavailable',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            _error ?? 'Cannot reach the ActiScore server.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _load(initial: true),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _emptyCard() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.emoji_events_outlined,
            size: 38,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          const Text(
            'No tournaments yet',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Tournaments will appear here as soon as a scorer starts a match.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _load(initial: true),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh'),
          ),
        ],
      ),
    );
  }

  Widget _libraryCard() {
    final scheme = Theme.of(context).colorScheme;
    final graphicCount = _packages.fold<int>(
      0,
      (sum, pkg) => sum + pkg.graphics.length,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.neonSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.layers_rounded, color: scheme.primary, size: 22),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Overlay library',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_packages.length} packages · $graphicCount graphics · '
                  '${_tickers.length} active tickers',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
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

class _TournamentCard extends StatelessWidget {
  const _TournamentCard({
    required this.name,
    required this.matches,
    required this.live,
    required this.venue,
    required this.index,
    required this.onTap,
  });

  final String name;
  final int matches;
  final int live;
  final String venue;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accents = [
      AppColors.amber,
      AppColors.teal,
      const Color(0xFF7B61FF),
      AppColors.green,
    ];
    final accent = accents[index % accents.length];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.emoji_events_rounded,
                  color: accent,
                  size: 26,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (live > 0) ...[
                          const SizedBox(width: 6),
                          ObsStatusPill(status: 'live'),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$matches ${matches == 1 ? 'match' : 'matches'}'
                      '${live > 0 ? ' · $live live' : ''}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: live > 0
                            ? AppColors.red
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      venue,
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
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
          ),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
