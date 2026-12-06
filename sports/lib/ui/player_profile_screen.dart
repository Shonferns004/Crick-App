import 'package:flutter/material.dart';

import '../data/follow_store.dart';
import '../data/models.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'match_center_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class PlayerProfileScreen extends StatefulWidget {
  const PlayerProfileScreen({super.key, required this.player});

  final Player player;

  @override
  State<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends State<PlayerProfileScreen> {
  final _followStore = FollowStore();
  Team? _team;
  List<Match> _matches = [];
  Map<String, Map<String, LiveScore>> _scores = {};
  bool _following = false;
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
    final repo = AppScope.of(context).repository;
    final teams = await repo.getTeams();
    final matches = await repo.getMatches();
    final followed = await _followStore.ids();
    final team = teams.where((t) => t.id == widget.player.teamId).firstOrNull;
    final involved =
        matches.where((m) {
          if (team == null) return false;
          return m.teamAId == team.id || m.teamBId == team.id;
        }).toList()..sort(
          (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
            a.createdAt ?? DateTime(0),
          ),
        );
    final reader = LiveScoreReader(repo);
    final scores = <String, Map<String, LiveScore>>{};
    for (final match in involved.take(8)) {
      final innings = await reader.all(match);
      if (innings.isNotEmpty) {
        scores[match.id] = {
          for (final score in innings) score.battingTeamId: score,
        };
      }
    }
    if (!mounted) return;
    setState(() {
      _team = team;
      _matches = involved;
      _scores = scores;
      _following = followed.contains(widget.player.id);
      _loading = false;
    });
  }

  Future<void> _toggleFollow() async {
    final next = await _followStore.toggle(widget.player.id);
    if (!mounted) return;
    setState(() => _following = next.contains(widget.player.id));
  }

  void _openMatch(Match match) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MatchCenterScreen(matchId: match.id)),
    );
  }

  int get _liveCount =>
      _matches.where((m) => m.status == MatchStatus.live).length;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final player = widget.player;
    final initial = player.name.isEmpty ? '?' : player.name.substring(0, 1);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Player profile'),
        actions: [
          IconButton(
            tooltip: _following ? 'Unfollow' : 'Follow',
            onPressed: _toggleFollow,
            icon: Icon(
              _following
                  ? Icons.person_remove_rounded
                  : Icons.person_add_alt_1_rounded,
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 34,
                            backgroundColor: (_team?.color ?? scheme.primary)
                                .withValues(alpha: 0.25),
                            child: Text(
                              initial.toUpperCase(),
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                color: _team?.color ?? scheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  player.name,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${player.role.label} · ${_team?.name ?? 'No team'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${player.battingStyle.short} · ${player.bowlingStyle.label}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _ProfileCount(
                            value: '${_matches.length}',
                            label: 'Matches',
                          ),
                          _ProfileCount(
                            value: '$_liveCount',
                            label: 'Live now',
                          ),
                          _ProfileCount(
                            value: _following ? 'YES' : 'NO',
                            label: 'Following',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: _following
                            ? OutlinedButton.icon(
                                onPressed: _toggleFollow,
                                icon: const Icon(Icons.check_rounded, size: 18),
                                label: const Text('Following'),
                              )
                            : FilledButton.icon(
                                onPressed: _toggleFollow,
                                icon: const Icon(
                                  Icons.person_add_alt_1_rounded,
                                  size: 18,
                                ),
                                label: const Text('Follow player'),
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (_matches.any((m) => m.status == MatchStatus.live)) ...[
                  const SectionHeader(title: 'Live now'),
                  for (final match in _matches.where(
                    (m) => m.status == MatchStatus.live,
                  ))
                    _MatchRow(
                      match: match,
                      team: _team,
                      scores: _scores[match.id],
                      onTap: () => _openMatch(match),
                      live: true,
                    ),
                  const SizedBox(height: 14),
                ],
                const SectionHeader(title: 'Recent matches'),
                if (_matches.isEmpty)
                  EmptyState(
                    icon: Icons.sports_cricket_outlined,
                    title: 'No matches yet',
                    body:
                        'Matches involving ${player.name} will appear here once they play.',
                  )
                else
                  for (final match
                      in _matches
                          .where((m) => m.status != MatchStatus.live)
                          .take(8))
                    _MatchRow(
                      match: match,
                      team: _team,
                      scores: _scores[match.id],
                      onTap: () => _openMatch(match),
                    ),
              ],
            ),
    );
  }
}

class _ProfileCount extends StatelessWidget {
  const _ProfileCount({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({
    required this.match,
    required this.team,
    required this.scores,
    required this.onTap,
    this.live = false,
  });

  final Match match;
  final Team? team;
  final Map<String, LiveScore>? scores;
  final VoidCallback onTap;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final innings = scores?.values.toList() ?? const <LiveScore>[];
    final score = innings.isEmpty ? null : innings.last;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                if (live)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Pill(text: 'LIVE', color: AppColors.red, dot: true),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        live
                            ? 'Live match'
                            : (match.resultText.isEmpty
                                  ? 'Match completed'
                                  : match.resultText),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${match.overs} overs · ${match.venue.isEmpty ? 'Local ground' : match.venue}',
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (score != null)
                  Text(
                    '${score.runs}/${score.wickets}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
