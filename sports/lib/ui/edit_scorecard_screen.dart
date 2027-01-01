import 'dart:async';

import 'package:flutter/material.dart';

import '../data/match_details.dart';
import '../data/models.dart';
import '../domain/ball_input.dart';
import '../domain/scoring_engine.dart';
import '../state/match_controller.dart';
import 'flow_widgets.dart';
import 'player_picker_screen.dart';
import 'scoring_pad.dart';
import 'start_match_shared.dart';

/// Corrects balls that were scored wrongly, and the facts of the match. Every
/// change is written down for everybody to see.
class EditScorecardScreen extends StatefulWidget {
  const EditScorecardScreen({
    super.key,
    required this.controller,
    required this.onOfficials,
  });

  final MatchController controller;
  final Future<void> Function() onOfficials;

  @override
  State<EditScorecardScreen> createState() => _EditScorecardScreenState();
}

/// One innings with its overs, as the page shows it.
typedef _InningsView = ({
  Innings innings,
  InningsState state,
  List<List<BallEvent>> overs,
});

class _EditScorecardScreenState extends State<EditScorecardScreen> {
  MatchController get _c => widget.controller;
  List<_InningsView>? _views;
  late final Set<int> _open = {_c.currentInnings?.number ?? 1, 0};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        flowTell(
          context,
          'Use only to correct genuine scoring errors. All edits will be '
          'visible on the scorecard.',
          title: 'Edit scorecard',
          ok: 'Okay',
        ),
      );
    });
  }

  Future<void> _load() async {
    final views = <_InningsView>[
      for (final innings in _c.inningsList)
        (
          innings: innings,
          state: await _c.stateOf(innings),
          overs: oversOf(await _c.ballsOf(innings)),
        ),
    ];
    if (mounted) setState(() => _views = views);
  }

  Future<void> _change(Future<void> Function() change) async {
    if (_busy) return;
    setState(() => _busy = true);
    await change();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    flowToast(context, 'Scorecard corrected');
  }

  /* --------------------------------------------------------- corrections */

  Future<void> _editBall(_InningsView view, int over, BallEvent ball) async {
    if (!ball.isDelivery && !ball.isWicket) {
      return flowTell(
        context,
        'Penalty and bonus runs cannot be changed here. Use UNDO, or add runs '
        'with the settings.',
      );
    }
    final running =
        view.innings.id == _c.currentInnings?.id &&
        over == view.overs.length - 1;
    final squad = await _c.squadOf(view.innings.bowlingTeamId);
    if (!mounted) return;
    final next = await showFlowSheet<BallEvent>(
      context,
      builder: (_) => _BallSheet(
        ball: ball,
        where: _where(view, over, ball),
        // A wide more or less in an over that is finished would move every
        // ball after it.
        freeCount: running,
        last: ball.id == _c.events.lastOrNull?.id,
        rules: _c.details.rules,
        fielders: squad,
        nameOf: _c.nameOf,
      ),
    );
    if (next == null) return;
    final was = _words(ball);
    final now = _words(next);
    await _change(
      () => _c.correct([
        next,
      ], '${_where(view, over, ball)}: ${was == now ? '$was, players corrected' : '$was → $now'}'),
    );
  }

  /// "Mumbai XI, over 2.3".
  String _where(_InningsView view, int over, BallEvent ball) {
    var legal = 0;
    for (final other in view.overs[over]) {
      if (identical(other, ball)) break;
      if (other.isLegalDelivery) legal++;
    }
    final team = _c.teamFor(view.innings.battingTeamId)?.name ?? 'Innings';
    return '$team, over $over.${(legal + 1).clamp(1, 6)}';
  }

  String _words(BallEvent ball) {
    final out = ball.isWicket ? howOut(ball, _c.nameOf) : '';
    final runs = switch (ball.extraType) {
      ExtraType.none => ball.runsBat == 1 ? '1 run' : '${ball.runsBat} runs',
      ExtraType.penalty => '',
      _ => ball.display,
    };
    return [runs, out].where((part) => part.isNotEmpty).join(', ');
  }

  Future<void> _editBowler(_InningsView view, int over, String bowlerId) async {
    String? bowlerOf(int index) =>
        index < 0 || index >= view.overs.length
        ? null
        : view.overs[index].lastWhere(
            (ball) => ball.isDelivery,
            orElse: () => view.overs[index].last,
          ).bowlerId;
    final neighbours = {bowlerOf(over - 1), bowlerOf(over + 1)};
    final squad = await _c.squadOf(view.innings.bowlingTeamId);
    if (!mounted) return;
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: 'Replace ${_c.nameOf(bowlerId)} with',
          load: () => [
            for (final id in squad)
              if (id != bowlerId)
                PickablePlayer(
                  id,
                  _c.nameOf(id),
                  blocked: neighbours.contains(id),
                  note: neighbours.contains(id)
                      ? 'Bowled the over before or after'
                      : null,
                ),
          ],
          foot: 'The whole over ${over + 1} goes to the player you choose.',
        ),
      ),
    );
    if (id == null) return;
    await _change(
      () => _c.correct(
        [
          for (final ball in view.overs[over])
            if (ball.bowlerId == bowlerId)
              ball.copyWith(
                bowlerId: id,
                // Caught and bowled stays caught by the bowler.
                fielderId: ball.fielderId == bowlerId ? () => id : null,
              ),
        ],
        '${_c.teamFor(view.innings.battingTeamId)?.name ?? 'Innings'}, over ${over + 1}: '
        'bowler ${_c.nameOf(bowlerId)} → ${_c.nameOf(id)}',
      ),
    );
  }

  Future<void> _editBatter(_InningsView view, String batterId) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: 'Replace ${_c.nameOf(batterId)} with',
          load: () => [
            for (final batter in view.state.batters.values)
              if (!batter.hasBatted)
                PickablePlayer(batter.playerId, _c.nameOf(batter.playerId)),
          ],
          foot:
              'The whole innings of ${_c.nameOf(batterId)} goes to the player you choose.',
        ),
      ),
    );
    if (id == null) return;
    await _change(
      () => _c.correctBatter(
        view.innings,
        batterId,
        id,
        '${_c.teamFor(view.innings.battingTeamId)?.name ?? 'Innings'}: '
        'batter ${_c.nameOf(batterId)} → ${_c.nameOf(id)}',
      ),
    );
  }

  /* ---------------------------------------------------------- match info */

  Future<void> _editGround() async {
    final field = TextEditingController(text: _c.match!.venue);
    final name = await showFlowForm<String>(
      context,
      builder: (context) => FlowForm(
        title: 'Ground',
        onOk: () => Navigator.pop(context, field.text.trim()),
        children: [
          TextField(
            controller: field,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(counterText: ''),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == _c.match!.venue) return;
    await _change(() => _c.changeDetails(const {}, venue: name));
  }

  Future<void> _editBallType() async {
    final type = await showFlowSheet<String>(
      context,
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FlowSheetTitle('Ball type'),
            for (final type in BallType.values)
              ListTile(
                title: Text(type.label),
                trailing: _c.details.ballType == type.label
                    ? Icon(Icons.check_rounded, color: flowTeal)
                    : null,
                onTap: () => Navigator.pop(context, type.label),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (type != null) await _change(() => _c.changeDetails({'ballType': type}));
  }

  Future<void> _editRole(String key, String label, Team team) async {
    final now = key == 'captains' ? _c.details.captains : _c.details.keepers;
    final squad = await _c.squadOf(team.id);
    if (!mounted) return;
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: 'Select $label for ${team.name}',
          selected: now[team.id],
          load: () => [
            for (final id in squad) PickablePlayer(id, _c.nameOf(id)),
          ],
        ),
      ),
    );
    if (id == null || id == now[team.id]) return;
    await _change(
      () => _c.changeDetails({
        key: {...now, team.id: id},
      }),
    );
  }

  /* ----------------------------------------------------------------- look */

  Widget _link(String text, VoidCallback onTap, {double size = 13.5}) => InkWell(
    onTap: _busy ? null : onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w600,
          color: flowText,
          decoration: TextDecoration.underline,
          decorationColor: flowMuted,
        ),
      ),
    ),
  );

  Widget _bar(int number, String title, String trailing, List<Widget> children) {
    final open = _open.contains(number);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: Material(
            color: const Color(0xFF16191C),
            child: InkWell(
              onTap: () => setState(
                () => open ? _open.remove(number) : _open.add(number),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Text(
                      trailing,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    Icon(
                      open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: Colors.white,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (open) ...children,
        const SizedBox(height: 2),
      ],
    );
  }

  Widget _over(_InningsView view, int index) {
    final balls = view.overs[index];
    final batters = {
      for (final ball in balls) ...[
        ball.batterId,
        if (ball.nonStrikerId.isNotEmpty) ball.nonStrikerId,
      ],
    };
    final bowlers = {
      for (final ball in balls)
        if (ball.isDelivery) ball.bowlerId,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: flowSurface,
        border: Border(bottom: BorderSide(color: flowLine)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              'Ov ${index + 1}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final id in bowlers)
                      _link(
                        _c.nameOf(id),
                        () => _editBowler(view, index, id),
                      ),
                    Text('to', style: TextStyle(fontSize: 13, color: flowMuted)),
                    for (final id in batters)
                      _link(_c.nameOf(id), () => _editBatter(view, id)),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final ball in balls)
                      if (ball.display.isNotEmpty || ball.isWicket)
                        BallDot(
                          ball,
                          key: Key('ball-${ball.id}'),
                          onTap: _busy
                              ? null
                              : () => _editBall(view, index, ball),
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _info(String label, List<Widget> values) => Container(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    decoration: BoxDecoration(
      color: flowSurface,
      border: Border(bottom: BorderSide(color: flowLine)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 13.5, color: flowMuted)),
        ),
        const SizedBox(width: 12),
        Flexible(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: values,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final views = _views;
    final match = _c.match!;
    final winner = _c.teamFor(match.tossWinnerId)?.name ?? 'Team';
    List<Widget> roles(String key, String label, Map<String, String> now) => [
      for (final team in [_c.teamA, _c.teamB])
        if (team != null)
          _link(
            now[team.id] == null
                ? 'Choose for ${team.name}'
                : '${_c.nameOf(now[team.id])} (${team.name})',
            () => _editRole(key, label, team),
          ),
    ];
    return FlowTheme(
      child: Scaffold(
        appBar: const FlowAppBar(title: 'Edit scorecard'),
        body: views == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Text(
                      '$winner won the toss and elected to ${match.tossDecision.name}.',
                      style: TextStyle(fontSize: 13.5, color: flowMuted),
                    ),
                  ),
                  for (final view in views)
                    _bar(
                      view.innings.number,
                      _c.teamFor(view.innings.battingTeamId)?.name ?? 'Team',
                      '${view.state.runs}/${view.state.wickets} (${view.state.oversText} Ov)',
                      [
                        for (var i = view.overs.length - 1; i >= 0; i--)
                          _over(view, i),
                        if (view.overs.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(18),
                            child: FlowSmallPrint('No ball was bowled yet.'),
                          ),
                      ],
                    ),
                  _bar(0, 'Match info', '', [
                    _info('Ground', [
                      _link(
                        match.venue.isEmpty ? 'Add the ground' : match.venue,
                        _editGround,
                      ),
                    ]),
                    _info('Ball type', [
                      _link(
                        _c.details.ballType.isEmpty
                            ? 'Choose'
                            : _c.details.ballType,
                        _editBallType,
                      ),
                    ]),
                    _info(
                      'Captains',
                      roles('captains', 'captain', _c.details.captains),
                    ),
                    _info(
                      'Wicket keepers',
                      roles('keepers', 'wicket keeper', _c.details.keepers),
                    ),
                    _info('Match officials', [
                      _link('Add or see', () => unawaited(widget.onOfficials())),
                    ]),
                  ]),
                  if (_c.details.edits.isNotEmpty)
                    _bar(9, 'Corrections', '${_c.details.edits.length}', [
                      for (final edit in _c.details.edits.reversed)
                        Container(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          color: flowSurface,
                          child: Text(
                            edit.text,
                            style: const TextStyle(fontSize: 13, height: 1.35),
                          ),
                        ),
                    ]),
                ],
              ),
      ),
    );
  }
}

/* ------------------------------------------------------------- one ball */

enum _Kind {
  run('Runs', ExtraType.none),
  wide('Wide', ExtraType.wide),
  noBall('No ball', ExtraType.noBall),
  bye('Bye', ExtraType.bye),
  legBye('Leg bye', ExtraType.legBye);

  const _Kind(this.label, this.type);
  final String label;
  final ExtraType type;
}

class _BallSheet extends StatefulWidget {
  const _BallSheet({
    required this.ball,
    required this.where,
    required this.freeCount,
    required this.last,
    required this.rules,
    required this.fielders,
    required this.nameOf,
  });

  final BallEvent ball;
  final String where;

  /// A ball that counts may become a wide, and the other way round.
  final bool freeCount;

  /// Nothing came after it. Otherwise the one who is out stays the same: the
  /// next balls know who was at the crease.
  final bool last;
  final MatchRules rules;
  final List<String> fielders;
  final String Function(String? id) nameOf;

  @override
  State<_BallSheet> createState() => _BallSheetState();
}

class _BallSheetState extends State<_BallSheet> {
  BallEvent get _ball => widget.ball;

  late _Kind _kind = _Kind.values.firstWhere(
    (kind) => kind.type == _ball.extraType,
    orElse: () => _Kind.run,
  );

  /// Without the runs of the wide or no-ball itself.
  late int _runs = _ball.runsRun;
  late bool _boundary = _ball.isFour || _ball.isSix;
  late String? _via = _ball.details.via;
  late String _striker = _ball.batterId;
  late WicketType? _out = _ball.wicketType;
  late String? _dismissed = _ball.dismissedPlayerId;
  late String? _fielder = _ball.fielderId;
  String? _wrong;

  bool get _hasPartner => _ball.nonStrikerId.isNotEmpty;

  bool _counts(_Kind kind) => switch (kind) {
    _Kind.wide => widget.rules.wideCounts,
    _Kind.noBall => widget.rules.noBallCounts,
    _ => true,
  };

  bool _offered(_Kind kind) =>
      kind.type == _ball.extraType ||
      widget.freeCount ||
      _counts(kind) == _ball.isLegalDelivery;

  bool get _fixed => _ball.isWicket && !widget.last;

  static const _strikerOut = {
    WicketType.bowled,
    WicketType.caught,
    WicketType.lbw,
    WicketType.stumped,
    WicketType.hitWicket,
    WicketType.hitBallTwice,
  };

  List<WicketType> get _ways => [
    for (final way in {_ball.wicketType!, ..._usual})
      if (!_fixed ||
          _dismissed == _ball.batterId ||
          !_strikerOut.contains(way))
        way,
  ];

  List<WicketType> get _usual => _ball.isDelivery
      ? const [
          WicketType.bowled,
          WicketType.caught,
          WicketType.lbw,
          WicketType.runOut,
          WicketType.stumped,
          WicketType.hitWicket,
          WicketType.obstructing,
          WicketType.hitBallTwice,
        ]
      : const [
          WicketType.timedOut,
          WicketType.runOut,
          WicketType.absent,
          WicketType.retiredOut,
          WicketType.retired,
          WicketType.retiredHurt,
        ];

  void _done() {
    if ((_kind == _Kind.bye || _kind == _Kind.legBye) && _runs < 1) {
      return setState(() => _wrong = 'Enter the runs of the bye');
    }
    final BallInput input = switch (_kind) {
      _ when !_ball.isDelivery => BallInput.noDelivery,
      _Kind.run => BallInput.runs(_runs, ran: !_boundary),
      _Kind.wide => BallInput.wide(_runs, widget.rules),
      _Kind.noBall => BallInput.noBall(
        _runs,
        widget.rules,
        boundary: _boundary,
        via: _runs == 0 ? null : _via,
      ),
      _Kind.bye => BallInput.byes(_runs),
      _Kind.legBye => BallInput.byes(_runs, leg: true),
    };
    final same = _kind.type == _ball.extraType;
    final old = _ball.details;
    final fresh = input.details;
    final partner = _striker == _ball.batterId
        ? _ball.nonStrikerId
        : _ball.batterId;
    final out = _out;
    Navigator.pop(
      context,
      _ball.copyWith(
        batterId: _striker,
        nonStrikerId: partner,
        runsBat: input.runsBat,
        // A wide keeps the runs it gave when it was bowled.
        extraRuns: same && _kind == _Kind.wide
            ? _ball.givenRuns + _runs
            : same && _kind == _Kind.noBall
            ? _ball.givenRuns + (input.extraRuns - widget.rules.noBallRuns)
            : input.extraRuns,
        extraType: input.extraType,
        wicketType: out,
        dismissedPlayerId: switch (out) {
          null => null,
          _ when _strikerOut.contains(out) => _striker,
          _ => _dismissed,
        },
        fielderId: () => switch (out) {
          WicketType.caught ||
          WicketType.stumped ||
          WicketType.runOut => _fielder,
          _ => null,
        },
        details: BallDetails(
          shot: old.shot,
          stroke: old.stroke,
          side: old.side,
          ran: fresh.ran,
          counts: same ? old.counts : fresh.counts,
          given: same ? old.given : fresh.given,
          via: fresh.via,
          how: out == _ball.wicketType ? old.how : null,
        ),
      ),
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 9),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
  );

  Widget _chips<T>(
    Iterable<(T, String)> options,
    T chosen,
    ValueChanged<T> onTap,
  ) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (value, label) in options)
        FlowChoiceChip(
          label: label,
          selected: value == chosen,
          onTap: () => setState(() {
            onTap(value);
            _wrong = null;
          }),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final name = widget.nameOf;
    final boundary = _runs == 4 || _runs == 6;
    final hit = _kind == _Kind.run || (_kind == _Kind.noBall && _via == null);
    final asksWho =
        _hasPartner &&
        !_fixed &&
        const {
          WicketType.runOut,
          WicketType.obstructing,
          WicketType.timedOut,
          WicketType.retired,
          WicketType.retiredHurt,
          WicketType.retiredOut,
        }.contains(_out);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FlowSheetTitle(widget.where),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_hasPartner && _ball.isDelivery && !_fixed) ...[
                  _title('Batter on strike'),
                  _chips(
                    [
                      (_ball.batterId, name(_ball.batterId)),
                      (_ball.nonStrikerId, name(_ball.nonStrikerId)),
                    ],
                    _striker,
                    (id) => _striker = id,
                  ),
                ],
                if (_ball.isDelivery) ...[
                  _title('Delivery'),
                  _chips(
                    [
                      for (final kind in _Kind.values)
                        if (_offered(kind)) (kind, kind.label),
                    ],
                    _kind,
                    (kind) => _kind = kind,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            switch (_kind) {
                              _Kind.run => 'Runs',
                              _Kind.wide => 'Runs besides the wide',
                              _Kind.noBall => 'Runs besides the no ball',
                              _ => 'Runs',
                            },
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        FlowCounter(
                          value: _runs,
                          onChanged: (runs) => setState(() {
                            _runs = runs;
                            _boundary = runs == 4 || runs == 6;
                            _wrong = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                  if (_kind == _Kind.noBall && _runs > 0)
                    _chips<String?>(
                      const [
                        (null, 'From Bat'),
                        ('bye', 'Bye'),
                        ('legBye', 'Leg Bye'),
                      ],
                      _via,
                      (via) => _via = via,
                    ),
                  if (boundary && hit)
                    FlowCheck(
                      label: 'Boundary',
                      value: _boundary,
                      onChanged: (on) => setState(() => _boundary = on),
                    ),
                ],
                if (_out != null) ...[
                  _title('How out?'),
                  _chips<WicketType?>(
                    [for (final way in _ways) (way, way.label)],
                    _out,
                    (way) => _out = way,
                  ),
                ],
                if (asksWho) ...[
                  _title('Who?'),
                  _chips<String?>(
                    [
                      (_ball.batterId, name(_ball.batterId)),
                      (_ball.nonStrikerId, name(_ball.nonStrikerId)),
                    ],
                    _dismissed,
                    (id) => _dismissed = id,
                  ),
                ],
                if (const {
                  WicketType.caught,
                  WicketType.stumped,
                  WicketType.runOut,
                }.contains(_out)) ...[
                  _title(
                    _out == WicketType.stumped ? 'Wicket keeper' : 'Fielder',
                  ),
                  _chips<String?>(
                    [
                      for (final id in {
                        ...widget.fielders,
                        ?_ball.fielderId,
                      })
                        (id, name(id)),
                    ],
                    _fielder,
                    (id) => _fielder = _fielder == id ? null : id,
                  ),
                ],
                if (!_ball.isWicket)
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: FlowSmallPrint(
                      '*An out that is missing has to be scored again: go back with UNDO.',
                    ),
                  ),
                if (_wrong != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _wrong!,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        FlowSplitBar(
          quiet: 'Cancel',
          onQuiet: () => Navigator.pop(context),
          label: 'Save',
          onPressed: _done,
        ),
      ],
    );
  }
}
