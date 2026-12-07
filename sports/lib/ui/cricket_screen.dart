import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'go_live_screen.dart';
import 'live_strip.dart';
import 'match_setup_screen.dart';
import 'matches_screen.dart';
import 'scoring_screen.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'stats_screen.dart';
import 'match_center_screen.dart';
import 'theme.dart';
import 'ticker_strip.dart';
import 'widgets.dart';

class CricketScreen extends StatefulWidget {
  const CricketScreen({super.key});

  @override
  State<CricketScreen> createState() => _CricketScreenState();
}

class _CricketScreenState extends State<CricketScreen> {
  List<Match> _matches = [];
  List<Team> _teams = [];
  List<PlayerAggregate> _board = [];
  Map<String, LiveScore> _scores = {};
  int _tab = 0;
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final results = await Future.wait([
      repo.getMatches(),
      repo.getTeams(),
      repo.leaderboard(),
    ]);
    final reader = LiveScoreReader(repo);
    final scores = <String, LiveScore>{};
    for (final m in results[0] as List<Match>) {
      if (m.status == MatchStatus.live) {
        final s = await reader.of(m);
        if (s != null) scores[m.id] = s;
      }
    }
    if (!mounted) return;
    setState(() {
      _matches = results[0] as List<Match>;
      _teams = results[1] as List<Team>;
      _board = results[2] as List<PlayerAggregate>;
      _scores = scores;
      _loading = false;
    });
  }

  Team? _team(String id) => _teams.where((t) => t.id == id).firstOrNull;

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cricket'),
        actions: [
          IconButton(
            tooltip: 'Leaderboard',
            onPressed: () => _open(const StatsScreen()),
            icon: const Icon(Icons.emoji_events_outlined),
          ),
        ],
      ),
      body: _loading
          ? const CricketSkeleton()
          : Column(
              children: [
                StaggeredEntrance(
                  index: 0,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Live')),
                        ButtonSegment(value: 1, label: Text('Matches')),
                        ButtonSegment(value: 2, label: Text('Board')),
                      ],
                      selected: {_tab},
                      onSelectionChanged: (s) => setState(() => _tab = s.first),
                    ),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: switch (_tab) {
                      0 => _liveTab(context),
                      1 => _matchesTab(context),
                      _ => _boardTab(context),
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _liveTab(BuildContext context) {
    final live = _matches.where((m) => m.status == MatchStatus.live).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, AppLayout.navClearance),
      children: [
        StaggeredEntrance(index: 0, child: const TickerStrip()),
        StaggeredEntrance(index: 0, child: const LiveStrip()),
        StaggeredEntrance(index: 1, child: _goLiveCard(context)),
        const SizedBox(height: 14),
        StaggeredEntrance(
          index: 2,
          child: SectionHeader(
            title: 'Live matches',
            action: TextButton(
              onPressed: () => _open(const MatchesScreen()),
              child: const Text('All matches'),
            ),
          ),
        ),
        if (live.isEmpty)
          StaggeredEntrance(
            index: 3,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(
                      Icons.sports_cricket_outlined,
                      size: 34,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No match in progress',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Start a match and it will appear here for everyone following.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => _open(const MatchSetupScreen()),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Start a match'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          ...live.asMap().entries.map(
            (entry) => StaggeredEntrance(
              index: 3 + entry.key,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: MatchCard(
                  match: entry.value,
                  teamA: _team(entry.value.teamAId),
                  teamB: _team(entry.value.teamBId),
                  score: _scores[entry.value.id],
                  onTap: () => _open(ScoringScreen(matchId: entry.value.id)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _goLiveCard(BuildContext context) {
    final isPro = AppScope.of(context).isPro;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.red.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.podcasts_rounded,
              color: AppColors.red,
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Go Live',
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Pill(
                      text: isPro ? 'PRO' : 'LOCKED',
                      color: isPro ? AppColors.amber : AppColors.grey2,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  isPro
                      ? 'Stream your match to your followers.'
                      : 'Premium: stream matches and earn from highlights.',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: () => _open(const GoLiveScreen()),
            child: Text(
              isPro ? 'Open' : 'Unlock',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _matchesTab(BuildContext context) {
    if (_matches.isEmpty) {
      return const EmptyState(
        icon: Icons.calendar_month_outlined,
        title: 'No matches yet',
        body: 'Every match you score is saved here, on this phone.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, AppLayout.navClearance),
      itemCount: _matches.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final m = _matches[i];
        return StaggeredEntrance(
          index: i,
          child: MatchCard(
            match: m,
            teamA: _team(m.teamAId),
            teamB: _team(m.teamBId),
            onTap: () => _open(
              m.status == MatchStatus.live || m.status == MatchStatus.setup
                  ? ScoringScreen(matchId: m.id)
                  : MatchCenterScreen(matchId: m.id),
            ),
          ),
        );
      },
    );
  }

  Widget _boardTab(BuildContext context) {
    if (_board.isEmpty) {
      return const EmptyState(
        icon: Icons.leaderboard_outlined,
        title: 'Leaderboard empty',
        body:
            'Score a match and the board builds itself from ball-by-ball data.',
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, AppLayout.navClearance),
      itemCount: _board.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final r = _board[i];
        return StaggeredEntrance(
          index: i,
          child: Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 4,
              ),
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: i == 0
                    ? AppColors.amber.withValues(alpha: 0.2)
                    : scheme.surfaceContainerHighest,
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
              title: Text(
                r.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
              subtitle: Text(
                '${r.runs} runs Ã‚Â· ${r.wickets} wkts',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              trailing: Text(
                '${r.runs}',
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
