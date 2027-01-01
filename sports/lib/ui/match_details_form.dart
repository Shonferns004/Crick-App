import 'dart:async';

import 'package:flutter/material.dart';

import '../data/match_details.dart';
import '../data/models.dart';
import 'ball_icon.dart';
import 'city_picker_screen.dart';
import 'flow_widgets.dart';
import 'ground_picker_screen.dart';
import 'match_officials_screen.dart';
import 'powerplay_screen.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// Asks for the day and then for the time of a match.
Future<DateTime?> pickMatchTime(BuildContext context, DateTime before) async {
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: before,
    firstDate: now.subtract(const Duration(days: 1)),
    lastDate: now.add(const Duration(days: 730)),
    builder: flowChildTheme,
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(before),
    builder: flowChildTheme,
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// Overs, place, time, ball, pitch and officials of the match in [draft].
class MatchDetailsForm extends StatefulWidget {
  const MatchDetailsForm({
    super.key,
    required this.draft,
    this.oversFocus,
    this.perBowlerFocus,
  });

  final StartMatchDraft draft;
  final FocusNode? oversFocus;
  final FocusNode? perBowlerFocus;

  @override
  State<MatchDetailsForm> createState() => _MatchDetailsFormState();
}

class _MatchDetailsFormState extends State<MatchDetailsForm> {
  StartMatchDraft get _draft => widget.draft;

  late final _overs = TextEditingController(text: _number(_draft.overs));
  late final _perBowler = TextEditingController(
    text: _number(_draft.oversPerBowler),
  );

  /// Nearly every match is the same; the other types are one tap away.
  bool _allFormats = false;

  /// Somebody chose the powerplay by hand: it stays while it fits.
  late bool _ownPlays = _draft.powerPlays.isNotEmpty;

  /// Somebody typed the overs of a bowler.
  bool _ownPerBowler = false;

  static String _number(int value) => value < 1 ? '' : '$value';

  @override
  void dispose() {
    _overs.dispose();
    _perBowler.dispose();
    super.dispose();
  }

  /// The overs decide how many one bowler may bowl, and the powerplay. In a
  /// long match the scorer says how many a bowler may bowl.
  void _oversTyped(String text) {
    final overs = int.tryParse(text) ?? 0;
    setState(() {
      _draft.overs = overs;
      if (overs <= mostUsualOvers) {
        _ownPerBowler = false;
        _draft.oversPerBowler = oversPerBowlerFor(overs);
      } else if (!_ownPerBowler || _draft.oversPerBowler > overs) {
        _ownPerBowler = false;
        _draft.oversPerBowler = 0;
      }
      if (!_ownPerBowler) _perBowler.text = _number(_draft.oversPerBowler);
      final plays = _draft.powerPlays;
      if (!_ownPlays || plays.any((play) => play.any((over) => over > overs))) {
        _ownPlays = false;
        _draft.powerPlays = overs < 1 ? const [] : PowerPlayScreen.usual(overs);
      }
    });
  }

  void _perBowlerTyped(String text) {
    final typed = int.tryParse(text) ?? 0;
    final most = _draft.overs;
    _ownPerBowler = typed > 0;
    setState(
      () => _draft.oversPerBowler = typed < 1
          ? (most > mostUsualOvers ? 0 : oversPerBowlerFor(most))
          : typed > most
          ? most
          : typed,
    );
    if (typed > most && most > 0) _perBowler.text = '$most';
  }

  Future<void> _powerPlay() async {
    if (_draft.overs < 1) {
      widget.oversFocus?.requestFocus();
      return flowWarn(context, 'Enter number of overs');
    }
    final plays = await Navigator.of(context).push<List<List<int>>>(
      MaterialPageRoute(
        builder: (_) =>
            PowerPlayScreen(overs: _draft.overs, chosen: _draft.powerPlays),
      ),
    );
    if (plays == null || !mounted) return;
    setState(() {
      _ownPlays = true;
      _draft.powerPlays = plays;
    });
  }

  Future<void> _city() async {
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CityPickerScreen(
          selected: _draft.city.isEmpty ? null : _draft.city,
        ),
      ),
    );
    if (city != null && mounted) setState(() => _draft.city = city);
  }

  Future<void> _ground() async {
    final ground = await Navigator.of(context).push<GroundOption>(
      MaterialPageRoute(
        builder: (_) =>
            GroundPickerScreen(city: _draft.city, selected: _draft.ground),
      ),
    );
    if (ground != null && mounted) setState(() => _draft.ground = ground.name);
  }

  Future<void> _dateAndTime() async {
    final time = await pickMatchTime(context, _draft.scheduledAt);
    if (time != null && mounted) setState(() => _draft.scheduledAt = time);
  }

  Future<void> _officials() async {
    final chosen = await Navigator.of(context).push<ChosenOfficials>(
      MaterialPageRoute(
        builder: (_) => MatchOfficialsScreen(chosen: _draft.officials),
      ),
    );
    if (chosen != null && mounted) setState(() => _draft.officials = chosen);
  }

  Future<void> _format(MatchFormat format) async {
    if (format == _draft.format) return;
    final change = await flowAsk(
      context,
      text:
          'Do you want to change your match type from '
          '**${_draft.format.label}** to **${format.label}**?',
      yes: 'Continue',
    );
    if (change && mounted) setState(() => _draft.format = format);
  }

  Widget _section(String title, Widget child, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FlowSectionTitle(title, trailing: trailing),
        const SizedBox(height: 9),
        child,
      ],
    ),
  );

  Widget _chips(List<Widget> chips) =>
      Wrap(spacing: 8, runSpacing: 8, children: chips);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section('Match type', _formats()),
        const SizedBox(height: 18),
        _length(),
        const SizedBox(height: 18),
        FlowUnderlineTap(
          label: 'City / town*',
          value: _draft.city,
          onTap: _city,
        ),
        const SizedBox(height: 18),
        FlowUnderlineTap(
          label: 'Ground',
          value: _draft.ground,
          onTap: _ground,
        ),
        const SizedBox(height: 18),
        FlowUnderlineTap(
          label: 'Date and time',
          value: flowDateLabel(_draft.scheduledAt),
          onTap: _dateAndTime,
        ),
        _section(
          'Ball type',
          _chips([
            for (final ball in BallType.values)
              FlowChoiceChip(
                label: ball.label,
                selected: _draft.ballType == ball,
                onTap: () => setState(() => _draft.ballType = ball),
                leading: BallIcon(ball.label, size: 22),
              ),
          ]),
        ),
        if (_draft.format.hasWheel)
          _section(
            'Wagon wheel',
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Show wagon wheel for 1s, 2s and 3s',
                    style: TextStyle(fontSize: 14, height: 1.3),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 34,
                  child: FittedBox(
                    child: Switch(
                      value: _draft.rules.wheelRuns,
                      onChanged: (on) => setState(
                        () => _draft.rules = _draft.rules.copyWith(
                          wheelRuns: on,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        _section('Pitch type', _pitches()),
        _section('Match officials', _officialIcons()),
      ],
    ),
  );

  Widget _formats() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topLeft,
        child: Wrap(
          spacing: 8,
          children: [
            for (final format in _allFormats
                ? MatchFormat.values
                : [_draft.format])
              FlowChoiceChip(
                label: format.label,
                solid: true,
                small: true,
                selected: _draft.format == format,
                onTap: () => _format(format),
              ),
            if (!_allFormats)
              Tooltip(
                message: 'All match types',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _allFormats = true),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 12, 4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6.5,
                      ),
                      decoration: BoxDecoration(
                        color: flowSurface,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: flowLine),
                      ),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        // As high as the words in the chip beside it.
                        size: MediaQuery.textScalerOf(context).scale(14.4),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      if (_draft.format.index >= MatchFormat.pairCricket.index)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: FlowSmallPrint(
            '*Scored as one innings a side with overs of six balls.',
          ),
        ),
    ],
  );

  /// All in one line as long as the words stay big enough to read.
  Widget _pitches() {
    final chips = [
      for (final pitch in pitchTypes)
        FlowChoiceChip(
          label: pitch.toUpperCase(),
          solid: true,
          small: true,
          selected: _draft.pitchType == pitch,
          onTap: () => setState(
            () => _draft.pitchType = _draft.pitchType == pitch ? '' : pitch,
          ),
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 320
          ? Wrap(spacing: 8, children: chips)
          : FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  for (final (i, chip) in chips.indexed) ...[
                    if (i > 0) const SizedBox(width: 7),
                    chip,
                  ],
                ],
              ),
            ),
    );
  }

  /// Overs, overs for one bowler and the powerplay, beside each other as long
  /// as there is room.
  Widget _length() {
    final overs = FlowUnderlineField(
      key: const Key('overs'),
      label: 'No. of overs*',
      controller: _overs,
      focusNode: widget.oversFocus,
      maxDigits: 3,
      onChanged: _oversTyped,
    );
    final perBowler = FlowUnderlineField(
      key: const Key('overs-per-bowler'),
      label: _draft.overs > mostUsualOvers
          ? 'Overs per bowler*'
          : 'Overs per bowler',
      controller: _perBowler,
      focusNode: widget.perBowlerFocus,
      enabled: _draft.overs > 0,
      maxDigits: 3,
      onChanged: _perBowlerTyped,
    );
    final text = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, box) {
        final three = box.maxWidth / text >= 300;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(flex: 10, child: overs),
                const SizedBox(width: 18),
                Expanded(flex: 11, child: perBowler),
                if (three) ...[
                  const SizedBox(width: 14),
                  // Never wider than its words need, never cut off.
                  _powerPlayPart(),
                ],
              ],
            ),
            if (!three) ...[const SizedBox(height: 16), _powerPlayPart()],
          ],
        );
      },
    );
  }

  /// "Powerplay >", with the chosen overs under it.
  Widget _powerPlayPart() {
    final plays = PowerPlayScreen.inWords(_draft.powerPlays);
    return Semantics(
      button: true,
      child: InkWell(
        key: const Key('powerplay'),
        onTap: _powerPlay,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.only(left: 2, top: 6, bottom: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 104),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Powerplay',
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (plays.isNotEmpty)
                      Text(
                        '($plays)',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: flowTeal,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 20, color: flowMuted),
            ],
          ),
        ),
      ),
    );
  }

  /// The four of them in a row at the bottom; each opens the same page.
  Widget _officialIcons() {
    int count(List<MatchOfficialRole> roles) =>
        [for (final role in roles) ...?_draft.officials[role.code]].length;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, icon, roles) in const [
            ('Umpires', 'umpires', [MatchOfficialRole.umpire]),
            ('Scorers', 'scorers', [MatchOfficialRole.scorer]),
            (
              'Live Streamer',
              'live_streamer',
              [MatchOfficialRole.streamOperator],
            ),
            (
              'Others',
              'others',
              [MatchOfficialRole.referee, MatchOfficialRole.commentator],
            ),
          ])
            Flexible(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: _officials,
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 80,
                    child: Column(
                      children: [
                        Badge(
                          isLabelVisible: count(roles) > 0,
                          label: Text('${count(roles)}'),
                          backgroundColor: AppColors.neon,
                          textColor: AppColors.onNeon,
                          child: FlowIconDisc(
                            icon,
                            size: 50,
                            chosen: count(roles) > 0,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          textScaler: MediaQuery.textScalerOf(context)
                              .clamp(maxScaleFactor: 1.15),
                          style: const TextStyle(fontSize: 12.5, height: 1.25),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
