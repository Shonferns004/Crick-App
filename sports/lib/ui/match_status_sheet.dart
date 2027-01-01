import 'package:flutter/material.dart';

import 'bowler_part.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';

/// Why the scorer leaves the scoring for a while.
enum MatchPause {
  drinks('Drinks', Icons.local_drink_outlined),
  timedOut('Timed out', Icons.timer_outlined),
  lunch('Lunch', Icons.restaurant_outlined),
  stumps('Stumps', Icons.nights_stay_outlined),
  rain('Rain', Icons.thunderstorm_outlined),
  other('Other', Icons.more_horiz_rounded),
  // "Need help?"
  mistake('Scoring mistake', Icons.warning_amber_rounded),
  changeScorer('Change scorer', Icons.switch_account_outlined),
  problem('Facing problem', Icons.contact_support_outlined),
  testing('Testing', Icons.fact_check_outlined);

  const MatchPause(this.label, this.icon);

  final String label;
  final IconData icon;

  /// Play stops for it; the others ask for help.
  bool get isBreak => index <= other.index;
}

/// What was chosen: a break with its words, a question, or only leaving.
typedef PauseChoice = ({MatchPause? pause, String text});

/// "Set match status", as the back arrow of the scoring page shows it. With
/// [leaving] the scorer may also go without a status.
Future<PauseChoice?> chooseMatchStatus(
  BuildContext context, {
  String current = '',
  bool leaving = true,
}) => showFlowSheet<PauseChoice>(
  context,
  builder: (_) => _StatusSheet(current: current, leaving: leaving),
);

class _StatusSheet extends StatefulWidget {
  const _StatusSheet({required this.current, required this.leaving});

  final String current;
  final bool leaving;

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  late MatchPause? _pause = widget.current.isEmpty
      ? null
      : MatchPause.values.firstWhere(
          (pause) => pause.isBreak && pause.label == widget.current,
          orElse: () => MatchPause.other,
        );
  late final _words = TextEditingController(
    text: _pause == MatchPause.other && widget.current != MatchPause.other.label
        ? widget.current
        : '',
  );

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _done() {
    final pause = _pause;
    if (pause == null) return;
    final typed = _words.text.trim();
    Navigator.pop<PauseChoice>(context, (
      pause: pause,
      text: pause == MatchPause.other && typed.isNotEmpty ? typed : pause.label,
    ));
  }

  Widget _card(MatchPause pause, double width) => FlowIconCard(
    key: Key('pause-${pause.name}'),
    label: pause.label,
    icon: pause.icon,
    picture: pause == MatchPause.stumps
        ? StumpsIcon(
            size: 28,
            color: _pause == pause ? flowTeal : flowText,
          )
        : null,
    width: width,
    selected: _pause == pause,
    onTap: () => setState(() => _pause = pause),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: LayoutBuilder(
        builder: (context, box) {
          double width(int columns) =>
              ((box.maxWidth - 10 * (columns - 1)) / columns).floorToDouble();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  FlowCircleButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onTap: () => Navigator.pop(context),
                  ),
                  const Expanded(
                    child: Text(
                      'Set match status',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FlowCircleButton(
                    icon: Icons.check_rounded,
                    tooltip: 'Done',
                    filled: _pause != null,
                    onTap: _pause == null ? null : _done,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final pause in MatchPause.values)
                    if (pause.isBreak) _card(pause, width(3)),
                ],
              ),
              if (_pause == MatchPause.other)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextField(
                    controller: _words,
                    maxLength: 30,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Why has play stopped? (optional)',
                      counterText: '',
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              const FlowSectionTitle('Need help?'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final pause in MatchPause.values)
                    if (!pause.isBreak) _card(pause, width(3)),
                ],
              ),
              if (widget.leaving)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Center(
                    child: TextButton(
                      onPressed: () => Navigator.pop<PauseChoice>(context, (
                        pause: null,
                        text: '',
                      )),
                      child: const Text('Leave without a status'),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
