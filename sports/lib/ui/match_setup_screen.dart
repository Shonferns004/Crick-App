import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/match_api.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'scoring_screen.dart';
import 'skeletons.dart';
import 'teams_screen.dart';
import 'widgets.dart';

const _uuid = Uuid();

class MatchSetupScreen extends StatefulWidget {
  const MatchSetupScreen({super.key});

  @override
  State<MatchSetupScreen> createState() => _MatchSetupScreenState();
}

class _MatchSetupScreenState extends State<MatchSetupScreen> {
  List<Team> _teams = [];
  final Map<String, List<Player>> _squads = {};
  final Map<String, Set<String>> _selected = {};

  Team? _teamA;
  Team? _teamB;
  int _overs = 20;
  late final TextEditingController _venueCtrl = TextEditingController();
  String? _tossWinnerId;
  TossDecision _tossDecision = TossDecision.bat;
  bool _loading = true;
  bool _started = false;
  bool _creating = false;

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
    final teams = await repo.getTeams();
    for (final t in teams) {
      final squad = await repo.getPlayers(teamId: t.id);
      _squads[t.id] = squad;
      _selected[t.id] = squad.map((p) => p.id).toSet();
    }
    if (!mounted) return;
    setState(() {
      _teams = teams;
      if (teams.length >= 2) {
        _teamA ??= teams[0];
        _teamB ??= teams[1];
        _tossWinnerId ??= _teamA!.id;
      }
      _loading = false;
    });
  }

  int get _squadASize => _selected[_teamA?.id]?.length ?? 0;
  int get _squadBSize => _selected[_teamB?.id]?.length ?? 0;
  bool get _canStart =>
      _teamA != null &&
      _teamB != null &&
      _teamA!.id != _teamB!.id &&
      _squadASize >= 2 &&
      _squadBSize >= 2;

  Future<void> _start() async {
    if (!_canStart || _creating) return;
    setState(() => _creating = true);
    final repo = AppScope.of(context).repository;
    final match = Match(
      id: _uuid.v4(),
      teamAId: _teamA!.id,
      teamBId: _teamB!.id,
      overs: _overs,
      tossWinnerId: _tossWinnerId ?? _teamA!.id,
      tossDecision: _tossDecision,
      venue: _venueCtrl.text.trim(),
      createdAt: DateTime.now(),
    );
    await repo.upsertMatch(match);

    final players = <MatchPlayer>[];
    for (final teamId in [_teamA!.id, _teamB!.id]) {
      final ids = _selected[teamId]!.toList();
      for (var i = 0; i < ids.length; i++) {
        players.add(
          MatchPlayer(
            matchId: match.id,
            teamId: teamId,
            playerId: ids[i],
            battingOrder: i,
          ),
        );
      }
    }
    await repo.setMatchPlayers(match.id, players);

    // The match must exist in Supabase before scoring starts.
    final saved = await MatchApi(repo).push(match.id);
    if (!saved) {
      if (!mounted) return;
      setState(() => _creating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot save the match online. Check your connection.'),
        ),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ScoringScreen(matchId: match.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('New match')),
      body: _loading
          ? const MatchSetupSkeleton()
          : _teams.length < 2
          ? const EmptyState(
              icon: Icons.groups_outlined,
              title: 'Two teams needed',
              body: 'Create two teams with at least two players each, then come back.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
              children: [
                const SectionHeader(title: 'Teams'),
                _TeamPicker(
                  label: 'Team A',
                  teams: _teams,
                  value: _teamA,
                  exclude: _teamB?.id,
                  onChanged: (t) => setState(() {
                    _teamA = t;
                    if (_tossWinnerId == null) _tossWinnerId = t!.id;
                  }),
                ),
                const SizedBox(height: 12),
                _TeamPicker(
                  label: 'Team B',
                  teams: _teams,
                  value: _teamB,
                  exclude: _teamA?.id,
                  onChanged: (t) => setState(() => _teamB = t),
                ),
                if (_squadASize < 2 || _squadBSize < 2) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: scheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Each team needs at least 2 players before a match can start.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const TeamsScreen(),
                              ),
                            );
                            if (mounted) _load();
                          },
                          child: const Text('Add'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                const SectionHeader(title: 'Format'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Overs per innings',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            IconButton(
                              onPressed: _overs > 1
                                  ? () => setState(() => _overs--)
                                  : null,
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            SizedBox(
                              width: 34,
                              child: Text(
                                '$_overs',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: _overs < 50
                                  ? () => setState(() => _overs++)
                                  : null,
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ],
                        ),
                        const Divider(),
                        TextField(
                          controller: _venueCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Ground / venue',
                            hintText: 'Optional',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                const SectionHeader(title: 'Toss'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: _tossWinnerId,
                          decoration: const InputDecoration(
                            labelText: 'Toss won by',
                          ),
                          items: [_teamA, _teamB]
                              .whereType<Team>()
                              .map(
                                (t) => DropdownMenuItem(
                                  value: t.id,
                                  child: Text(t.name),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _tossWinnerId = v),
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<TossDecision>(
                          segments: const [
                            ButtonSegment(
                              value: TossDecision.bat,
                              label: Text('Bat first'),
                              icon: Icon(Icons.sports_cricket),
                            ),
                            ButtonSegment(
                              value: TossDecision.bowl,
                              label: Text('Bowl first'),
                              icon: Icon(Icons.sports_baseball),
                            ),
                          ],
                          selected: {_tossDecision},
                          onSelectionChanged: (s) =>
                              setState(() => _tossDecision = s.first),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                SectionHeader(
                  title: 'Playing XI · ${_squadASize + _squadBSize} selected',
                ),
                if (_teamA != null)
                  _SquadSelector(
                    team: _teamA!,
                    players: _squads[_teamA!.id] ?? [],
                    selected: _selected[_teamA!.id]!,
                    onChanged: (ids) =>
                        setState(() => _selected[_teamA!.id] = ids),
                  ),
                if (_teamB != null) ...[
                  const SizedBox(height: 10),
                  _SquadSelector(
                    team: _teamB!,
                    players: _squads[_teamB!.id] ?? [],
                    selected: _selected[_teamB!.id]!,
                    onChanged: (ids) =>
                        setState(() => _selected[_teamB!.id] = ids),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'Tip: the squad order becomes the batting order. Pick at least two players per side.',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: FilledButton.icon(
          onPressed: _canStart && !_creating ? _start : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(_creating ? 'Setting up...' : 'Start match'),
        ),
      ),
    );
  }
}

class _TeamPicker extends StatelessWidget {
  const _TeamPicker({
    required this.label,
    required this.teams,
    required this.value,
    required this.onChanged,
    this.exclude,
  });

  final String label;
  final List<Team> teams;
  final Team? value;
  final String? exclude;
  final ValueChanged<Team?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: value?.id,
      decoration: InputDecoration(labelText: label),
      items: teams
          .where((t) => t.id != exclude)
          .map((t) => DropdownMenuItem(value: t.id, child: Text(t.name)))
          .toList(),
      onChanged: (id) => onChanged(teams.where((t) => t.id == id).firstOrNull),
    );
  }
}

class _SquadSelector extends StatelessWidget {
  const _SquadSelector({
    required this.team,
    required this.players,
    required this.selected,
    required this.onChanged,
  });

  final Team team;
  final List<Player> players;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: TeamBadge(team: team, size: 34),
            title: Text(
              team.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: Text(
              '${selected.length}/${players.length}',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          ),
          const Divider(height: 1),
          if (players.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No players in this team yet.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            )
          else
            ...players.map((p) {
              final isSelected = selected.contains(p.id);
              return CheckboxListTile(
                dense: true,
                value: isSelected,
                title: Text(p.name),
                subtitle: Text(
                  '${p.role.label} · ${p.battingStyle.short}',
                  style: const TextStyle(fontSize: 11),
                ),
                onChanged: (v) {
                  final next = {...selected};
                  if (v == true) {
                    next.add(p.id);
                  } else {
                    next.remove(p.id);
                  }
                  onChanged(next);
                },
              );
            }),
        ],
      ),
    );
  }
}
