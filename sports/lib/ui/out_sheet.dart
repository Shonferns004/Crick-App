import 'package:flutter/material.dart';

import '../data/match_details.dart';
import '../data/models.dart';
import '../domain/ball_input.dart';
import 'flow_widgets.dart';
import 'player_picker_screen.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// Every way a batter can go, in the order they are shown.
enum OutKind {
  bowled('Bowled', 'bowled', WicketType.bowled),
  caught('Caught', 'caught', WicketType.caught),
  caughtBehind(
    'Caught Behind',
    'caught_behind',
    WicketType.caught,
    how: 'behind',
  ),
  caughtBowled('Caught & Bowled', 'caught_and_bowled', WicketType.caught),
  runOut('Run Out', 'run_out', WicketType.runOut),
  lbw('LBW', 'lbw', WicketType.lbw),
  stumped('Stumped', 'stumped', WicketType.stumped),
  retiredHurt('Retired Hurt', 'retired_hurt', WicketType.retiredHurt),
  // After "Show More".
  mankaded(
    'Run Out (Mankaded)',
    'run_out_mankaded',
    WicketType.runOut,
    how: 'mankad',
  ),
  hitWicket('Hit Wicket', 'hit_wicket', WicketType.hitWicket),
  absent('Absent', 'absent', WicketType.absent),
  retiredOut('Retired Out', 'retired_out', WicketType.retiredOut),
  hitTwice('Hit the Ball Twice', 'hit_the_ball_twice', WicketType.hitBallTwice),
  obstructing(
    'Obstr. the Field',
    'obstructing_the_field',
    WicketType.obstructing,
  ),
  timedOut('Timed Out', 'timed_out', WicketType.timedOut),
  retired('Retired', 'retired', WicketType.retired);

  const OutKind(this.label, this.icon, this.type, {this.how});

  final String label;

  /// The file of its picture.
  final String icon;
  final WicketType type;
  final String? how;

  /// Shown before "Show More".
  static const first = 8;

  /// The batter walks off between two balls, or leaves on a ball that counts.
  bool get isRetirement =>
      this == retiredHurt || this == retiredOut || this == retired;

  /// Nothing has to be asked: the striker, off this ball.
  bool get isPlain => this == bowled || this == lbw || this == caughtBowled;
}

/// The round pictures of all the ways out. Null when it was closed.
Future<OutKind?> chooseOutKind(BuildContext context) =>
    showFlowSheet<OutKind>(context, builder: (_) => const _OutKindSheet());

class _OutKindSheet extends StatefulWidget {
  const _OutKindSheet();

  @override
  State<_OutKindSheet> createState() => _OutKindSheetState();
}

class _OutKindSheetState extends State<_OutKindSheet> {
  bool _more = false;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const FlowSheetTitle('Select Out Type'),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
              child: LayoutBuilder(
                builder: (context, box) => Wrap(
                  runSpacing: 16,
                  children: [
                    for (final kind in OutKind.values.take(
                      _more ? OutKind.values.length : OutKind.first,
                    ))
                      SizedBox(
                        width: (box.maxWidth / 4).floorToDouble(),
                        child: Semantics(
                          button: true,
                          child: InkWell(
                            key: Key('out-${kind.name}'),
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => Navigator.pop(context, kind),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Column(
                                children: [
                                  _OutDisc(
                                    kind.icon,
                                    size: (box.maxWidth / 4 - 20).clamp(40, 74),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    kind.label,
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    // "Stumped" has to fit in a quarter.
                                    textScaler: MediaQuery.textScalerOf(context)
                                        .clamp(maxScaleFactor: 1.15),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      height: 1.2,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _more = !_more),
            child: Text(
              _more ? 'Show Less' : 'Show More',
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A way out in a round field, in the colour of [flowIconInk].
class _OutDisc extends StatelessWidget {
  const _OutDisc(this.icon, {required this.size});

  final String icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Appearance.palette.isDark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: dark ? const Color(0xFF26292D) : const Color(0xFFF0F2F5),
        border: Border.all(
          color: dark ? const Color(0xFF3B4046) : const Color(0xFFD3D7DD),
        ),
      ),
      child: FlowMatchIcon('out/$icon', size: size * 0.74, color: flowIconInk),
    );
  }
}

/// Somebody at the crease, with what they have made so far.
typedef CreaseBatter = ({String id, String name, String score, bool faced});

/// The players a wicket may need, and how to change the keeper.
class OutPeople {
  const OutPeople({
    required this.striker,
    required this.nonStriker,
    required this.bowlerId,
    required this.fielders,
    required this.toCome,
    required this.nameOf,
    required this.keeperId,
    required this.onKeeper,
  });

  final CreaseBatter striker;

  /// Null when the last batter bats on alone.
  final CreaseBatter? nonStriker;
  final String bowlerId;

  /// Everybody who may be on the field, also the substitutes.
  final List<PickablePlayer> fielders;

  /// Batters who have not come in yet.
  final List<String> toCome;
  final String Function(String? id) nameOf;
  final String? Function() keeperId;

  /// Lets the scorer choose the wicket keeper; answers their id.
  final Future<String?> Function() onKeeper;
}

/// Who, by whom and how many runs. Null when the scorer went back. Bowled,
/// LBW and caught & bowled need no answer.
Future<BallInput?> askOutDetails(
  BuildContext context, {
  required OutKind kind,
  required OutPeople people,
  required MatchRules rules,
}) async => kind.isPlain
    ? BallInput.runs(0).out(
        kind.type,
        people.striker.id,
        fielderId: kind == OutKind.caughtBowled ? people.bowlerId : null,
        how: kind.how,
      )
    : Navigator.of(context).push<BallInput>(
        MaterialPageRoute(
          builder: (_) =>
              _OutDetailsPage(kind: kind, people: people, rules: rules),
        ),
      );

enum _Ball {
  normal('Normal'),
  wide('Wide'),
  noBall('No ball'),
  bye('Bye'),
  legBye('Leg bye');

  const _Ball(this.label);
  final String label;
}

class _OutDetailsPage extends StatefulWidget {
  const _OutDetailsPage({
    required this.kind,
    required this.people,
    required this.rules,
  });

  final OutKind kind;
  final OutPeople people;
  final MatchRules rules;

  @override
  State<_OutDetailsPage> createState() => _OutDetailsPageState();
}

class _OutDetailsPageState extends State<_OutDetailsPage> {
  OutKind get _kind => widget.kind;
  OutPeople get _people => widget.people;

  late String? _batter = switch (_kind) {
    OutKind.mankaded => _people.nonStriker?.id,
    OutKind.absent => null,
    // The one who has just come in is the one who came too late.
    OutKind.timedOut when _people.striker.faced =>
      _people.nonStriker != null && !_people.nonStriker!.faced
          ? _people.nonStriker!.id
          : _people.striker.id,
    _ => _people.striker.id,
  };
  late String? _keeper = _people.keeperId();
  String? _fielder;
  bool _brilliant = false;
  int _runs = 0;
  _Ball _ball = _Ball.normal;
  bool _between = true;

  /// Both batters can be meant.
  bool get _asksWho =>
      _people.nonStriker != null &&
      (_kind == OutKind.runOut ||
          _kind == OutKind.obstructing ||
          _kind == OutKind.timedOut ||
          _kind.isRetirement);
  bool get _asksFielder => _kind == OutKind.caught || _kind == OutKind.runOut;
  bool get _asksKeeper =>
      _kind == OutKind.caughtBehind || _kind == OutKind.stumped;
  bool get _asksRuns => _kind == OutKind.runOut || _kind == OutKind.obstructing;
  bool get _isCatch => _kind.type == WicketType.caught;

  /// A batter can be stumped or hit the stumps on a wide.
  bool get _asksWide => _kind == OutKind.stumped || _kind == OutKind.hitWicket;

  Future<void> _pickFielder() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: 'Select fielder',
          search: true,
          selected: _fielder,
          load: () => _people.fielders,
        ),
      ),
    );
    if (id != null && mounted) setState(() => _fielder = id);
  }

  Future<void> _pickKeeper() async {
    final id = await _people.onKeeper();
    if (id != null && mounted) setState(() => _keeper = id);
  }

  Future<void> _pickAbsent() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: 'Who is absent?',
          selected: _batter,
          load: () => [
            for (final id in _people.toCome)
              PickablePlayer(id, _people.nameOf(id)),
          ],
        ),
      ),
    );
    if (id != null && mounted) setState(() => _batter = id);
  }

  Future<void> _done() async {
    final batter = _batter;
    if (batter == null) {
      return flowWarn(
        context,
        _kind == OutKind.absent
            ? 'Select the absent batter'
            : 'Select a batter',
      );
    }
    final fielder = switch (_kind) {
      OutKind.caughtBehind || OutKind.stumped => _keeper,
      OutKind.mankaded => _people.bowlerId,
      _ => _fielder,
    };
    if (fielder == null && (_asksFielder || _asksKeeper)) {
      final goOn = await flowAsk(
        context,
        title: _asksKeeper ? 'Wicket keeper' : 'Fielder',
        text: _asksKeeper
            ? 'No wicket keeper is selected. Continue?'
            : 'No fielder is selected. Continue?',
      );
      if (!goOn || !mounted) return;
    }
    final ball = switch (_kind) {
      OutKind.mankaded ||
      OutKind.absent ||
      OutKind.timedOut => BallInput.noDelivery,
      _ when _kind.isRetirement =>
        _between ? BallInput.noDelivery : const BallInput(),
      _ => switch (_ball) {
        _Ball.normal => BallInput.runs(_runs, ran: true),
        _Ball.wide => BallInput.wide(_runs, widget.rules),
        _Ball.noBall => BallInput.noBall(_runs, widget.rules),
        _Ball.bye when _runs > 0 => BallInput.byes(_runs),
        _Ball.legBye when _runs > 0 => BallInput.byes(_runs, leg: true),
        // Out before the first bye was run.
        _ => const BallInput(),
      },
    };
    Navigator.pop(
      context,
      ball.out(
        _kind.type,
        batter,
        fielderId: fielder,
        how: _kind.how,
        brilliant: _isCatch && _brilliant,
      ),
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 11),
    child: FlowSectionTitle(text),
  );

  /// A card with a player, or the drawing of one who is still to be chosen.
  Widget _card({
    required Key key,
    required String empty,
    required String art,
    required String? id,
    required String caption,
    required VoidCallback onTap,
  }) => FlowPickCard(
    key: key,
    label: id == null ? empty : _people.nameOf(id),
    caption: caption,
    picture: id == null
        ? ColoredBox(
            color: flowSurfaceHigh,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: FittedBox(
                child: FlowMatchIcon(art, size: 100, color: flowIconInk),
              ),
            ),
          )
        : FlowPlayerPicture(id: id, name: _people.nameOf(id)),
    onTap: onTap,
  );

  /// The batters who can be meant; only one of them mostly.
  Widget _who() {
    final both = [
      (_people.striker, 'Striker'),
      if (_people.nonStriker case final other?) (other, 'Non Striker'),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (batter, role) in both)
          if (_asksWho || batter.id == _batter)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FlowPickCard(
                key: Key('who-${batter.id}'),
                label: batter.name,
                caption: '$role · ${batter.score}',
                picture: FlowPlayerPicture(id: batter.id, name: batter.name),
                selected: _batter == batter.id,
                onTap: () => setState(() => _batter = batter.id),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final nobody = switch (_kind) {
      OutKind.absent when _people.toCome.isEmpty =>
        'Everybody has come in to bat.',
      OutKind.mankaded when _people.nonStriker == null =>
        'There is no non-striker.',
      _ => null,
    };
    return FlowTheme(
      child: Builder(
        builder: (context) => Scaffold(
          appBar: FlowAppBar(title: _kind.label),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              if (nobody != null)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: FlowSmallPrint(nobody),
                )
              else if (_kind == OutKind.absent) ...[
                _title('Who is absent?'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _card(
                    key: const Key('absent'),
                    empty: 'Select batter',
                    art: 'toss_bat',
                    id: _batter,
                    caption: 'Batter',
                    onTap: _pickAbsent,
                  ),
                ),
              ] else ...[
                _title(_kind == OutKind.runOut ? 'Who is out?' : 'Who?'),
                _who(),
              ],
              if (_asksFielder || _asksKeeper) ...[
                _title(_asksKeeper ? 'Wicket keeper' : 'Select fielder'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _asksKeeper
                      ? _card(
                          key: const Key('keeper'),
                          empty: 'Select keeper',
                          art: 'out/caught_behind',
                          id: _keeper,
                          caption: 'Tap to change',
                          onTap: _pickKeeper,
                        )
                      : _card(
                          key: const Key('fielder'),
                          empty: 'Select fielder',
                          art: 'out/caught',
                          id: _fielder,
                          caption: 'Fielder',
                          onTap: _pickFielder,
                        ),
                ),
              ],
              if (_isCatch)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FlowCheck(
                    label: 'Brilliant catch',
                    value: _brilliant,
                    onChanged: (on) => setState(() => _brilliant = on),
                  ),
                ),
              if (_asksRuns) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Row(
                    children: [
                      const Expanded(child: FlowSectionTitle('Runs completed')),
                      FlowCounter(
                        value: _runs,
                        max: 10,
                        onChanged: (runs) => setState(() => _runs = runs),
                      ),
                    ],
                  ),
                ),
                _title('Delivery'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final ball in _Ball.values)
                      FlowChoiceChip(
                        label: ball.label,
                        selected: _ball == ball,
                        onTap: () => setState(() => _ball = ball),
                      ),
                  ],
                ),
              ],
              if (_asksWide)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FlowCheck(
                    label: 'On a wide ball',
                    value: _ball == _Ball.wide,
                    onChanged: (on) =>
                        setState(() => _ball = on ? _Ball.wide : _Ball.normal),
                  ),
                ),
              if (_kind.isRetirement)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FlowCheck(
                    label: "Don't count the ball",
                    value: _between,
                    onChanged: (on) => setState(() => _between = on),
                  ),
                ),
            ],
          ),
          bottomNavigationBar: FlowSplitBar(
            label: _kind.type.isNotOut ? _kind.label : 'Out',
            danger: !_kind.type.isNotOut,
            onPressed: nobody != null ? null : _done,
          ),
        ),
      ),
    );
  }
}
