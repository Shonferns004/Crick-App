import 'package:flutter/material.dart';

import '../data/match_details.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// The overs of powerplay 1, 2 and 3. Answers three lists, or null when
/// nothing was confirmed.
class PowerPlayScreen extends StatefulWidget {
  const PowerPlayScreen({super.key, required this.overs, required this.chosen});

  final int overs;
  final List<List<int>> chosen;

  /// A powerplay lies in the first overs, however long the match is.
  static const _last = 100;

  /// The usual choice: the first overs of the innings.
  static List<List<int>> usual(int overs) => [
    [for (var i = 1; i <= powerPlayFor(overs); i++) i],
    [],
    [],
  ];

  /// "1-6", "1-10, 36-40": short words for a button.
  static String inWords(List<List<int>> plays) {
    final parts = <String>[];
    for (final play in plays) {
      final overs = [...play]..sort();
      for (var i = 0; i < overs.length;) {
        var end = i;
        while (end + 1 < overs.length && overs[end + 1] == overs[end] + 1) {
          end++;
        }
        parts.add(i == end ? '${overs[i]}' : '${overs[i]}-${overs[end]}');
        i = end + 1;
      }
    }
    return parts.join(', ');
  }

  @override
  State<PowerPlayScreen> createState() => _PowerPlayScreenState();
}

class _PowerPlayScreenState extends State<PowerPlayScreen> {
  late final List<Set<int>> _plays = [
    for (var i = 0; i < 3; i++)
      {...?(i < widget.chosen.length ? widget.chosen[i] : null)},
  ];

  /// An over belongs to one powerplay only.
  void _tap(int play, int over) => setState(() {
    if (_plays[play].remove(over)) return;
    for (final other in _plays) {
      other.remove(over);
    }
    _plays[play].add(over);
  });

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: const FlowAppBar(title: 'Select powerplay overs'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          for (final (i, play) in _plays.indexed) ...[
            FlowSectionTitle(
              'Powerplay ${i + 1}',
              trailing: TextButton(
                onPressed: play.isEmpty
                    ? null
                    : () => setState(play.clear),
                child: const Text('Reset'),
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                for (
                  var over = 1;
                  over <= widget.overs && over <= PowerPlayScreen._last;
                  over++
                )
                  _OverCircle(
                    key: Key('pp-${i + 1}-$over'),
                    over: over,
                    chosen: play.contains(over),
                    taken: _plays.any(
                      (other) => other != play && other.contains(over),
                    ),
                    onTap: () => _tap(i, over),
                  ),
              ],
            ),
            const SizedBox(height: 22),
          ],
          const FlowSmallPrint(
            '*Batting powerplay overs can be set later during scoring in settings.',
          ),
        ],
      ),
      bottomNavigationBar: FlowSplitBar(
        label: 'Done',
        onPressed: () => Navigator.pop(context, [
          for (final play in _plays) [...play]..sort(),
        ]),
      ),
    ),
  );
}

class _OverCircle extends StatelessWidget {
  const _OverCircle({
    super.key,
    required this.over,
    required this.chosen,
    required this.taken,
    required this.onTap,
  });

  final int over;
  final bool chosen;

  /// It belongs to another powerplay now.
  final bool taken;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: chosen,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 42,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: chosen ? AppColors.neon : flowSurface,
          border: Border.all(color: chosen ? AppColors.neon : flowLine),
        ),
        child: FittedBox(
          child: Text(
            '$over',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: chosen
                  ? AppColors.onNeon
                  : taken
                  ? flowMuted.withValues(alpha: 0.5)
                  : flowText,
            ),
          ),
        ),
      ),
    ),
  );
}
