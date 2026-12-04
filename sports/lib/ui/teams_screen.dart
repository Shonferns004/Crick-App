import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'widgets.dart';

const _uuid = Uuid();

class TeamsScreen extends StatefulWidget {
  const TeamsScreen({super.key});

  @override
  State<TeamsScreen> createState() => _TeamsScreenState();
}

class _TeamsScreenState extends State<TeamsScreen> {
  List<Team> _teams = [];
  Map<String, int> _playerCounts = {};
  bool _started = false;
  bool _loading = true;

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
    final players = await repo.getPlayers();
    final counts = <String, int>{};
    for (final p in players) {
      if (p.teamId != null) counts[p.teamId!] = (counts[p.teamId!] ?? 0) + 1;
    }
    if (!mounted) return;
    setState(() {
      _teams = teams;
      _playerCounts = counts;
      _loading = false;
    });
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Teams'),
        actions: [
          IconButton(
            tooltip: 'New team',
            onPressed: () => _open(const TeamEditorScreen()),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: _loading
          ? const TeamListSkeleton()
          : _teams.isEmpty
          ? EmptyState(
              icon: Icons.groups_outlined,
              title: 'No teams yet',
              body: 'A team holds your players. Create one for each side you play for.',
              action: FilledButton.icon(
                onPressed: () => _open(const TeamEditorScreen()),
                icon: const Icon(Icons.add),
                label: const Text('Create team'),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                itemCount: _teams.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final team = _teams[i];
                  final count = _playerCounts[team.id] ?? 0;
                  return StaggeredEntrance(
                    index: i,
                    child: Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        leading: TeamBadge(team: team, size: 46),
                        title: Text(
                          team.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '$count player${count == 1 ? '' : 's'}  ·  ${team.shortName}',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(TeamDetailScreen(team: team)),
                      ),
                    ),
                  );
                },
              ),
            ),
      floatingActionButton: _teams.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _open(const TeamEditorScreen()),
              icon: const Icon(Icons.add),
              label: const Text('New team'),
            ),
    );
  }
}

class TeamEditorScreen extends StatefulWidget {
  const TeamEditorScreen({super.key, this.team});

  final Team? team;

  @override
  State<TeamEditorScreen> createState() => _TeamEditorScreenState();
}

class _TeamEditorScreenState extends State<TeamEditorScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.team?.name ?? '',
  );
  late final TextEditingController _short = TextEditingController(
    text: widget.team?.shortName ?? '',
  );
  late int _color = widget.team?.colorValue ?? 0xFF0B6B3A;
  bool _saving = false;

  static const _palette = [
    0xFF0B6B3A,
    0xFF1F6FEB,
    0xFFB3261E,
    0xFF7B1FA2,
    0xFFEF6C00,
    0xFF00838F,
    0xFF37474F,
    0xFF8D6E63,
  ];

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _saving = true);
    final team = Team(
      id: widget.team?.id ?? _uuid.v4(),
      name: name,
      shortName:
          (_short.text.trim().isEmpty
                  ? name.substring(0, name.length >= 3 ? 3 : name.length)
                  : _short.text.trim())
              .toUpperCase(),
      colorValue: _color,
      createdAt: widget.team?.createdAt ?? DateTime.now(),
    );
    try {
      await AppScope.of(context).repository.upsertTeam(team);
      if (mounted) Navigator.of(context).pop(team);
    } catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.team == null ? 'New team' : 'Edit team'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Team name',
              hintText: 'e.g. Riverside XI',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _short,
            textCapitalization: TextCapitalization.characters,
            maxLength: 4,
            decoration: const InputDecoration(
              labelText: 'Short name',
              hintText: 'RXI',
            ),
          ),
          const SizedBox(height: 8),
          Text('Colour', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _palette.map((c) {
              final selected = c == _color;
              return GestureDetector(
                onTap: () => setState(() => _color = c),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                  ),
                  child: selected
                      ? const Icon(Icons.check, color: Colors.white, size: 20)
                      : null,
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 28),
          FilledButton(
            onPressed: _saving || _name.text.trim().isEmpty ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save team'),
          ),
        ],
      ),
    );
  }
}

class TeamDetailScreen extends StatefulWidget {
  const TeamDetailScreen({super.key, required this.team});

  final Team team;

  @override
  State<TeamDetailScreen> createState() => _TeamDetailScreenState();
}

class _TeamDetailScreenState extends State<TeamDetailScreen> {
  List<Player> _players = [];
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
    final players = await repo.getPlayers(teamId: widget.team.id);
    if (!mounted) return;
    setState(() {
      _players = players;
      _loading = false;
    });
  }

  Future<void> _addPlayer() async {
    final player = await showModalBottomSheet<Player>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PlayerEditorSheet(teamId: widget.team.id),
    );
    if (player != null) {
      final repo = AppScope.of(context).repository;
      try {
        await repo.upsertPlayer(player);
        if (mounted) _load();
      } catch (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    }
  }

  Future<void> _deleteTeam() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete team?'),
        content: const Text(
          'Players stay in your list but are removed from this team.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await AppScope.of(context).repository.deleteTeam(widget.team.id);
        if (mounted) Navigator.of(context).pop();
      } catch (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.team.name),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'delete') await _deleteTeam();
              if (v == 'edit' && mounted) {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TeamEditorScreen(team: widget.team),
                  ),
                );
                if (mounted) _load();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit team')),
              PopupMenuItem(value: 'delete', child: Text('Delete team')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: widget.team.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                TeamBadge(team: widget.team, size: 54),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.team.name,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_players.length} in squad',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const Expanded(child: SectionHeader(title: 'Squad')),
                TextButton.icon(
                  onPressed: _addPlayer,
                  icon: const Icon(Icons.person_add, size: 18),
                  label: const Text('Add'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const TeamListSkeleton()
                : _players.isEmpty
                ? EmptyState(
                    icon: Icons.person_add_alt,
                    title: 'Empty squad',
                    body: 'Add at least two players to play a match.',
                    action: FilledButton.icon(
                      onPressed: _addPlayer,
                      icon: const Icon(Icons.add),
                      label: const Text('Add player'),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: _players.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final p = _players[i];
                      return StaggeredEntrance(
                        index: i,
                        child: Card(
                          child: ListTile(
                            title: Text(
                              p.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${p.role.label} · ${p.battingStyle.short}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                try {
                                  await AppScope.of(context).repository
                                      .deletePlayer(p.id);
                                  if (mounted) _load();
                                } catch (err) {
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        err.toString().replaceFirst(
                                          'Exception: ',
                                          '',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                          ),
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

class PlayerEditorSheet extends StatefulWidget {
  const PlayerEditorSheet({super.key, required this.teamId, this.player});

  final String teamId;
  final Player? player;

  @override
  State<PlayerEditorSheet> createState() => _PlayerEditorSheetState();
}

class _PlayerEditorSheetState extends State<PlayerEditorSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.player?.name ?? '',
  );
  late PlayerRole _role = widget.player?.role ?? PlayerRole.batter;
  late BattingStyle _batting =
      widget.player?.battingStyle ?? BattingStyle.rightHanded;
  late BowlingStyle _bowling = widget.player?.bowlingStyle ?? BowlingStyle.none;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 4,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.player == null ? 'Add player' : 'Edit player',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Player name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<PlayerRole>(
            initialValue: _role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: PlayerRole.values
                .map((e) => DropdownMenuItem(value: e, child: Text(e.label)))
                .toList(),
            onChanged: (v) => setState(() => _role = v ?? _role),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<BattingStyle>(
            initialValue: _batting,
            decoration: const InputDecoration(labelText: 'Batting'),
            items: BattingStyle.values
                .map((e) => DropdownMenuItem(value: e, child: Text(e.label)))
                .toList(),
            onChanged: (v) => setState(() => _batting = v ?? _batting),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<BowlingStyle>(
            initialValue: _bowling,
            decoration: const InputDecoration(labelText: 'Bowling'),
            items: BowlingStyle.values
                .map((e) => DropdownMenuItem(value: e, child: Text(e.label)))
                .toList(),
            onChanged: (v) => setState(() => _bowling = v ?? _bowling),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _name.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).pop(
                    Player(
                      id: widget.player?.id ?? _uuid.v4(),
                      name: _name.text.trim(),
                      role: _role,
                      battingStyle: _batting,
                      bowlingStyle: _bowling,
                      teamId: widget.teamId,
                      createdAt: widget.player?.createdAt ?? DateTime.now(),
                    ),
                  ),
            child: Text(widget.player == null ? 'Add to squad' : 'Save'),
          ),
        ],
      ),
    );
  }
}
