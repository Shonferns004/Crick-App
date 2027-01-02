import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/scoring_lock.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'cricket_calendar_screen.dart';
import 'floating_tab_bar.dart';
import 'go_live_chooser.dart';
import 'live_strip.dart';
import 'match_setup_screen.dart';
import 'matches_screen.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'stats_screen.dart';
import 'match_page.dart';
import 'theme.dart';
import 'ticker_strip.dart';
import 'teams_screen.dart';
import 'widgets.dart';
import 'your_highlights_tab.dart';
import 'your_tournaments_tab.dart';

class CricketScreen extends StatefulWidget {
  const CricketScreen({super.key, this.firstTab = 0});

  /// 1 opens the tournaments.
  final int firstTab;

  @override
  State<CricketScreen> createState() => _CricketScreenState();
}

class _CricketScreenState extends State<CricketScreen> {
  List<Match> _matches = [];
  List<Team> _teams = [];
  Map<String, LiveScore> _scores = {};
  /// The Matches tab's chip: 0 live, 1 upcoming, 2 past.
  int _tab = 0;
  bool _loading = true;
  bool _shown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Each time this tab comes up: a match may have been started, scored or
    // deleted from Home in the meantime.
    final shown =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    if (shown && !_shown) _load();
    _shown = shown;
  }

  /// Pulled down: what others did since is only on the server.
  Future<void> _pull() async {
    await AppScope.of(context).repository.refresh();
    if (mounted) await _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    unawaited(ScoringLock.refreshMine(repo.client));
    final results = await Future.wait([
      repo.getMatches(),
      repo.getTeams(),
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
      _scores = scores;
      _loading = false;
    });
  }

  Team? _team(String id) => _teams.where((t) => t.id == id).firstOrNull;

  void _open(Widget page) => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)),
  );

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      initialIndex: widget.firstTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Your cricket'),
          actions: [
            IconButton(
              tooltip: 'Leaderboard',
              onPressed: () => _open(const StatsScreen()),
              icon: const Icon(Icons.emoji_events_outlined),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Matches'),
              Tab(text: 'Tournaments'),
              Tab(text: 'Teams'),
              Tab(text: 'Stats'),
              Tab(text: 'Highlights'),
            ],
          ),
        ),
        // Each tab loads on its own, so a slow list never holds up another.
        body: TabBarView(
          children: [
            _loading
                ? const CricketSkeleton()
                : Stack(
                    children: [
                      RefreshIndicator(
                        onRefresh: _pull,
                        child: _matchesTab(context),
                      ),
                      if (AppScope.of(context).isLoggedIn)
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: FloatingTabBar.topOf(context) + 9,
                          child: CricketCalendarBar(
                            onTap: () => _open(const CricketCalendarScreen()),
                          ),
                        ),
                    ],
                  ),
            const YourTournamentsTab(),
            const TeamsScreen(embedded: true),
            const StatsScreen(embedded: true),
            const HighlightsTab(),
          ],
        ),
      ),
    );
  }

  Widget _goLiveCard(BuildContext context) {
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
            child: Icon(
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
                Text(
                  'Go Live',
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Show your match to everybody, with the live score on it.',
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
            onPressed: () => showGoLive(context),
            child: const Text('Start', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  /// Live, upcoming (set up, not started) or past matches.
  bool _shows(Match m) => switch (_tab) {
    0 => m.status == MatchStatus.live,
    1 => m.status == MatchStatus.setup,
    _ => m.status == MatchStatus.completed || m.status == MatchStatus.abandoned,
  };

  Widget _matchesTab(BuildContext context) {
    final shown = _matches.where(_shows).toList();
    final scheme = Theme.of(context).colorScheme;
    Widget chip(int value, String label) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _tab == value,
        showCheckmark: false,
        selectedColor: AppColors.neonSoft,
        side: BorderSide(
          color: _tab == value ? AppColors.teal : scheme.outlineVariant,
        ),
        onSelected: (_) => setState(() => _tab = value),
      ),
    );
    final empty = switch (_tab) {
      0 => 'No match in progress.',
      1 => 'No upcoming match.',
      _ => 'No past matches yet.',
    };
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        AppScope.of(context).isLoggedIn
            ? FloatingTabBar.topOf(context) + 9 + CricketCalendarBar.room
            : AppLayout.navClearance,
      ),
      children: [
        StaggeredEntrance(index: 0, child: const TickerStrip()),
        StaggeredEntrance(index: 0, child: const LiveStrip()),
        StaggeredEntrance(index: 1, child: _goLiveCard(context)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    chip(0, 'Live'),
                    chip(1, 'Upcoming'),
                    chip(2, 'Past'),
                  ],
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: () => _open(const MatchesScreen()),
              child: const Text('All matches'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (shown.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    Icons.sports_cricket_outlined,
                    size: 34,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    empty,
                    style: const TextStyle(fontWeight: FontWeight.w700),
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
          )
        else
          for (final entry in shown.asMap().entries)
            StaggeredEntrance(
              index: 2 + entry.key,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: MatchCard(
                  match: entry.value,
                  teamA: _team(entry.value.teamAId),
                  teamB: _team(entry.value.teamBId),
                  score: _scores[entry.value.id],
                  onTap: () => _open(matchPage(entry.value)),
                ),
              ),
            ),
      ],
    );
  }
}
