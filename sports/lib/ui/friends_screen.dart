import 'package:flutter/material.dart';

import '../data/follow_store.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'player_profile_screen.dart';
import 'widgets.dart';

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final _followStore = FollowStore();
  final _search = TextEditingController();
  List<Player> _players = [];
  Map<String, Team> _teams = {};
  Set<String> _following = {};
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final allPlayers = await repo.getPlayers();
    final teams = await repo.getTeams();
    final matches = await repo.getMatches();
    final following = await _followStore.ids();
    final matchTeamIds = <String>{
      for (final match in matches) ...[match.teamAId, match.teamBId],
    };
    final players = allPlayers.where((player) {
      if (matchTeamIds.isEmpty || player.teamId == null) return true;
      return matchTeamIds.contains(player.teamId);
    }).toList();
    if (!mounted) return;
    setState(() {
      _players = players
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _teams = {for (final t in teams) t.id: t};
      _following = following;
      _loading = false;
    });
  }

  Future<void> _toggle(Player player) async {
    final next = await _followStore.toggle(player.id);
    if (!mounted) return;
    setState(() => _following = next);
  }

  void _open(Player player) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PlayerProfileScreen(player: player)),
    );
    if (!mounted) return;
    final following = await _followStore.ids();
    if (mounted) setState(() => _following = following);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = _search.text.trim().toLowerCase();
    final filtered = _players.where((p) {
      if (query.isEmpty) return true;
      final team = _teams[p.teamId]?.name ?? '';
      return p.name.toLowerCase().contains(query) ||
          team.toLowerCase().contains(query);
    }).toList();
    final following = filtered.where((p) => _following.contains(p.id)).toList();
    final suggestions = filtered
        .where((p) => !_following.contains(p.id))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Add friends')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search players or teams',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
                const SizedBox(height: 14),
                if (following.isNotEmpty) ...[
                  SectionHeader(
                    title: 'Following',
                    action: Pill(
                      text: '${following.length}',
                      color: scheme.primary,
                    ),
                  ),
                  for (final player in following)
                    _PlayerRow(
                      player: player,
                      team: _teams[player.teamId],
                      following: true,
                      onTap: () => _open(player),
                      onFollow: () => _toggle(player),
                    ),
                  const SizedBox(height: 14),
                ],
                SectionHeader(
                  title: 'Players you may know',
                  action: suggestions.isEmpty
                      ? null
                      : Text(
                          '${suggestions.length}',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                ),
                if (suggestions.isEmpty)
                  EmptyState(
                    icon: Icons.person_search_outlined,
                    title: following.isEmpty
                        ? 'No players yet'
                        : 'All caught up',
                    body: following.isEmpty
                        ? 'Players from your teams and matches will appear here.'
                        : 'You are following every player we found.',
                  )
                else
                  for (final player in suggestions)
                    _PlayerRow(
                      player: player,
                      team: _teams[player.teamId],
                      following: false,
                      onTap: () => _open(player),
                      onFollow: () => _toggle(player),
                    ),
              ],
            ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.player,
    required this.team,
    required this.following,
    required this.onTap,
    required this.onFollow,
  });

  final Player player;
  final Team? team;
  final bool following;
  final VoidCallback onTap;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                CircleAvatar(
                  radius: 21,
                  backgroundColor: (team?.color ?? scheme.primary).withValues(
                    alpha: 0.22,
                  ),
                  child: Text(
                    player.name.isEmpty
                        ? '?'
                        : player.name.substring(0, 1).toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: team?.color ?? scheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        player.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${player.role.label}${team == null ? '' : ' · ${team!.name}'}',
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
                following
                    ? OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: onFollow,
                        child: const Text('Following'),
                      )
                    : FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: onFollow,
                        child: const Text('Follow'),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
