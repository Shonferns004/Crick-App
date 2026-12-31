import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'add_players_screen.dart';
import 'captain_roles_screen.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// Opens the squad editor used by both the team selection screen and the
/// match details screen. Mutates [draft] in place.
Future<void> editSquad(
  BuildContext context,
  StartMatchDraft draft,
  Team team,
) async {
  final repo = AppScope.of(context).repository;
  await draft.refreshSquad(repo, team);
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: flowSurface,
    builder: (_) => FlowTheme(
      child: _SquadSheet(draft: draft, team: team),
    ),
  );

  if (context.mounted) {
    await draft.refreshSquad(repo, team);
  }
}

class _SquadSheet extends StatefulWidget {
  const _SquadSheet({required this.draft, required this.team});

  final StartMatchDraft draft;
  final Team team;

  @override
  State<_SquadSheet> createState() => _SquadSheetState();
}

class _SquadSheetState extends State<_SquadSheet> {
  late List<Player> _players = List.of(
    widget.draft.squads[widget.team.id] ?? const <Player>[],
  );
  late final Set<String> _selected = {
    ...(widget.draft.selected[widget.team.id] ?? const <String>{}),
  };
  bool _busy = false;

  Future<void> _openRoles() async {
    final result = await Navigator.of(context).push<CaptainRolesResult>(
      MaterialPageRoute(
        builder: (_) => CaptainRolesScreen(
          team: widget.team,
          players: _players,
          captainId: widget.draft.captains[widget.team.id],
          keeperId: widget.draft.keepers[widget.team.id],
          twelfthManId: widget.draft.twelfthMen[widget.team.id],
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      widget.draft.captains[widget.team.id] = result.captainId;
      widget.draft.keepers[widget.team.id] = result.keeperId;
      widget.draft.twelfthMen[widget.team.id] = result.twelfthManId;
    });
  }

  Future<void> _addPlayers() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AddPlayersScreen(team: widget.team)),
    );
    if (!mounted) return;
    setState(() => _busy = true);
    final repo = AppScope.of(context).repository;
    final previous = _players.map((player) => player.id).toSet();
    final players = await repo.getPlayers(teamId: widget.team.id);
    if (!mounted) return;
    setState(() {
      _players = players;
      for (final player in players) {
        if (!previous.contains(player.id)) _selected.add(player.id);
      }
      _busy = false;
    });
  }

  void _save() {
    widget.draft.selected[widget.team.id] = _selected;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final captainName = widget.draft.playerName(
      widget.draft.captains[widget.team.id],
    );
    final keeperName = widget.draft.playerName(
      widget.draft.keepers[widget.team.id],
    );

    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.76,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 14, 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: widget.team.color,
                    child: Text(
                      widget.team.shortName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.team.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_selected.length} selected'
                          '${captainName == null ? '' : ' · C: $captainName'}'
                          '${keeperName == null ? '' : ' · WK: $keeperName'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: flowMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(onPressed: _openRoles, child: const Text('Roles')),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _busy
                  ? Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: flowTeal,
                        ),
                      ),
                    )
                  : _players.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.person_add_alt_1_rounded,
                              size: 34,
                              color: flowMuted,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'No players in this team',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              TeamAccess.canEdit(widget.team.id)
                                  ? 'Add at least two players to include this squad.'
                                  : 'Ask the captain of this team to add at least two players.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: flowMuted),
                            ),
                            if (TeamAccess.canEdit(widget.team.id)) ...[
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                onPressed: _addPlayers,
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('Add players'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      itemCount: _players.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 7),
                      itemBuilder: (context, index) {
                        final player = _players[index];
                        final checked = _selected.contains(player.id);
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() {
                              if (checked) {
                                _selected.remove(player.id);
                              } else {
                                _selected.add(player.id);
                              }
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
                            decoration: BoxDecoration(
                              color: checked
                                  ? AppColors.neonSoft
                                  : flowSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: checked ? flowTeal : flowLine,
                              ),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 17,
                                  backgroundColor: flowSurfaceHigh,
                                  child: Text(
                                    player.name.isEmpty
                                        ? '?'
                                        : player.name
                                              .substring(0, 1)
                                              .toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    player.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  player.role.label,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: flowMuted,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: checked
                                        ? AppColors.neon
                                        : Colors.transparent,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: checked ? flowTeal : flowMuted,
                                      width: 1.3,
                                    ),
                                  ),
                                  child: checked
                                      ? Icon(
                                          Icons.check_rounded,
                                          size: 14,
                                          color: AppColors.onNeon,
                                        )
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  if (TeamAccess.canEdit(widget.team.id))
                    TextButton.icon(
                      onPressed: _addPlayers,
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                      label: const Text('Add players'),
                    ),
                  const Spacer(),
                  SizedBox(
                    width: 132,
                    height: 42,
                    child: FilledButton(
                      onPressed: _selected.length < 2 ? null : _save,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
