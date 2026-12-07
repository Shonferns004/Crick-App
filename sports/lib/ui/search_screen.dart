import 'package:flutter/material.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'community_screen.dart';
import 'matches_screen.dart';
import 'scoring_screen.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'stats_screen.dart';
import 'teams_screen.dart';
import 'match_center_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  List<Team> _teams = [];
  List<Player> _players = [];
  List<Match> _matches = [];
  String _query = '';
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

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final results = await Future.wait([
      repo.getTeams(),
      repo.getPlayers(),
      repo.getMatches(),
    ]);
    if (!mounted) return;
    setState(() {
      _teams = results[0] as List<Team>;
      _players = results[1] as List<Player>;
      _matches = results[2] as List<Match>;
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

  int _teamCount(String id) => _players.where((p) => p.teamId == id).length;

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final teams = q.isEmpty
        ? <Team>[]
        : _teams
              .where(
                (t) =>
                    t.name.toLowerCase().contains(q) ||
                    t.shortName.toLowerCase().contains(q),
              )
              .toList();
    final players = q.isEmpty
        ? <Player>[]
        : _players
              .where(
                (p) =>
                    p.name.toLowerCase().contains(q) ||
                    p.role.label.toLowerCase().contains(q) ||
                    (_team(p.teamId)?.name.toLowerCase().contains(q) ?? false),
              )
              .toList();
    final matches = q.isEmpty
        ? <Match>[]
        : _matches.where((m) {
            final a = _team(m.teamAId)?.name.toLowerCase() ?? '';
            final b = _team(m.teamBId)?.name.toLowerCase() ?? '';
            return a.contains(q) ||
                b.contains(q) ||
                m.venue.toLowerCase().contains(q);
          }).toList();

    return Scaffold(
      appBar: AppBar(titleSpacing: 0, title: _searchField(context)),
      body: _loading
          ? const SearchSkeleton()
          : q.isEmpty
          ? _idle(context)
          : _results(context, teams, players, matches),
    );
  }

  Widget _searchField(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 44,
      margin: const EdgeInsets.only(right: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
      ),
      child: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        textAlignVertical: TextAlignVertical.center,
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          hintText: 'Search teams, players, matches',
          hintStyle: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 42,
            minHeight: 40,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  onPressed: () {
                    _controller.clear();
                    setState(() => _query = '');
                  },
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 38,
            minHeight: 40,
          ),
          filled: false,
          isDense: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
        ),
        style: const TextStyle(fontSize: 13.5),
      ),
    );
  }

  Widget _idle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: staggeredChildren([
        Text(
          'Search players, teams and matches across this phone.',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: 'Quick links'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _quickAction(
              context,
              Icons.groups_rounded,
              'Teams',
              const TeamsScreen(),
            ),
            _quickAction(
              context,
              Icons.sports_cricket_rounded,
              'Matches',
              const MatchesScreen(),
            ),
            _quickAction(
              context,
              Icons.emoji_events_rounded,
              'Leaderboard',
              const StatsScreen(),
            ),
            _quickAction(
              context,
              Icons.forum_rounded,
              'Community',
              const CommunityScreen(),
            ),
          ],
        ),
      ]),
    );
  }

  Widget _quickAction(
    BuildContext context,
    IconData icon,
    String label,
    Widget page,
  ) {
    return ActionChip(
      avatar: Icon(
        icon,
        size: 17,
        color: Theme.of(context).colorScheme.primary,
      ),
      label: Text(label),
      onPressed: () => _open(page),
    );
  }

  Widget _results(
    BuildContext context,
    List<Team> teams,
    List<Player> players,
    List<Match> matches,
  ) {
    if (teams.isEmpty && players.isEmpty && matches.isEmpty) {
      return const EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No results',
        body: 'Try a team, player or venue name.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: staggeredChildren([
        if (teams.isNotEmpty) ...[
          SectionHeader(title: 'Teams Ã‚Â· ${teams.length}'),
          ...teams.map(_teamTile),
          const SizedBox(height: 18),
        ],
        if (players.isNotEmpty) ...[
          SectionHeader(title: 'Players Ã‚Â· ${players.length}'),
          ...players.take(12).map(_playerTile),
          const SizedBox(height: 18),
        ],
        if (matches.isNotEmpty) ...[
          SectionHeader(title: 'Matches Ã‚Â· ${matches.length}'),
          ...matches.take(10).map(_matchTile),
        ],
      ]),
    );
  }

  Widget _teamTile(Team team) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: TeamBadge(team: team, size: 38),
        title: Text(
          team.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
        subtitle: Text(
          '${_teamCount(team.id)} players Ã‚Â· ${team.shortName}',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
        onTap: () => _open(TeamDetailScreen(team: team)),
      ),
    );
  }

  Widget _playerTile(Player player) {
    final scheme = Theme.of(context).colorScheme;
    final team = _team(player.teamId);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: CircleAvatar(
          radius: 19,
          backgroundColor: scheme.primaryContainer,
          child: Text(
            player.name.isEmpty
                ? '?'
                : player.name.substring(0, 1).toUpperCase(),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: scheme.primary,
            ),
          ),
        ),
        title: Text(
          player.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
        subtitle: Text(
          '${player.role.label}${team == null ? '' : ' Ã‚Â· ${team.name}'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
        onTap: () => _showPlayer(player),
      ),
    );
  }

  Widget _matchTile(Match match) {
    final scheme = Theme.of(context).colorScheme;
    final live = match.status == MatchStatus.live;
    final a = _team(match.teamAId)?.name ?? 'Team A';
    final b = _team(match.teamBId)?.name ?? 'Team B';
    final accent = live ? AppColors.red : scheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.sports_cricket_rounded, color: accent, size: 20),
        ),
        title: Text(
          '$a vs $b',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        subtitle: Text(
          '${match.venue.isEmpty ? 'Local ground' : match.venue} Ã‚Â· ${match.overs} overs',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
        onTap: () => _open(
          live
              ? ScoringScreen(matchId: match.id)
              : MatchCenterScreen(matchId: match.id),
        ),
      ),
    );
  }

  void _showPlayer(Player player) {
    final scheme = Theme.of(context).colorScheme;
    final team = _team(player.teamId);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      player.name.isEmpty
                          ? '?'
                          : player.name.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          player.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          player.role.label,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _detailRow(context, 'Batting', player.battingStyle.label),
              _detailRow(context, 'Bowling', player.bowlingStyle.label),
              _detailRow(context, 'Team', team?.name ?? 'No team'),
              if (team != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    _open(TeamDetailScreen(team: team));
                  },
                  icon: const Icon(Icons.groups_rounded),
                  label: const Text('Open team'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
