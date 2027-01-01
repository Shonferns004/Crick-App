import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/squad_photos.dart';
import '../data/team_access.dart';
import '../state/match_controller.dart';
import 'add_players_screen.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';

/// Who plays in this match, while it is scored: both teams, each player can
/// join, and leave unless the scorecard needs them.
class ChangeSquadScreen extends StatefulWidget {
  const ChangeSquadScreen({
    super.key,
    required this.controller,
    this.teamId,
    this.inTheMiddle = const {},
  });

  final MatchController controller;

  /// The team to show first.
  final String? teamId;

  /// Chosen to bat or bowl next, though no ball was bowled yet.
  final Set<String> inTheMiddle;

  @override
  State<ChangeSquadScreen> createState() => _ChangeSquadScreenState();
}

class _ChangeSquadScreenState extends State<ChangeSquadScreen> {
  MatchController get _c => widget.controller;
  late String _teamId =
      widget.teamId ?? _c.currentInnings?.battingTeamId ?? _c.match!.teamAId;
  final _search = TextEditingController();
  List<Player>? _everybody;
  Set<String> _squad = {};
  Set<String> _stays = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final team = _teamId;
    unawaited(SquadPhotos.instance.load(team));
    final everybody = await _c.teamPlayers(team);
    final squad = await _c.squadOf(team);
    final involved = await _c.involvedPlayers();
    if (!mounted || team != _teamId) return;
    setState(() {
      _everybody = everybody;
      _squad = squad.toSet();
      _stays = {...involved, ...widget.inTheMiddle};
    });
  }

  void _show(String teamId) {
    if (teamId == _teamId) return;
    setState(() {
      _teamId = teamId;
      _everybody = null;
      _search.clear();
    });
    unawaited(_load());
  }

  Future<void> _save(Set<String> squad) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _squad = squad;
    });
    await _c.setSquad(_teamId, squad);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _remove(String id) async {
    if (_squad.length <= 2) {
      return flowWarn(context, 'A team needs two players at least');
    }
    await _save({..._squad}..remove(id));
  }

  Future<void> _add() async {
    final before = {for (final player in _everybody ?? const <Player>[]) player.id};
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AddPlayersScreen(team: _c.teamFor(_teamId)!),
      ),
    );
    if (!mounted) return;
    await _load();
    // Whoever was added now is here to play.
    final fresh = {
      for (final player in _everybody ?? const <Player>[])
        if (!before.contains(player.id)) player.id,
    };
    if (fresh.isNotEmpty && mounted) await _save({..._squad, ...fresh});
  }

  @override
  Widget build(BuildContext context) {
    final words = _search.text.trim().toLowerCase();
    final everybody = _everybody;
    List<Player> people(bool playing) => [
      for (final player in everybody ?? const <Player>[])
        if (_squad.contains(player.id) == playing &&
            player.name.toLowerCase().contains(words))
          player,
    ];
    Widget row(Player player, {required bool playing}) => FlowPlayerRow(
      key: Key('squad-${player.id}'),
      id: player.id,
      name: player.name,
      badges: [
        if (_c.details.captains[_teamId] == player.id) 'C',
        if (_c.details.keepers[_teamId] == player.id) 'WK',
      ],
      trailing: playing && _stays.contains(player.id)
          ? const SizedBox(width: 1)
          : TextButton(
              onPressed: _busy
                  ? null
                  : () => playing
                        ? _remove(player.id)
                        : _save({..._squad, player.id}),
              style: playing
                  ? TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    )
                  : null,
              child: Text(playing ? 'Remove' : 'Add'),
            ),
    );
    return FlowTheme(
      child: Scaffold(
        appBar: const FlowAppBar(title: 'Change playing squad'),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(
                children: [
                  for (final team in [_c.teamA, _c.teamB])
                    if (team != null)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: team.id == _c.teamA?.id ? 8 : 0,
                          ),
                          child: FlowChoiceChip(
                            label: team.name,
                            selected: team.id == _teamId,
                            onTap: () => _show(team.id),
                          ),
                        ),
                      ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Quick search',
                        prefixIcon: Icon(Icons.search_rounded, size: 20),
                      ),
                    ),
                  ),
                  if (TeamAccess.canEdit(_teamId)) ...[
                    const SizedBox(width: 10),
                    FlowSmallButton(
                      label: '+ Add Player',
                      minWidth: 118,
                      onTap: everybody == null ? null : _add,
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: everybody == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        FlowSectionTitle('Playing squad (${_squad.length})'),
                        const SizedBox(height: 9),
                        for (final player in people(true))
                          row(player, playing: true),
                        const SizedBox(height: 14),
                        const FlowSectionTitle('Rest of the team'),
                        const SizedBox(height: 9),
                        for (final player in people(false))
                          row(player, playing: false),
                        if (people(false).isEmpty)
                          const FlowSmallPrint(
                            'Everybody of the team plays in this match.',
                          ),
                        const SizedBox(height: 14),
                        const FlowSmallPrint(
                          '*Players who have batted, bowled or fielded stay in the squad.',
                        ),
                      ],
                    ),
            ),
          ],
        ),
        bottomNavigationBar: FlowSplitBar(
          label: 'Done',
          onPressed: () => Navigator.pop(context),
        ),
      ),
    );
  }
}
