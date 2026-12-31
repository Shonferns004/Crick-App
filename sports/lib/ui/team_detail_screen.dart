import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/contact_player.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/player_api.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'add_players_screen.dart';
import 'contact_players_screen.dart';
import 'person_avatar.dart';
import 'player_card.dart';
import 'skeletons.dart';
import 'squad_banner_screen.dart';
import 'start_match_shared.dart';
import 'team_members_screen.dart';
import 'team_profile_screen.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// The page of one team: its players, and for its owner, captain and managers
/// everything there is to change.
class TeamDetailScreen extends StatefulWidget {
  const TeamDetailScreen({
    super.key,
    required this.team,
    this.api = const PlayerApi(),
    this.openLink = openOutside,
  });

  final Team team;
  final PlayerApi api;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<TeamDetailScreen> createState() => _TeamDetailScreenState();
}

class _TeamDetailScreenState extends State<TeamDetailScreen> {
  late Team _team = widget.team;
  List<Player> _players = [];

  /// Who has joined, with their photo; empty until the server has answered.
  Map<String, SquadPlayer> _joined = {};
  bool _loading = true;
  bool _started = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    if (TeamAccess.roles.value == null) await TeamAccess.refresh(repo.client);
    await _show();
    final List<SquadPlayer> squad;
    try {
      squad = await widget.api.squad(widget.team.id);
    } catch (_) {
      return; // The names are there; who has joined is left out.
    }
    if (!mounted) return;
    // Somebody was added or removed on another phone.
    final known = {for (final player in _players) player.id};
    if (known.length != squad.length ||
        !squad.every((player) => known.contains(player.id))) {
      await repo.refresh();
      await _show();
    }
    if (!mounted) return;
    setState(() => _joined = {for (final player in squad) player.id: player});
  }

  /// What this phone knows, at once.
  Future<void> _show() async {
    if (!mounted) return;
    final repo = AppScope.of(context).repository;
    final players = await repo.getPlayers(teamId: widget.team.id);
    final teams = await repo.getTeams();
    if (!mounted) return;
    setState(() {
      _team = teams.where((t) => t.id == widget.team.id).firstOrNull ?? _team;
      final captain = players.where((p) => p.id == _team.captainId);
      _players = [
        ...captain,
        ...players.where((player) => player.id != _team.captainId),
      ];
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

  Future<void> _editPlayer(Player player) async {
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
    if (await _change(() => repo.upsertPlayer(edited)) && mounted) {
      unawaited(_load());
    }
  }

  Future<void> _setCaptain(Player? player) async {
    final repo = AppScope.of(context).repository;
    if (await _change(() => repo.setTeamCaptain(_team, player?.id)) &&
        mounted) {
      unawaited(_show());
    }
  }

  /// A link with which this player joins with their own account.
  Future<void> _invite(Player player) => _change(() async {
    final role = player.id == _team.captainId ? 'captain' : 'player';
    final phone = (await PlayerPhones.numbers())[player.id];
    if (!mounted) return;
    final link = await TeamMembersApi(AppScope.of(context).repository.client)
        .invite(_team.id, role, playerId: player.id, phone: phone);
    if (!mounted) return;
    await shareWithPlayer(
      context,
      phone: phone,
      name: player.name,
      text: teamInviteText(_team.name, role, link),
      open: widget.openLink,
    );
  });

  Future<void> _removePlayer(Player player) async {
    final repo = AppScope.of(context).repository;
    final sure = await confirmTeamAction(
      context,
      title: 'Remove ${player.name}?',
      body:
          '${player.name} will no longer be in the ${_team.name} squad. '
          'Old scorecards do not change.',
      action: 'Remove',
    );
    if (!sure || !mounted) return;
    if (await _change(() => repo.deletePlayer(player.id)) && mounted) {
      unawaited(_load());
    }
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
    final left = await _change(
      () => TeamMembersApi(repo.client).leave(_team.id),
    );
    if (!left) return;
    TeamAccess.update(_team.id, null);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) unawaited(_load());
  }

  void _banners() => _push(
    SquadBannerScreen(
      team: _team,
      players: [
        for (final player in _players)
          SquadPlayer(
            id: player.id,
            name: player.name,
            role: player.role,
            captain: player.id == _team.captainId,
            avatarUrl: _joined[player.id]?.avatarUrl ?? '',
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: TeamAccess.roles,
    builder: (context, _, _) => FlowTheme(child: Builder(builder: _page)),
  );

  Widget _page(BuildContext context) {
    final member = TeamAccess.isMember(_team.id);
    final owner = TeamAccess.isOwner(_team.id);
    final canEdit = TeamAccess.canEdit(_team.id);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: flowSurface,
        centerTitle: false,
        titleSpacing: 0,
        title: Text(
          _team.name,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (canEdit)
            FlowCircleButton(
              icon: Icons.edit_outlined,
              tooltip: 'Edit team',
              onTap: _busy ? null : () => _push(TeamEditorScreen(team: _team)),
            ),
          if (member)
            PopupMenuButton<String>(
              tooltip: 'More',
              enabled: !_busy,
              onSelected: (value) => switch (value) {
                'members' => _push(TeamMembersScreen(team: _team)),
                'delete' => _deleteTeam(),
                _ => _leaveTeam(),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'members', child: Text('Members')),
                if (owner)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete team'),
                  )
                else
                  const PopupMenuItem(
                    value: 'leave',
                    child: Text('Leave team'),
                  ),
              ],
            )
          else
            const SizedBox(width: 12),
        ],
      ),
      body: _loading
          ? const TeamListSkeleton()
          : RefreshIndicator(
              onRefresh: () async {
                await AppScope.of(context).repository.refresh();
                if (mounted) await _load();
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  if (_players.isEmpty)
                    EmptyState(
                      icon: Icons.person_add_alt,
                      title: 'Empty squad',
                      body: canEdit
                          ? 'Add at least two players to play a match.'
                          : 'The captain has not added any players yet.',
                    ),
                  for (final player in _players) _row(player, canEdit),
                  if (!canEdit)
                    Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Only the owner, captain or manager can change this team.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: flowMuted, fontSize: 11.5),
                      ),
                    ),
                ],
              ),
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 6, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_players.isNotEmpty) ...[
              Material(
                color: AppColors.neonSoft,
                borderRadius: BorderRadius.circular(6),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _banners,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Get squad banners',
                            style: TextStyle(fontSize: 13.5),
                          ),
                        ),
                        Text(
                          'Explore',
                          style: TextStyle(
                            color: flowTeal,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      backgroundColor: flowSurfaceHigh,
                      foregroundColor: flowText,
                    ),
                    onPressed: () => _push(
                      TeamProfileScreen(team: _team, players: _players.length),
                    ),
                    child: const Text('Team profile', maxLines: 1),
                  ),
                ),
                if (canEdit) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _push(AddPlayersScreen(team: _team)),
                      child: const Text('Add player', maxLines: 1),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(Player player, bool canEdit) {
    final joined = _joined[player.id];
    final captain = player.id == _team.captainId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: flowSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: flowLine),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showPlayerCard(
            context,
            playerId: player.id,
            name: player.name,
            api: widget.api,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                PersonAvatar(
                  name: player.name,
                  url: joined?.avatarUrl ?? '',
                  radius: 25,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        player.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (captain) const _Chip('©', label: 'Captain'),
                          if (joined?.admin ?? false) const _Chip('Admin'),
                          _Chip(player.role.label),
                        ],
                      ),
                    ],
                  ),
                ),
                if (canEdit)
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'Options for ${player.name}',
                    enabled: !_busy,
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: () => _editPlayer(player),
                        child: const Text('Edit player'),
                      ),
                      PopupMenuItem(
                        value: () => _setCaptain(captain ? null : player),
                        child: Text(
                          captain ? 'Remove as captain' : 'Make captain',
                        ),
                      ),
                      if (joined != null && !joined.joined)
                        PopupMenuItem(
                          value: () => _invite(player),
                          child: const Text('Send invitation'),
                        ),
                      PopupMenuItem(
                        value: () => _removePlayer(player),
                        child: const Text('Remove from team'),
                      ),
                    ],
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {this.label});

  final String text;
  final String? label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: flowSurfaceHigh,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      semanticsLabel: label,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );
}

const _uuid = Uuid();

/// Name, role and playing styles of a player.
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
