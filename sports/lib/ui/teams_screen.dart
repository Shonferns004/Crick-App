import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'contact_players_screen.dart';
import 'open_link_dialog.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'team_members_screen.dart';
import 'theme.dart';
import 'widgets.dart';

const _uuid = Uuid();

class TeamsScreen extends StatefulWidget {
  const TeamsScreen({super.key, this.embedded = false});

  /// Shown as a tab of "Your cricket", without its own title bar.
  final bool embedded;

  @override
  State<TeamsScreen> createState() => _TeamsScreenState();
}

class _TeamsScreenState extends State<TeamsScreen> {
  List<Team> _teams = [];
  Map<String, int> _playerCounts = {};
  bool _onTop = false;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also when the person comes back, for example after an invitation.
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    if (onTop && !_onTop) _load();
    _onTop = onTop;
  }

  Future<void> _load({bool fromServer = false}) async {
    final repo = AppScope.of(context).repository;
    // The teams are already on the phone. Only the very first time does the
    // list wait to hear which of them are mine; later that is filled in.
    final roles = TeamAccess.refresh(repo.client);
    if (fromServer) {
      await Future.wait<void>([roles, repo.refresh()]);
    } else if (TeamAccess.roles.value == null) {
      await roles;
    }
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

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Widget _teamCard(Team team, int index) {
    final scheme = Theme.of(context).colorScheme;
    final count = _playerCounts[team.id] ?? 0;
    final role = TeamAccess.roleOf(team.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: StaggeredEntrance(
        index: index,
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
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
            trailing: role == null
                ? const Icon(Icons.chevron_right)
                : Pill(text: teamRoleLabel(role), color: AppColors.teal),
            onTap: () => _open(TeamDetailScreen(team: team)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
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
          : ValueListenableBuilder(
              valueListenable: TeamAccess.roles,
              builder: (context, _, _) => _list(),
            ),
      floatingActionButton: _teams.isEmpty
          ? null
          : Padding(
              // Above the floating tab bar when this is a tab.
              padding: EdgeInsets.only(
                bottom: widget.embedded ? AppLayout.navClearance - 24 : 0,
              ),
              child: FloatingActionButton.extended(
                heroTag: null,
                onPressed: () => _open(const TeamEditorScreen()),
                icon: const Icon(Icons.add),
                label: const Text('New team'),
              ),
            ),
    );
  }

  Widget _list() {
    final mine = _teams.where((team) => TeamAccess.isMember(team.id)).toList();
    final others = _teams.where((team) => !TeamAccess.isMember(team.id)).toList();
    return RefreshIndicator(
      onRefresh: () => _load(fromServer: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, AppLayout.navClearance),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => openSharedLink(context),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('Have a link? Open it here'),
            ),
          ),
          const SizedBox(height: 4),
          const SectionHeader(title: 'My teams'),
          if (mine.isEmpty)
            EmptyState(
              icon: Icons.groups_outlined,
              title: 'No teams yet',
              body: 'Create your own team, or ask your captain for an invitation link.',
              action: FilledButton.icon(
                onPressed: () => _open(const TeamEditorScreen()),
                icon: const Icon(Icons.add),
                label: const Text('Create team'),
              ),
            ),
          for (final (i, team) in mine.indexed) _teamCard(team, i),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 10),
            const SectionHeader(title: 'Other teams'),
            for (final (i, team) in others.indexed) _teamCard(team, mine.length + i),
          ],
        ],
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
    if (name.length < 2) return;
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
        SnackBar(content: Text(friendlyError(err))),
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
            onPressed: _saving || _name.text.trim().length < 2 ? null : _save,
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
  late Team _team = widget.team;
  List<Player> _players = [];
  bool _loading = true;
  bool _started = false;
  bool _busy = false;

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
    if (TeamAccess.roles.value == null) await TeamAccess.refresh(repo.client);
    final players = await repo.getPlayers(teamId: widget.team.id);
    final teams = await repo.getTeams();
    if (!mounted) return;
    setState(() {
      _team = teams.where((t) => t.id == widget.team.id).firstOrNull ?? _team;
      _players = players;
      _loading = false;
    });
  }

  /// Runs one change; a refused one tells the person why.
  Future<bool> _change(Future<void> Function() action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await action();
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editPlayer([Player? player]) async {
    final repo = AppScope.of(context).repository;
    final edited = await showModalBottomSheet<Player>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        top: false,
        child: PlayerEditorSheet(teamId: _team.id, player: player),
      ),
    );
    if (edited == null || !mounted) return;
    if (await _change(() => repo.upsertPlayer(edited)) && mounted) _load();
  }

  Future<void> _addFromContacts() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ContactPlayersScreen(
          teamId: _team.id,
          teamName: _team.name,
          squad: {for (final player in _players) player.id: player.name},
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _removePlayer(Player player) async {
    final repo = AppScope.of(context).repository;
    final sure = await confirmTeamAction(
      context,
      title: 'Remove ${player.name}?',
      body: '${player.name} will no longer be in the ${_team.name} squad. '
          'Old scorecards do not change.',
      action: 'Remove',
    );
    if (!sure || !mounted) return;
    if (await _change(() => repo.deletePlayer(player.id)) && mounted) _load();
  }

  Future<void> _deleteTeam() async {
    final repo = AppScope.of(context).repository;
    final sure = await confirmTeamAction(
      context,
      title: 'Delete ${_team.name}?',
      body: 'The team and its squad are removed. This cannot be undone.',
      action: 'Delete',
    );
    if (!sure || !mounted) return;
    if (await _change(() => repo.deleteTeam(_team.id)) && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _leaveTeam() async {
    final repo = AppScope.of(context).repository;
    final sure = await confirmTeamAction(
      context,
      title: 'Leave ${_team.name}?',
      body: 'The team owner will be informed. You need a new invitation to join again.',
      action: 'Leave team',
    );
    if (!sure || !mounted) return;
    final left = await _change(() => TeamMembersApi(repo.client).leave(_team.id));
    if (!left) return;
    TeamAccess.update(_team.id, null);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: TeamAccess.roles,
    builder: (context, _, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final member = TeamAccess.isMember(_team.id);
    final owner = TeamAccess.isOwner(_team.id);
    final canEdit = TeamAccess.canEdit(_team.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(_team.name),
        actions: [
          if (member)
            IconButton(
              tooltip: 'Members',
              onPressed: () => _push(TeamMembersScreen(team: _team)),
              icon: const Icon(Icons.manage_accounts_outlined),
            ),
          if (member)
            PopupMenuButton<String>(
              enabled: !_busy,
              onSelected: (value) => switch (value) {
                'edit' => _push(TeamEditorScreen(team: _team)),
                'delete' => _deleteTeam(),
                _ => _leaveTeam(),
              },
              itemBuilder: (_) => [
                if (canEdit)
                  const PopupMenuItem(value: 'edit', child: Text('Edit team')),
                if (owner)
                  const PopupMenuItem(value: 'delete', child: Text('Delete team'))
                else
                  const PopupMenuItem(value: 'leave', child: Text('Leave team')),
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
              color: _team.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                TeamBadge(team: _team, size: 54),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _team.name,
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
                      if (!canEdit) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Only the owner, captain or manager can change this team.',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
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
                if (canEdit) ...[
                  TextButton.icon(
                    onPressed: _busy ? null : _addFromContacts,
                    icon: const Icon(Icons.contacts_outlined, size: 18),
                    label: const Text('Contacts'),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : _editPlayer,
                    icon: const Icon(Icons.person_add, size: 18),
                    label: const Text('Add'),
                  ),
                ],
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
                    body: canEdit
                        ? 'Add at least two players to play a match.'
                        : 'The captain has not added any players yet.',
                    action: canEdit
                        ? FilledButton.icon(
                            onPressed: _busy ? null : _editPlayer,
                            icon: const Icon(Icons.add),
                            label: const Text('Add player'),
                          )
                        : null,
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: _players.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final p = _players[i];
                      return StaggeredEntrance(
                        index: i,
                        child: Card(
                          child: ListTile(
                            onTap: canEdit && !_busy ? () => _editPlayer(p) : null,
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
                            trailing: canEdit
                                ? IconButton(
                                    tooltip: 'Remove player',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: _busy ? null : () => _removePlayer(p),
                                  )
                                : null,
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

  bool get _nameHasLetter =>
      RegExp(r'\p{L}', unicode: true).hasMatch(_name.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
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
              decoration: InputDecoration(
                labelText: 'Player name',
                // A name needs a letter: a phone number typed here by mistake
                // would otherwise become the player's name.
                errorText: _nameHasLetter || _name.text.trim().isEmpty
                    ? null
                    : 'Enter the player\'s name (letters, not only numbers).',
              ),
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
              onPressed: _name.text.trim().isEmpty || !_nameHasLetter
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
      ),
    );
  }
}
