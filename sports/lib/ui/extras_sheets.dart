import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/match_details.dart';
import '../domain/ball_input.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// More runs than this on one ball are a slip of the finger.
const mostRunsOfABall = 20;
const _tooMany = 'That is more than $mostRunsOfABall runs';

/// "1 run", "3 runs".
String runsInWords(int runs) => runs == 1 ? '1 run' : '$runs runs';

/// A small field for a number of runs.
class RunsField extends StatelessWidget {
  const RunsField({
    super.key,
    required this.controller,
    this.onDone,
    this.onChanged,
    this.autofocus = true,
    this.width = 76,
  });

  final TextEditingController controller;
  final VoidCallback? onDone;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(2),
      ],
      onChanged: onChanged,
      onSubmitted: onDone == null ? null : (_) => onDone!(),
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      decoration: const InputDecoration(
        hintText: '0',
        isDense: true,
        contentPadding: EdgeInsets.symmetric(vertical: 10),
      ),
    ),
  );
}

/// Asks for any number of runs. [check] answers what is wrong with a number.
Future<int?> askRuns(
  BuildContext context, {
  required String title,
  String note = '',
  String? Function(int runs)? check,
}) => showFlowSheet<int>(
  context,
  builder: (_) => _RunsSheet(title: title, note: note, check: check),
);

class _RunsSheet extends StatefulWidget {
  const _RunsSheet({required this.title, required this.note, this.check});

  final String title;
  final String note;
  final String? Function(int runs)? check;

  @override
  State<_RunsSheet> createState() => _RunsSheetState();
}

class _RunsSheetState extends State<_RunsSheet> {
  final _runs = TextEditingController();
  String? _wrong;

  @override
  void dispose() {
    _runs.dispose();
    super.dispose();
  }

  void _done() {
    final runs = int.tryParse(_runs.text);
    final wrong = runs == null ? 'Enter runs scored' : widget.check?.call(runs);
    if (wrong != null) return setState(() => _wrong = wrong);
    Navigator.pop(context, runs);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FlowSheetTitle(widget.title),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          RunsField(key: const Key('runs'), controller: _runs, onDone: _done),
          const SizedBox(width: 10),
          const Text('Runs', style: TextStyle(fontSize: 15)),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
        child: _wrong != null
            ? Text(
                _wrong!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.error,
                ),
              )
            : FlowSmallPrint(widget.note, align: TextAlign.center),
      ),
      FlowSplitBar(
        quiet: 'Cancel',
        onQuiet: () => Navigator.pop(context),
        label: 'Ok',
        onPressed: _done,
      ),
    ],
  );
}

/// A wide or a no-ball with the runs taken on it. [onRules] opens the match
/// rules and answers the new ones.
Future<BallInput?> chooseWideOrNoBall(
  BuildContext context, {
  required bool noBall,
  required MatchRules rules,
  required Future<MatchRules?> Function() onRules,
}) => showFlowSheet<BallInput>(
  context,
  builder: (_) =>
      _WideOrNoBallSheet(noBall: noBall, rules: rules, onRules: onRules),
);

class _WideOrNoBallSheet extends StatefulWidget {
  const _WideOrNoBallSheet({
    required this.noBall,
    required this.rules,
    required this.onRules,
  });

  final bool noBall;
  final MatchRules rules;
  final Future<MatchRules?> Function() onRules;

  @override
  State<_WideOrNoBallSheet> createState() => _WideOrNoBallSheetState();
}

class _WideOrNoBallSheetState extends State<_WideOrNoBallSheet> {
  late MatchRules _rules = widget.rules;

  /// The runs of a no-ball, while its source is asked for.
  int? _more;
  bool _boundary = true;

  /// After "+": any number of runs.
  bool _typing = false;
  final _typed = TextEditingController();
  String? _source;

  String get _short => widget.noBall ? 'NB' : 'WD';
  int get _runs => int.tryParse(_typed.text) ?? 0;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _choose(int more) {
    if (widget.noBall && more > 0) {
      setState(() {
        _more = more;
        _boundary = more == 4 || more == 6;
      });
    } else {
      _done(more);
    }
  }

  void _done(int more, {String? via}) => Navigator.pop(
    context,
    widget.noBall
        ? BallInput.noBall(
            more,
            _rules,
            boundary: _boundary,
            via: via == _bat ? null : via,
          )
        : BallInput.wide(more, _rules),
  );

  void _typedOk() {
    if (_runs > mostRunsOfABall) return flowWarn(context, _tooMany);
    if (widget.noBall && _runs > 0 && _source == null) {
      return flowWarn(context, 'Select bye, leg bye or from bat option.');
    }
    _done(_runs, via: _source);
  }

  static const _bat = 'bat';

  /// From where the runs of a no-ball came. [onChosen] gets the answer.
  Widget _sources(ValueChanged<String> onChosen, {String? chosen}) => Column(
    children: [
      if ((_typing ? _runs : _more) case 4 || 6)
        // As wide as its words, in the middle.
        IntrinsicWidth(
          child: FlowCheck(
            label: 'Boundary',
            value: _boundary,
            onChanged: (on) => setState(() => _boundary = on),
          ),
        ),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 20,
        children: [
          for (final (label, source) in const [
            ('From Bat', _bat),
            ('Bye', 'bye'),
            ('Leg Bye', 'legBye'),
          ])
            FlowRadio(
              label: label,
              selected: chosen == source,
              onTap: () => onChosen(source),
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final base = widget.noBall ? _rules.noBallRuns : _rules.wideRuns;
    return SafeArea(
      top: false,
      bottom: !_typing,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FlowSheetTitle(
            '${widget.noBall ? 'No ball' : 'Wide ball'} (${runsInWords(base)})',
            trailing: IconButton(
              tooltip: 'Match rules',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.settings_outlined, size: 22),
              onPressed: () async {
                final rules = await widget.onRules();
                if (rules != null && mounted) setState(() => _rules = rules);
              },
            ),
          ),
          if (_typing) ..._anyRuns(base) else ..._keys(),
        ],
      ),
    );
  }

  List<Widget> _keys() => [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 4,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.05,
        children: [
          for (var runs = 0; runs <= 6; runs++)
            _RunKey(
              '$_short + $runs',
              chosen: _more == runs,
              onTap: () => _choose(runs),
            ),
          _RunKey('+', onTap: () => setState(() => _typing = true)),
        ],
      ),
    ),
    AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: _more == null
          ? const SizedBox(width: double.infinity, height: 8)
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: _sources((source) => _done(_more!, via: source)),
            ),
    ),
  ];

  /// "NB + [3] = 4"
  List<Widget> _anyRuns(int base) => [
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          '$_short  + ',
          style: TextStyle(fontSize: 15, color: flowMuted),
        ),
        const SizedBox(width: 6),
        RunsField(
          key: const Key('runs'),
          controller: _typed,
          onDone: _typedOk,
          onChanged: (_) => setState(() {
            _boundary = _runs == 4 || _runs == 6;
          }),
        ),
        const SizedBox(width: 10),
        Text(
          '=  ${_runs + base}',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ],
    ),
    AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: widget.noBall && _runs > 0
          ? Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: _sources(
                (source) => setState(() => _source = source),
                chosen: _source,
              ),
            )
          : const SizedBox(width: double.infinity),
    ),
    const SizedBox(height: 16),
    FlowSplitBar(
      quiet: 'Cancel',
      onQuiet: () => Navigator.pop(context),
      label: 'Ok',
      onPressed: _typedOk,
    ),
  ];
}

class _RunKey extends StatelessWidget {
  const _RunKey(this.label, {super.key, required this.onTap, this.chosen = false});

  final String label;
  final VoidCallback onTap;
  final bool chosen;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      minimumSize: Size.zero,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      foregroundColor: chosen ? AppColors.onNeon : flowTeal,
      backgroundColor: chosen ? AppColors.neon : null,
      side: BorderSide(color: chosen ? AppColors.neon : flowTeal),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
    ),
    child: FittedBox(
      child: Text(
        label,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// Byes or leg byes. [keeperName] is shown for byes; [onKeeper] changes it and
/// answers the new name.
Future<int?> chooseByes(
  BuildContext context, {
  required bool leg,
  String keeperName = '',
  Future<String?> Function()? onKeeper,
}) => showFlowSheet<int>(
  context,
  builder: (_) => _ByesSheet(leg: leg, keeperName: keeperName, onKeeper: onKeeper),
);

class _ByesSheet extends StatefulWidget {
  const _ByesSheet({
    required this.leg,
    required this.keeperName,
    required this.onKeeper,
  });

  final bool leg;
  final String keeperName;
  final Future<String?> Function()? onKeeper;

  @override
  State<_ByesSheet> createState() => _ByesSheetState();
}

class _ByesSheetState extends State<_ByesSheet> {
  late String _keeper = widget.keeperName;

  /// After "+": any number of runs. One to four are scored at a tap.
  bool _typing = false;
  final _typed = TextEditingController(text: '5');

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _type() => setState(() {
    _typing = true;
    _typed.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _typed.text.length,
    );
  });

  void _typedOk() {
    final runs = int.tryParse(_typed.text) ?? 0;
    if (runs < 1) return flowWarn(context, 'Enter runs scored');
    if (runs > mostRunsOfABall) return flowWarn(context, _tooMany);
    Navigator.pop(context, runs);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: !_typing,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FlowSheetTitle(widget.leg ? 'Leg bye runs' : 'Bye runs'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                for (final runs in const [1, 2, 3, 4])
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: SizedBox(
                      width: 46,
                      height: 42,
                      child: _RunKey(
                        '$runs',
                        key: Key('byes-$runs'),
                        onTap: () => Navigator.pop(context, runs),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 46,
                  height: 42,
                  child: _RunKey(
                    '+',
                    key: const Key('byes-more'),
                    chosen: _typing,
                    onTap: _type,
                  ),
                ),
                if (_typing) ...[
                  const SizedBox(width: 10),
                  RunsField(
                    key: const Key('runs'),
                    controller: _typed,
                    width: 62,
                    onDone: _typedOk,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!widget.leg && widget.onKeeper != null)
          KeeperLine(
            name: _keeper,
            centered: true,
            onChange: () async {
              final name = await widget.onKeeper!();
              if (name != null && mounted) setState(() => _keeper = name);
            },
          ),
        const SizedBox(height: 18),
        if (_typing)
          FlowSplitBar(
            quiet: 'Cancel',
            onQuiet: () => Navigator.pop(context),
            label: 'Ok',
            onPressed: _typedOk,
          ),
      ],
    ),
  );
}

/// The wicket keeper with a link to change them.
class KeeperLine extends StatelessWidget {
  const KeeperLine({
    super.key,
    required this.name,
    required this.onChange,
    this.role = 'Wicket keeper',
    this.centered = false,
  });

  final String name;
  final VoidCallback onChange;
  final String role;
  final bool centered;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
    child: Row(
      mainAxisAlignment: centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Icon(
          Icons.sports_handball_rounded,
          size: centered ? 21 : 18,
          color: centered ? flowText : flowMuted,
        ),
        const SizedBox(width: 8),
        Flexible(
          fit: centered ? FlexFit.loose : FlexFit.tight,
          child: Text(
            name.isEmpty ? '$role not chosen' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: name.isEmpty ? flowMuted : flowText,
            ),
          ),
        ),
        TextButton(
          onPressed: onChange,
          child: Text(name.isEmpty ? 'Choose' : 'Change'),
        ),
      ],
    ),
  );
}
