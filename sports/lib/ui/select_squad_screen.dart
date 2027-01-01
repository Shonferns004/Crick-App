import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../data/squad_photos.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'add_players_screen.dart';
import 'captain_keeper_screen.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// Who of [team] plays. Nobody is chosen at first. Answers true once the squad
/// and its captain are confirmed; the draft is untouched until then.
class SelectSquadScreen extends StatefulWidget {
  const SelectSquadScreen({super.key, required this.draft, required this.team});

  final StartMatchDraft draft;
  final Team team;

  @override
  State<SelectSquadScreen> createState() => _SelectSquadScreenState();
}

class _SelectSquadScreenState extends State<SelectSquadScreen> {
  final _search = TextEditingController();

  List<Player> _players = const [];
  late final Set<String> _selected = {...?widget.draft.selected[widget.team.id]};

  /// Who played the last match of this team.
  Set<String> _lastMatch = const {};

  /// Player id to matches in this tournament.
  Map<String, int> _played = const {};
  bool _busy = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(SquadPhotos.instance.load(widget.team.id));
    unawaited(_read());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The squad as the phone has it, and who of it played before.
  Future<void> _read() async {
    final repo = AppScope.of(context).repository;
    final draft = widget.draft;
    await draft.refreshSquad(repo, widget.team);
    final cup = draft.tournament?.name;
    final played = <String, int>{};
    Set<String>? last;
    for (final match in await repo.getMatches(limit: 1000)) {
      if (match.status == MatchStatus.setup ||
          (match.teamAId != widget.team.id && match.teamBId != widget.team.id)) {
        continue;
      }
      final inCup = cup != null && match.tournament == cup;
      if (last != null && !inCup) continue;
      final squad = {
        for (final one in await repo.getMatchPlayers(
          match.id,
          teamId: widget.team.id,
        ))
          one.playerId,
      };
      if (squad.isEmpty) continue;
      last ??= squad;
      if (!inCup) continue;
      for (final id in squad) {
        played[id] = (played[id] ?? 0) + 1;
      }
    }
    if (!mounted) return;
    final lastMatch = last ?? const <String>{};
    final players = [...draft.squads[widget.team.id]!];
    setState(() {
      _lastMatch = lastMatch;
      _played = played;
      // The ones of the last match first, each part by name.
      _players = [
        ...players.where((player) => lastMatch.contains(player.id)),
        ...players.where((player) => !lastMatch.contains(player.id)),
      ];
      _selected.retainAll({for (final player in players) player.id});
      _busy = false;
    });
  }

  /// Asks the server again: a captain may have added players on their phone.
  Future<void> _sync() async {
    if (_busy) return;
    setState(() => _busy = true);
    final CricketRepository repo = AppScope.of(context).repository;
    final fresh = await repo.refresh();
    await _read();
    if (!fresh && mounted) flowWarn(context, 'No connection. Please try again.');
  }

  Future<void> _addPlayers() async {
    final before = {for (final player in _players) player.id};
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => AddPlayersScreen(team: widget.team)),
    );
    if (!mounted) return;
    await _read();
    if (!mounted) return;
    // Somebody added now is meant to play.
    setState(
      () => _selected.addAll([
        for (final player in _players)
          if (!before.contains(player.id)) player.id,
      ]),
    );
  }

  Future<void> _next() async {
    if (_selected.length < 2) {
      return flowWarn(context, 'Choose at least two players');
    }
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CaptainKeeperScreen(
          draft: widget.draft,
          team: widget.team,
          playing: {..._selected},
        ),
      ),
    );
    if (done != true || !mounted) return;
    widget.draft.selected[widget.team.id] = {..._selected};
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: FlowAppBar(
        title: widget.team.name,
        actions: [
          FlowCircleButton(
            icon: Icons.sync_rounded,
            tooltip: 'Sync squad',
            onTap: _sync,
          ),
        ],
      ),
      body: _busy
          ? Center(child: CircularProgressIndicator(color: flowTeal))
          : _body(),
      bottomNavigationBar: FlowSplitBar(
        label: 'Next',
        onPressed: _busy || _players.isEmpty ? null : _next,
      ),
    ),
  );

  Widget _body() {
    final mayAdd = TeamAccess.canEdit(widget.team.id);
    if (_players.isEmpty) return _empty(mayAdd);
    final words = _search.text.trim().toLowerCase();
    final shown = [
      for (final player in _players)
        if (player.name.toLowerCase().contains(words)) player,
    ];
    final all = _selected.length == _players.length;
    final inCup = widget.draft.tournament != null;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'Select playing squad ',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                    children: [
                      TextSpan(
                        text: '(${_selected.length})',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: flowMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(
                  () => all
                      ? _selected.clear()
                      : _selected.addAll({for (final p in _players) p.id}),
                ),
                child: Text(all ? 'Clear all' : 'Select all'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: FlowSearchField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (mayAdd) ...[
                const SizedBox(width: 9),
                // The search field keeps its half on a small phone.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width / 2 - 20,
                  ),
                  child: _addButton(),
                ),
              ],
            ],
          ),
        ),
        if (inCup)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 18, 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: FlowSmallPrint(
                '*Number of matches played in this tournament',
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              for (final player in shown)
                FlowPlayerRow(
                  key: Key('squad-${player.id}'),
                  id: player.id,
                  name: player.name,
                  note: _lastMatch.contains(player.id)
                      ? '•  Played last match'
                      : null,
                  noteLit: true,
                  selected: _selected.contains(player.id),
                  onTap: () => setState(() {
                    if (!_selected.remove(player.id)) _selected.add(player.id);
                  }),
                  trailing: inCup ? _matches(_played[player.id] ?? 0) : null,
                ),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: FlowSmallPrint(
                    'No player has this name.',
                    align: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _matches(int count) => Column(
    children: [
      Text('$count', style: TextStyle(fontSize: 14, color: flowMuted)),
      Text('Mat', style: TextStyle(fontSize: 11, color: flowMuted)),
    ],
  );

  Widget _addButton() => Tooltip(
    message: 'Add player',
    child: FilledButton.icon(
      onPressed: _addPlayers,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      icon: const Icon(Icons.add_rounded, size: 18),
      label: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Add new player'),
      ),
    ),
  );

  Widget _empty(bool mayAdd) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          Icon(Icons.group_add_outlined, size: 44, color: flowMuted),
          const SizedBox(height: 12),
          const Text(
            'No players in this team',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          FlowSmallPrint(
            mayAdd
                ? 'Add at least two players to include this squad.'
                : 'Ask the captain of this team to add at least two players.',
            align: TextAlign.center,
          ),
          if (mayAdd) ...[const SizedBox(height: 16), _addButton()],
        ],
      ),
    ),
  );
}
