import 'package:flutter/material.dart';

import 'flow_widgets.dart';
import 'start_match_shared.dart';

const roundRobinRounds = [
  'League Matches',
  ..._early,
  'Semi Final 1',
  'Semi Final 2',
  'Final',
  'Super League',
  'Super Eight',
  'Super Ten',
  'Super Six',
  'Super Four',
  'Super Three',
  'Qualifier 1',
  'Eliminator',
  'Qualifier 2',
  ..._positions,
  'Relegation Matches',
  'Super Division Matches',
  ..._tests,
  'Gold Final',
  'Silver Final',
  'Platinum Final',
  'Plate Final',
  'Trophy Final',
  ..._late,
];

const knockOutRounds = [
  'Super Knockout',
  'Round One',
  'Round Two',
  'Round Three',
  'Round Four',
  'Round Five',
  ..._early,
  'Semi Final 1',
  'Semi Final 2',
  'Final',
  'Super League',
  'Super Six',
  ..._positions,
  'Deciding Match',
  ..._tests,
  ..._late,
];

const _early = ['Pre Quarter Final', 'Quarter Final', 'Semi Final'];
const _positions = [
  'Third Position',
  'Fourth Position',
  'Fifth Position',
  'Warm up Match',
  'Seven Position',
  'Nine Position',
  'Eleven Position',
];
const _tests = ['1st Test', '2nd Test', '3rd Test', '4th Test', '5th Test'];
const _late = [
  'Trophy Semi Final',
  'Plate Play Off',
  'Plate Semi Final',
  'Trophy Play Off',
  'Quarter Final 1',
  'Quarter Final 2',
  'Quarter Final 3',
  'Quarter Final 4',
];

/// All the rounds a tournament can have. Answers the names that were added,
/// or null when somebody went back.
class RoundsScreen extends StatefulWidget {
  const RoundsScreen({super.key, this.there = const []});

  /// The rounds the tournament has already.
  final List<String> there;

  /// The server keeps this many for one tournament.
  static const most = 20;

  @override
  State<RoundsScreen> createState() => _RoundsScreenState();
}

class _RoundsScreenState extends State<RoundsScreen> {
  final _chosen = <String>{};
  final _closed = <String>{};

  Future<void> _add() async {
    if (_chosen.isEmpty) return flowWarn(context, 'Choose a round');
    if (widget.there.length + _chosen.length > RoundsScreen.most) {
      return flowWarn(
        context,
        'A tournament can have ${RoundsScreen.most} rounds',
      );
    }
    final sure = await flowAsk(
      context,
      title: 'Confirmation',
      text:
          'You have chosen following rounds:\n\n'
          '**${_chosen.map((name) => '• $name').join('\n')}**',
    );
    if (sure && mounted) Navigator.pop(context, _chosen.toList());
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Builder(
      builder: (context) => Scaffold(
        appBar: FlowAppBar(
          title: 'Rounds',
          actions: [
            FlowCircleButton(
              icon: Icons.question_mark_rounded,
              tooltip: 'What are rounds?',
              onTap: () => flowTell(
                context,
                '**Round robin:** every team plays the others and gets points. '
                'The best ones go on to the semi final and final.\n\n'
                '**Knock out:** who loses is out. There is no points table.',
                title: 'Rounds',
              ),
            ),
          ],
        ),
        body: CustomScrollView(
          slivers: [
            for (final (title, rounds) in const [
              ('Round robin', roundRobinRounds),
              ('Knock out', knockOutRounds),
            ])
              SliverMainAxisGroup(
                slivers: [
                  PinnedHeaderSliver(child: _header(title)),
                  if (!_closed.contains(title))
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                      sliver: SliverList.builder(
                        itemCount: rounds.length,
                        itemBuilder: (_, i) => _row(title, rounds[i]),
                      ),
                    ),
                ],
              ),
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 24),
              sliver: SliverToBoxAdapter(
                child: FlowSmallPrint(
                  '*Finals, qualifiers, position and knock out matches give no '
                  'points in the points table.',
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: FlowSplitBar(label: 'Add', onPressed: _add),
      ),
    ),
  );

  Widget _header(String title) {
    final closed = _closed.contains(title);
    return Material(
      color: flowSurfaceHigh,
      child: InkWell(
        onTap: () => setState(
          () => closed ? _closed.remove(title) : _closed.add(title),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              AnimatedRotation(
                duration: const Duration(milliseconds: 180),
                turns: closed ? 0.5 : 0,
                child: const Icon(Icons.keyboard_arrow_up_rounded, size: 22),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String section, String round) {
    final there = widget.there.contains(round);
    final chosen = _chosen.contains(round);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Semantics(
        button: true,
        selected: chosen || there,
        child: Material(
          key: Key('round-$section-$round'),
          color: flowSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: chosen ? flowTeal : flowLine,
              width: chosen ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: there
                ? null
                : () => setState(
                    () => chosen ? _chosen.remove(round) : _chosen.add(round),
                  ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      round,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: there ? flowMuted : flowText,
                      ),
                    ),
                  ),
                  if (there)
                    Text(
                      'Added',
                      style: TextStyle(fontSize: 12, color: flowMuted),
                    )
                  else
                    Icon(
                      Icons.check_rounded,
                      size: 20,
                      color: chosen ? flowTeal : flowLine,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
