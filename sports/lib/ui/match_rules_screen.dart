import 'package:flutter/material.dart';

import '../data/match_details.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// The line of the rules that somebody came to change.
enum MatchRule { wideRuns, noBallRuns }

/// The wagon wheel, wides, no-balls and the last batter of one match.
/// Answers the new rules, or null when nothing was confirmed.
class MatchRulesScreen extends StatefulWidget {
  const MatchRulesScreen({
    super.key,
    required this.rules,
    required this.overs,
    this.lit,
  });

  final MatchRules rules;
  final int overs;
  final MatchRule? lit;

  @override
  State<MatchRulesScreen> createState() => _MatchRulesScreenState();
}

class _MatchRulesScreenState extends State<MatchRulesScreen> {
  late MatchRules _rules = widget.rules;
  final _litKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.lit == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _litKey.currentContext;
      if (row != null) {
        Scrollable.ensureVisible(
          row,
          alignment: 0.4,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  void _set(MatchRules rules) => setState(() => _rules = rules);

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
    child: FlowSectionTitle(text),
  );

  Widget _runs(
    MatchRule rule,
    String label,
    int value,
    ValueChanged<int> onChanged,
  ) {
    final lit = widget.lit == rule;
    return FlowRowCard(
      key: lit ? _litKey : null,
      lit: lit,
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
          FlowCounter(
            value: value,
            max: 10,
            color: lit ? AppColors.onNeon : null,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: const FlowAppBar(title: 'Match rules'),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title('Wagon wheel'),
            FlowSwitchRow(
              label: 'Wagon wheel for dot ball',
              value: _rules.wheelDots,
              onChanged: (on) => _set(_rules.copyWith(wheelDots: on)),
            ),
            FlowSwitchRow(
              label: 'Show wagon wheel for 1s, 2s and 3s',
              value: _rules.wheelRuns,
              onChanged: (on) => _set(_rules.copyWith(wheelRuns: on)),
            ),
            FlowSwitchRow(
              label: 'Shot selection',
              value: _rules.wheelStroke,
              onChanged: (on) => _set(_rules.copyWith(wheelStroke: on)),
            ),
            const FlowSmallPrint(
              "*Wagon wheel won't be disabled for boundaries and wickets.",
            ),
            _title('Wides'),
            FlowSwitchRow(
              label: 'Count wide as a legal delivery',
              value: _rules.wideCounts,
              onChanged: (on) => _set(_rules.copyWith(wideCounts: on)),
            ),
            _runs(
              MatchRule.wideRuns,
              'Wide runs',
              _rules.wideRuns,
              (runs) => _set(_rules.copyWith(wideRuns: runs)),
            ),
            _title('No balls'),
            FlowSwitchRow(
              label: 'Count no ball as a legal delivery',
              value: _rules.noBallCounts,
              onChanged: (on) => _set(_rules.copyWith(noBallCounts: on)),
            ),
            _runs(
              MatchRule.noBallRuns,
              'No ball runs',
              _rules.noBallRuns,
              (runs) => _set(_rules.copyWith(noBallRuns: runs)),
            ),
            const SizedBox(height: 8),
            FlowRowCard(
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Ignore above wide/no ball rules for the last',
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<int>(
                    value: _rules.ignoreLastOvers.clamp(0, _most),
                    underline: const SizedBox.shrink(),
                    menuMaxHeight: 320,
                    items: [
                      for (var overs = 0; overs <= _most; overs++)
                        DropdownMenuItem(value: overs, child: Text('$overs')),
                    ],
                    onChanged: (overs) =>
                        _set(_rules.copyWith(ignoreLastOvers: overs)),
                  ),
                  Text(
                    ' Ov.  ',
                    style: TextStyle(fontSize: 12, color: flowMuted),
                  ),
                ],
              ),
            ),
            _title('Last batter batting rule'),
            FlowSwitchRow(
              label: 'Enable last batter batting rule for this match',
              value: _rules.lastBatter,
              onChanged: (on) => _set(_rules.copyWith(lastBatter: on)),
            ),
            const FlowSmallPrint(
              '*The last batter bats on alone when everybody else is out.',
            ),
          ],
        ),
      ),
      bottomNavigationBar: FlowSplitBar(
        quiet: 'Reset',
        onQuiet: () => _set(MatchRules.standard),
        label: 'Done',
        onPressed: () => Navigator.pop(context, _rules),
      ),
    ),
  );

  int get _most => widget.overs < 20 ? widget.overs : 20;
}
