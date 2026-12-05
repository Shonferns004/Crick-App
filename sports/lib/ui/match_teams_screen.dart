import 'package:flutter/material.dart';

import '../data/models.dart';
import 'match_details_screen.dart';
import 'squad_sheet.dart';
import 'start_match_shared.dart';
import 'team_picker_screen.dart';

class MatchTeamsScreen extends StatefulWidget {
  const MatchTeamsScreen({super.key, required this.draft});

  final StartMatchDraft draft;

  @override
  State<MatchTeamsScreen> createState() => _MatchTeamsScreenState();
}

class _MatchTeamsScreenState extends State<MatchTeamsScreen> {
  StartMatchDraft get _draft => widget.draft;

  bool get _bothSelected =>
      _draft.teamA != null &&
      _draft.teamB != null &&
      _draft.teamA!.id != _draft.teamB!.id;

  Future<void> _pick(TeamSlot slot) async {
    final team = await Navigator.of(context).push<Team>(
      MaterialPageRoute(
        builder: (_) => TeamPickerScreen(draft: _draft, slot: slot),
      ),
    );
    if (team == null || !mounted) return;
    setState(() {
      if (slot == TeamSlot.a) {
        _draft.teamA = team;
        if (_draft.teamB?.id == team.id) _draft.teamB = null;
      } else {
        _draft.teamB = team;
        if (_draft.teamA?.id == team.id) _draft.teamA = null;
      }
      _draft.tossWinnerId ??= team.id;
    });
  }

  Future<void> _editSquad(Team team) async {
    await editSquad(context, _draft, team);
    if (mounted) setState(() {});
  }

  void _openDetails() {
    if (!_bothSelected) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MatchDetailsScreen(draft: _draft)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FlowTheme(
      child: Scaffold(
        appBar: FlowAppBar(
          title: 'Start a match',
          actions: [
            FlowCircleButton(
              icon: Icons.play_arrow_rounded,
              tooltip: 'Continue',
              filled: _bothSelected,
              onTap: _bothSelected ? _openDetails : null,
            ),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TeamSlotView(
                  selectLabel: 'Select team A',
                  team: _draft.teamA,
                  count: _draft.selectedCount(_draft.teamA),
                  captain: _draft.playerName(_draft.captains[_draft.teamA?.id]),
                  onPick: () => _pick(TeamSlot.a),
                  onSquad: _draft.teamA == null
                      ? null
                      : () => _editSquad(_draft.teamA!),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(child: Container(height: 1, color: flowLine)),
                    const SizedBox(width: 10),
                    const FlowVsBadge(size: 56),
                    const SizedBox(width: 10),
                    Expanded(child: Container(height: 1, color: flowLine)),
                  ],
                ),
                const SizedBox(height: 20),
                _TeamSlotView(
                  selectLabel: 'Select team B',
                  team: _draft.teamB,
                  count: _draft.selectedCount(_draft.teamB),
                  captain: _draft.playerName(_draft.captains[_draft.teamB?.id]),
                  onPick: () => _pick(TeamSlot.b),
                  onSquad: _draft.teamB == null
                      ? null
                      : () => _editSquad(_draft.teamB!),
                ),
                if (_bothSelected &&
                    (_draft.selectedCount(_draft.teamA) < 2 ||
                        _draft.selectedCount(_draft.teamB) < 2)) ...[
                  const SizedBox(height: 32),
                  const FlowNotice(
                    text:
                        'Each squad needs at least two selected players. '
                        'Tap Squad to add or pick players.',
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeamSlotView extends StatelessWidget {
  const _TeamSlotView({
    required this.selectLabel,
    required this.team,
    required this.count,
    required this.captain,
    required this.onPick,
    required this.onSquad,
  });

  final String selectLabel;
  final Team? team;
  final int count;
  final String? captain;
  final VoidCallback onPick;
  final VoidCallback? onSquad;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FlowTeamAvatar(team: team, size: 112, onTap: onPick),
        const SizedBox(height: 10),
        if (team != null)
          Text(
            team!.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
        if (team != null && captain != null) ...[
          const SizedBox(height: 2),
          Text(
            'Captain: $captain',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: flowMuted),
          ),
        ],
        const SizedBox(height: 12),
        FlowSmallButton(
          label: team == null
              ? selectLabel
              : (count == 0 ? 'Select squad' : 'Squad ($count)'),
          minWidth: 150,
          onTap: team == null ? onPick : onSquad,
        ),
      ],
    );
  }
}
