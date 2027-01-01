import 'package:flutter/material.dart';

import 'start_match_shared.dart';

/// Everything that can be changed while a match is scored.
enum ScoringOption {
  editScorecard('Edit Scorecard'),
  changeOvers('Change Match Overs'),
  rules('Match Rules (WD, NB, WW)'),
  reviseTarget('Revise Target (DLS/VJD)'),
  bonusRuns('Add Bonus Runs'),
  penaltyRuns('Give Penalty Runs'),
  endInnings('End / Declare Innings'),
  endMatch('End Match'),

  changeSquad('Change Playing Squad'),
  changeBowler('Change Bowler'),
  replaceBatters('Replace Batters'),
  retiredHurt('Retired Hurt (Batter)'),

  changeScorer('Change Scorer'),
  officials('Add Match Officials/Streamer'),
  powerPlay('Select Power Play Overs'),
  breaks('Set Match Breaks (Lunch, Drinks, etc.)'),
  notes('Add Scorer Notes'),

  help('Scoring Help'),
  shareApp('Share the App'),
  deleteMatch('Delete Match');

  const ScoringOption(this.label);
  final String label;
}

/// The drawer behind the gear: four headings that open and close.
class ScoringDrawer extends StatefulWidget {
  const ScoringDrawer({super.key, required this.onChosen});

  final ValueChanged<ScoringOption> onChosen;

  @override
  State<ScoringDrawer> createState() => _ScoringDrawerState();
}

class _ScoringDrawerState extends State<ScoringDrawer> {
  static const _sections = [
    (
      'Match Settings',
      [
        ScoringOption.editScorecard,
        ScoringOption.changeOvers,
        ScoringOption.rules,
        ScoringOption.reviseTarget,
        ScoringOption.bonusRuns,
        ScoringOption.penaltyRuns,
        ScoringOption.endInnings,
        ScoringOption.endMatch,
      ],
    ),
    (
      'Players Settings',
      [
        ScoringOption.changeSquad,
        ScoringOption.changeBowler,
        ScoringOption.replaceBatters,
        ScoringOption.retiredHurt,
      ],
    ),
    (
      'Scorer Settings',
      [
        ScoringOption.changeScorer,
        ScoringOption.officials,
        ScoringOption.powerPlay,
        ScoringOption.breaks,
        ScoringOption.notes,
      ],
    ),
    (
      'Other Options',
      [
        ScoringOption.help,
        ScoringOption.shareApp,
        ScoringOption.deleteMatch,
      ],
    ),
  ];

  /// The heading that is open; only one at a time.
  int? _open = 0;

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Builder(
      builder: (context) => Drawer(
        width: (MediaQuery.sizeOf(context).width * 0.87).clamp(260, 380),
        backgroundColor: flowSurface,
        shape: const RoundedRectangleBorder(),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final (i, (title, options)) in _sections.indexed) ...[
                Semantics(
                  button: true,
                  expanded: _open == i,
                  child: Material(
                    color: flowSurfaceHigh,
                    child: InkWell(
                      onTap: () =>
                          setState(() => _open = _open == i ? null : i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            AnimatedRotation(
                              duration: const Duration(milliseconds: 180),
                              turns: _open == i ? 0.5 : 0,
                              child: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: _open != i
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            children: [
                              for (final option in options)
                                InkWell(
                                  key: Key('option-${option.name}'),
                                  onTap: () {
                                    Navigator.pop(context);
                                    widget.onChosen(option);
                                  },
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 44,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        26,
                                        8,
                                        16,
                                        8,
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        heightFactor: 1,
                                        child: Text(
                                          option.label,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color:
                                                option ==
                                                    ScoringOption.deleteMatch
                                                ? Theme.of(
                                                    context,
                                                  ).colorScheme.error
                                                : flowText,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
