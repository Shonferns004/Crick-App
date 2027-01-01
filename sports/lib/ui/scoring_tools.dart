import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/match_details.dart';
import '../state/match_controller.dart';
import 'extras_sheets.dart';
import 'flow_cards.dart';
import 'flow_widgets.dart';
import 'player_picker_screen.dart';
import 'start_match_shared.dart';

/// The windows behind the gear of the scoring page. Each one changes the match
/// through its controller; the page looks at what came of it.

/// Overs that have begun in this innings: fewer is not possible any more.
int _begun(MatchController c) => ((c.state?.legalBalls ?? 0) + 5) ~/ 6;

String _inWords(int overs) => overs == 1 ? '1 over' : '$overs overs';

/* -------------------------------------------------------------- overs */

Future<void> changeMatchOvers(BuildContext context, MatchController c) async {
  final now = c.match!.overs;
  final chase = c.currentInnings?.number != 1;
  final least = _begun(c).clamp(1, now);
  var overs = now;
  String? wrong;
  final ok = await showFlowForm<bool>(
    context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => FlowForm(
        title: 'Change match overs',
        onOk: () {
          if (chase || (overs >= least && overs <= mostMatchOvers)) {
            Navigator.pop(context, true);
          } else {
            setState(
              () => wrong = 'Enter overs from $least to $mostMatchOvers',
            );
          }
        },
        children: [
          TextFormField(
            key: const Key('match-overs'),
            initialValue: '$now',
            enabled: !chase,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: const InputDecoration(labelText: 'Overs'),
            onChanged: (text) => setState(() {
              overs = int.tryParse(text) ?? 0;
              wrong = null;
            }),
          ),
          if (wrong != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _Wrong(wrong!),
            ),
          const SizedBox(height: 10),
          const FlowSmallPrint(
            '*You cannot change match overs in second innings.',
          ),
          if (chase)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: FlowSmallPrint(
                'Rain made the chase shorter? Use Revise Target in the settings.',
              ),
            ),
        ],
      ),
    ),
  );
  if (ok == true && !chase && overs != now) await c.changeOvers(overs);
}

/* ------------------------------------------------- bonus and penalty runs */

/// Runs that belong to no ball. For a penalty the scorer chooses the team
/// that is punished: the other one gets the runs.
Future<void> giveTeamRuns(
  BuildContext context,
  MatchController c, {
  required bool penalty,
}) async {
  final given = await showFlowForm<({bool batting, int runs})>(
    context,
    builder: (_) => _TeamRunsForm(controller: c, penalty: penalty),
  );
  if (given == null) return;
  await c.addRuns(
    given.runs,
    toBattingSide: penalty ? !given.batting : given.batting,
    bonus: !penalty,
  );
}

class _TeamRunsForm extends StatefulWidget {
  const _TeamRunsForm({required this.controller, required this.penalty});

  final MatchController controller;
  final bool penalty;

  @override
  State<_TeamRunsForm> createState() => _TeamRunsFormState();
}

class _TeamRunsFormState extends State<_TeamRunsForm> {
  late final _runs = TextEditingController(text: widget.penalty ? '5' : '');
  bool? _batting;
  String? _wrong;

  @override
  void dispose() {
    _runs.dispose();
    super.dispose();
  }

  void _done() {
    final runs = int.tryParse(_runs.text) ?? 0;
    final batting = _batting;
    if (batting == null) return setState(() => _wrong = 'Select a team');
    if (runs < 1) return setState(() => _wrong = 'Enter runs');
    Navigator.pop(context, (batting: batting, runs: runs));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final batting = _batting;
    // The side that gets the runs bats later: they wait for its innings.
    final later =
        batting != null &&
        c.currentInnings?.number == 1 &&
        batting == widget.penalty;
    return FlowForm(
      title: widget.penalty ? 'Give penalty runs' : 'Add bonus runs',
      onOk: _done,
      children: [
        Text(
          widget.penalty
              ? 'Select team which is facing penalty'
              : 'Select team which gets the runs',
          style: TextStyle(fontSize: 13.5, color: flowMuted),
        ),
        const SizedBox(height: 4),
        for (final (team, isBatting) in [
          (c.battingTeam, true),
          (c.bowlingTeam, false),
        ])
          FlowRadio(
            key: Key(isBatting ? 'runs-batting' : 'runs-bowling'),
            label: '${team?.name ?? 'Team'} (${isBatting ? 'batting' : 'bowling'})',
            selected: batting == isBatting,
            onTap: () => setState(() {
              _batting = isBatting;
              _wrong = null;
            }),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            RunsField(
              key: const Key('team-runs'),
              controller: _runs,
              autofocus: false,
              onDone: _done,
            ),
            const SizedBox(width: 10),
            const Text('Runs', style: TextStyle(fontSize: 15)),
          ],
        ),
        if (_wrong != null || later)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _wrong != null
                ? _Wrong(_wrong!)
                : FlowSmallPrint(
                    '${c.bowlingTeam?.name ?? 'This team'} '
                    'starts its innings with these runs.',
                  ),
          ),
      ],
    );
  }
}

class _Wrong extends StatelessWidget {
  const _Wrong(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.error,
    ),
  );
}

/* ------------------------------------------------- end of an innings */

/// How the scorer ends the innings; null when it goes on.
Future<String?> askEndInnings(BuildContext context, MatchController c) {
  final chase = c.currentInnings?.number == 2;
  final s = c.state!;
  String? why;
  return showFlowForm<String>(
    context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => FlowForm(
        title: 'End innings',
        onOk: why == null ? null : () => Navigator.pop(context, why),
        children: [
          Text(
            '${c.battingTeam?.name ?? 'Batting side'}  ${s.runs}/${s.wickets} (${s.oversText})',
            style: TextStyle(fontSize: 13.5, color: flowMuted),
          ),
          const SizedBox(height: 14),
          FlowDiscCards(
            keyPrefix: 'end-',
            cards: const [
              (value: 'All out', label: 'All out', art: FlowArt.allOut),
              (
                value: 'Declared',
                label: 'Declare innings',
                art: FlowArt.declare,
              ),
              (value: 'Penalty', label: 'Penalty', art: FlowArt.penalty),
              (value: 'Rain', label: 'Rain', art: FlowArt.rain),
              (value: 'Ended', label: 'Other', art: FlowArt.other),
            ],
            chosen: why,
            onChosen: (words) => setState(() => why = words),
          ),
          const SizedBox(height: 10),
          FlowSmallPrint(
            chase
                ? 'This ends the match: ${c.buildResultText()}.'
                      '${why == 'Rain' ? ' If rain made the chase shorter, set the new target first with Revise Target.' : ''}'
                : '${c.bowlingTeam?.name ?? 'The other team'} bats next.',
          ),
        ],
      ),
    ),
  );
}

/// Who won, or that nobody did. Null when the match goes on.
Future<MatchEnding?> askEndMatch(BuildContext context, MatchController c) =>
    showFlowForm<MatchEnding>(context, builder: (_) => _EndMatchForm(c));

class _EndMatchForm extends StatefulWidget {
  const _EndMatchForm(this.controller);

  final MatchController controller;

  @override
  State<_EndMatchForm> createState() => _EndMatchFormState();
}

class _EndMatchFormState extends State<_EndMatchForm> {
  final _reason = TextEditingController();
  String? _kind;
  String? _winnerId;
  bool _allOvers = true;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _without(String kind, bool on) => setState(() {
    _kind = on ? kind : null;
    _winnerId = null;
  });

  @override
  Widget build(BuildContext context) => FlowForm(
    title: 'Match Result',
    onOk: _kind == null
        ? null
        : () => Navigator.pop(
            context,
            MatchEnding(
              kind: _kind!,
              winnerId: _winnerId,
              reason: _reason.text.trim(),
              allOvers: _kind != 'abandoned' && _allOvers,
            ),
          ),
    children: [
      Text(
        'Who won the match?',
        style: TextStyle(fontSize: 13.5, color: flowMuted),
      ),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final team in [widget.controller.teamA, widget.controller.teamB])
            if (team != null)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FlowPickCard(
                  key: Key('winner-${team.id}'),
                  width: 104,
                  label: team.name,
                  picture: FlowTeamPicture(team),
                  selected: _winnerId == team.id,
                  onTap: () => setState(() {
                    _kind = 'won';
                    _winnerId = team.id;
                  }),
                ),
              ),
        ],
      ),
      const SizedBox(height: 8),
      FlowCheck(
        label: 'Match Drawn',
        value: _kind == 'draw',
        onChanged: (on) => _without('draw', on),
      ),
      FlowCheck(
        label: 'Match Abandoned',
        value: _kind == 'abandoned',
        onChanged: (on) => _without('abandoned', on),
      ),
      if (_kind != 'abandoned')
        FlowCheck(
          label: 'Consider all overs for NRR calculation',
          value: _allOvers,
          onChanged: (on) => setState(() => _allOvers = on),
        ),
      const SizedBox(height: 6),
      TextField(
        controller: _reason,
        maxLength: 80,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: 'Enter Reason',
          counterText: '',
        ),
      ),
    ],
  );
}

/* -------------------------------------------------------------- notes */

Future<void> addScorerNote(BuildContext context, MatchController c) async {
  final text = await showFlowForm<String>(
    context,
    builder: (_) => _NoteForm(c.details.notes),
  );
  if (text != null) await c.addNote(text);
}

class _NoteForm extends StatefulWidget {
  const _NoteForm(this.notes);

  final List<ScorerNote> notes;

  @override
  State<_NoteForm> createState() => _NoteFormState();
}

class _NoteFormState extends State<_NoteForm> {
  static const _other = 'Other notes';

  final _words = TextEditingController();
  String? _card;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  String get _text {
    if (_card != _other) return _card ?? '';
    return _words.text.trim();
  }

  @override
  Widget build(BuildContext context) => FlowForm(
    title: 'Scorer Notes',
    onOk: _text.isEmpty ? null : () => Navigator.pop(context, _text),
    children: [
      FlowDiscCards(
        keyPrefix: 'note-',
        cards: const [
          (
            value: 'New ball change',
            label: 'New ball change',
            art: FlowArt.newBall,
          ),
          (
            value: 'Old ball change',
            label: 'Old ball change',
            art: FlowArt.oldBall,
          ),
          (
            value: 'Last hour start',
            label: 'Last hour start',
            art: FlowArt.hour,
          ),
          (value: _other, label: _other, art: FlowArt.note),
        ],
        chosen: _card,
        onChosen: (card) => setState(() => _card = card),
      ),
      if (_card == _other)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TextField(
            key: const Key('note'),
            controller: _words,
            autofocus: true,
            maxLength: 120,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Write a note',
              counterText: '',
            ),
          ),
        ),
      for (final note in widget.notes.reversed.take(4))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: FlowSmallPrint('${note.text}\n${note.score}'),
        ),
    ],
  );
}

/* ------------------------------------------------------------ batters */

/// Which of the two batters, for a change; answers the player's id.
Future<String?> askWhichBatter(
  BuildContext context,
  MatchController c, {
  required String striker,
  required String? nonStriker,
  String? chosen,
}) {
  return showFlowForm<String>(
    context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => FlowForm(
        title: 'Who do you want to change?',
        onOk: chosen == null ? null : () => Navigator.pop(context, chosen),
        children: [
          Row(
            children: [
              for (final (id, role) in [
                (striker, 'Striker'),
                if (nonStriker != null) (nonStriker, 'Non Striker'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FlowPickCard(
                    key: Key('change-$id'),
                    width: 104,
                    label: c.nameOf(id),
                    caption: role,
                    picture: FlowPlayerPicture(id: id, name: c.nameOf(id)),
                    selected: chosen == id,
                    onTap: () => setState(() => chosen = id),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// After a catch or a run out nobody but the scorer knows who ran to which
/// end. Answers the id of the striker.
Future<String?> askWhoIsOnStrike(
  BuildContext context,
  MatchController c, {
  required String striker,
  required String nonStriker,
}) {
  var chosen = striker;
  return showFlowForm<String>(
    context,
    canCancel: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => FlowForm(
        title: 'Who is on strike?',
        canCancel: false,
        onOk: () => Navigator.pop(context, chosen),
        children: [
          Row(
            children: [
              for (final id in [striker, nonStriker])
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FlowPickCard(
                    key: Key('strike-$id'),
                    width: 104,
                    label: c.nameOf(id),
                    picture: FlowPlayerPicture(id: id, name: c.nameOf(id)),
                    selected: chosen == id,
                    onTap: () => setState(() => chosen = id),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Somebody who has not batted, in place of [oldId].
Future<String?> pickReplacement(
  BuildContext context,
  MatchController c,
  String oldId, {
  required Set<String> atCrease,
  Future<void> Function()? onAdd,
}) async {
  final name = c.nameOf(oldId);
  final id = await Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => PlayerPickerScreen(
        title: 'Select batter to replace $name',
        heading: 'Yet to bat',
        load: () => [
          for (final id in c.battingOrder)
            if (!atCrease.contains(id) &&
                !(c.state?.batters[id]?.hasBatted ?? false))
              PickablePlayer(id, c.nameOf(id)),
        ],
        onAdd: onAdd,
      ),
    ),
  );
  if (id == null || !context.mounted) return null;
  final sure = await flowAsk(
    context,
    title: 'Replace batter',
    text:
        'All records of $name will be transferred to ${c.nameOf(id)}. Continue?',
  );
  return sure ? id : null;
}

/* ------------------------------------------------------ revised target */

/// Duckworth-Lewis, or overs and a target worked out somewhere else. Pops
/// true when something was changed.
class ReviseTargetScreen extends StatefulWidget {
  const ReviseTargetScreen({super.key, required this.controller});

  final MatchController controller;

  @override
  State<ReviseTargetScreen> createState() => _ReviseTargetScreenState();
}

class _ReviseTargetScreenState extends State<ReviseTargetScreen> {
  MatchController get _c => widget.controller;
  bool get _chase => _c.currentInnings?.number == 2;

  /// Somebody already entered a target by hand: the tables do not fit it.
  bool get _byHandBefore => _c.details.revisedBy == 'VJD';

  late bool _dls = !_byHandBefore;
  bool? _goesOn;
  final _lost = TextEditingController();
  late final _overs = TextEditingController(text: '${_c.match!.overs}');
  late final _target = TextEditingController(
    text: _chase ? '${_c.currentInnings?.target ?? ''}' : '',
  );
  String? _wrong;
  bool _busy = false;

  @override
  void dispose() {
    _lost.dispose();
    _overs.dispose();
    _target.dispose();
    super.dispose();
  }

  /// The overs that can still be lost: one over at least is played.
  int get _most {
    final limit = _c.state!.oversLimit;
    return _c.oversToCome < limit ? _c.oversToCome : limit - 1;
  }

  int? get _lostOvers {
    final lost = int.tryParse(_lost.text);
    return lost == null || lost < 1 || lost > _most ? null : lost;
  }

  String? _problem() {
    if (_dls) {
      return _lostOvers == null ? 'Enter overs lost from 1 to $_most' : null;
    }
    if (!_chase && _goesOn == null) return 'Choose how the innings goes on';
    final overs = int.tryParse(_overs.text) ?? 0;
    // A chase after this innings may have any number of overs.
    final least = _chase || _goesOn == true ? _begun(_c).clamp(1, 999) : 1;
    final most = _c.details.oversBefore ?? _c.match!.overs;
    if (overs < least || overs > most) return 'Enter overs from $least to $most';
    if (!_chase && _goesOn == true) return null;
    return (int.tryParse(_target.text) ?? 0) < 1 ? 'Enter the target' : null;
  }

  Future<void> _done() async {
    final wrong = _problem();
    if (wrong != null) return setState(() => _wrong = wrong);
    setState(() => _busy = true);
    if (_dls) {
      await _c.reviseByDls(_lostOvers!);
    } else {
      final overs = int.parse(_overs.text);
      if (!_chase && _goesOn == true) {
        await _c.changeOvers(overs);
      } else {
        if (!_chase) await _c.startSecondInnings(endedBy: 'Rain');
        await _c.reviseByHand(overs: overs, target: int.parse(_target.text));
      }
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    await _c.dropRevision();
    if (mounted) Navigator.pop(context, true);
  }

  Widget _number(String label, TextEditingController field, String key) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
            const SizedBox(width: 10),
            SizedBox(
              width: 86,
              child: TextField(
                key: Key(key),
                controller: field,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                onChanged: (_) => setState(() => _wrong = null),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '0',
                  contentPadding: EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ],
        ),
      );

  /// What the tables say about the overs typed so far.
  String get _meaning {
    final lost = _lostOvers;
    if (lost == null) {
      return _chase
          ? 'The new target is shown here.'
          : 'Both innings get shorter. The target is worked out when this innings is over.';
    }
    final next = _c.dlsAfter(lost);
    final target = next.target;
    if (target == null) {
      return 'The match is ${_inWords(next.overs)} a side now. The target is worked out when this innings is over.';
    }
    final need = target - _c.state!.runs;
    return 'New target: $target in ${_inWords(next.overs)}. '
        '${need > 0 ? '${_c.battingTeam?.name ?? 'The chasing side'} need $need more.' : 'The target is reached already.'}';
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: const FlowAppBar(title: 'Revise target'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_c.details.isRevised)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FlowNotice(
                    icon: Icons.thunderstorm_outlined,
                    text:
                        'This match was revised (${_c.details.revisedBy}): '
                        '${_inWords(_c.match!.overs)} a side now'
                        '${_c.details.oversBefore == null ? '' : ', ${_c.details.oversBefore} before'}.',
                  ),
                  TextButton(
                    onPressed: _busy ? null : _remove,
                    child: const Text('Remove revision'),
                  ),
                ],
              ),
            ),
          _card(
            chosen: _dls,
            title: 'Apply in-built DLS method',
            note: _byHandBefore
                ? '*A target was entered by hand. Remove it to use DLS.'
                : '*Based on the published Duckworth-Lewis tables (standard edition).',
            onTap: _byHandBefore ? null : () => setState(() => _dls = true),
            children: [
              _number(
                'Enter overs lost for this innings:',
                _lost,
                'overs-lost',
              ),
              const SizedBox(height: 10),
              FlowSmallPrint(_meaning),
            ],
          ),
          _card(
            chosen: !_dls,
            title: 'Apply VJD or any other method',
            note:
                "*After you apply this, you won't be able to apply in-built DLS for this match.",
            onTap: () => setState(() => _dls = false),
            children: [
              if (!_chase)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      for (final (goesOn, label, icon) in const [
                        (true, 'Continue innings', Icons.play_arrow_rounded),
                        (false, 'End innings', Icons.stop_rounded),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: FlowIconCard(
                            label: label,
                            icon: icon,
                            width: 124,
                            selected: _goesOn == goesOn,
                            onTap: () => setState(() {
                              _goesOn = goesOn;
                              _wrong = null;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
              if (_chase || _goesOn != null)
                _number(
                  _goesOn == true ? 'Overs a side' : 'Overs of the chase',
                  _overs,
                  'new-overs',
                ),
              if (_chase || _goesOn == false)
                _number('Target (runs to win)', _target, 'new-target'),
            ],
          ),
          if (_wrong != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _Wrong(_wrong!),
            ),
        ],
      ),
      bottomNavigationBar: FlowSplitBar(
        quiet: 'Cancel',
        onQuiet: () => Navigator.pop(context),
        label: 'Ok',
        loading: _busy,
        onPressed: _done,
      ),
    ),
  );

  Widget _card({
    required bool chosen,
    required String title,
    required String note,
    required VoidCallback? onTap,
    required List<Widget> children,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
        decoration: BoxDecoration(
          color: flowSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: chosen ? flowTeal : flowLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FlowRadio(label: title, selected: chosen, onTap: onTap ?? () {}),
            FlowSmallPrint(note),
            if (chosen) ...children,
          ],
        ),
      ),
    ),
  );
}
