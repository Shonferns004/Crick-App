import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/social_store.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'community_screen.dart';
import 'go_live_screen.dart';
import 'live_strip.dart';
import 'match_setup_screen.dart';
import 'matches_screen.dart';
import 'profile_screen.dart';
import 'scoring_screen.dart';
import 'scorecard_screen.dart';
import 'stats_screen.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'ticker_strip.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Match> _matches = [];
  List<Team> _teams = [];
  List<Player> _players = [];
  List<SocialPost> _feed = [];
  Map<String, LiveScore> _scores = {};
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
      repo.getPlayers(),
    ]);
    final feed = await SocialStore().posts();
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
      _players = results[2] as List<Player>;
      _feed = feed.take(2).toList();
      _scores = scores;
      _loading = false;
    });
  }

  Team? _team(String? id) {
    if (id == null) return null;
    for (final t in _teams) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final live = _matches.where((m) => m.status == MatchStatus.live).toList();
    final recent = _matches.where((m) => m.status == MatchStatus.completed).take(3).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              _header(context, state),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 6),
                    const TickerStrip(),
                    const LiveStrip(),
                    _startCard(context),
                    const SizedBox(height: 22),
                    if (live.isNotEmpty) ...[
                      SectionHeader(
                        title: 'Live matches',
                        action: TextButton(
                          onPressed: () => _open(const MatchesScreen()),
                          child: const Text('View all'),
                        ),
                      ),
                      SizedBox(
                        height: 172,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: live.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 10),
                          itemBuilder: (context, i) {
                            final m = live[i];
                            return LiveMatchCard(
                              match: m,
                              teamA: _team(m.teamAId),
                              teamB: _team(m.teamBId),
                              score: _scores[m.id],
                              onTap: () => _open(ScoringScreen(matchId: m.id)),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],
                    const SectionHeader(title: 'Quick actions'),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: QuickActionTile(
                                icon: Icons.groups_rounded,
                                label: 'Teams',
                                color: AppColors.teal,
                                onTap: () => _open(const TeamsScreen()),
                              ),
                            ),
                            Expanded(
                              child: QuickActionTile(
                                icon: Icons.fiber_new_rounded,
                                label: 'New match',
                                color: AppColors.red,
                                onTap: () => _open(const MatchSetupScreen()),
                              ),
                            ),
                            Expanded(
                              child: QuickActionTile(
                                icon: Icons.emoji_events_rounded,
                                label: 'Leaderboard',
                                color: AppColors.amber,
                                onTap: () => _open(const StatsScreen()),
                              ),
                            ),
                            Expanded(
                              child: QuickActionTile(
                                icon: Icons.podcasts_rounded,
                                label: 'Go Live',
                                color: AppColors.red,
                                onTap: () => _open(const GoLiveScreen()),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Row(children: [
                      Expanded(child: StatTile(label: 'Matches', value: '${_matches.length}')),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'Teams', value: '${_teams.length}')),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'Players', value: '${_players.length}')),
                    ]),
                    if (_feed.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      SectionHeader(
                        title: 'From the community',
                        action: TextButton(
                          onPressed: () => _open(const CommunityScreen()),
                          child: const Text('Open'),
                        ),
                      ),
                      ..._feed.map((p) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 13,
                                          backgroundColor: scheme.primaryContainer,
                                          child: Text(
                                            p.author.isEmpty ? '?' : p.author.substring(0, 1).toUpperCase(),
                                            style: TextStyle(
                                                fontSize: 11, fontWeight: FontWeight.w800, color: scheme.primary),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(p.author,
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                                        const Spacer(),
                                        if (p.tag != null)
                                          Pill(text: p.tag!.name.toUpperCase(), color: AppColors.teal),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(p.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                                    const SizedBox(height: 2),
                                    Text(p.body,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 12, height: 1.35, color: scheme.onSurfaceVariant)),
                                  ],
                                ),
                              ),
                            ),
                          )),
                    ],
                    if (recent.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      SectionHeader(
                        title: 'Recent results',
                        action: TextButton(
                          onPressed: () => _open(const MatchesScreen()),
                          child: const Text('See all'),
                        ),
                      ),
                      ...recent.map((m) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: MatchCard(
                              match: m,
                              teamA: _team(m.teamAId),
                              teamB: _team(m.teamBId),
                              onTap: () => _open(ScorecardScreen(matchId: m.id)),
                            ),
                          )),
                    ],
                    if (!_loading && _matches.isEmpty) ...[
                      const SizedBox(height: 26),
                      EmptyState(
                        icon: Icons.sports_cricket_outlined,
                        title: 'No matches yet',
                        body: 'Create two teams, add your squad, and score your first game. Everything stays on this phone.',
                        action: FilledButton.icon(
                          onPressed: () => _open(const TeamsScreen()),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Create a team'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AppState state) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [scheme.primary, Color.lerp(scheme.primary, Colors.black, 0.32)!],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.sports_cricket_rounded, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CRICKET SCORER',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.2,
                      color: scheme.onSurface,
                    )),
                Text('Hey ${state.userName}, ready to play?',
                    style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          _circleIcon(context, Icons.cloud_outlined, () => _open(const ProfileScreen())),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _open(const ProfileScreen()),
            child: CircleAvatar(
              radius: 20,
              backgroundColor: scheme.primaryContainer,
              child: Text(
                state.userName.isEmpty ? '?' : state.userName.substring(0, 1).toUpperCase(),
                style: TextStyle(fontWeight: FontWeight.w800, color: scheme.primary, fontSize: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circleIcon(BuildContext context, IconData icon, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 20, color: scheme.onSurface)),
      ),
    );
  }

  Widget _startCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: [scheme.primary, Color.lerp(scheme.primary, Colors.black, 0.32)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.22), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _open(_teams.length < 2 ? const TeamsScreen() : const MatchSetupScreen()),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_teams.length < 2 ? 'Set up your teams' : 'Start a match',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                      const SizedBox(height: 4),
                      Text(
                        _teams.length < 2
                            ? 'Add two squads and you are one tap from scoring.'
                            : 'Ball by ball scoring, works with zero signal.',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5, height: 1.35),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_teams.length < 2 ? Icons.groups_rounded : Icons.play_arrow_rounded,
                                size: 16, color: Colors.white),
                            const SizedBox(width: 5),
                            Text(_teams.length < 2 ? 'Create team' : 'Start scoring',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 30),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
