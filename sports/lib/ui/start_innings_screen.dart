import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/squad_photos.dart';
import 'flow_widgets.dart';
import 'player_picker_screen.dart';
import 'start_match_shared.dart';
import 'support_sheet.dart';
import 'toss_screen.dart';

/// Who bats and who bowls first. Shown before the first ball of each innings.
class StartInningsScreen extends StatefulWidget {
  const StartInningsScreen({
    super.key,
    required this.batting,
    required this.bowling,
    required this.battingOrder,
    required this.bowlingOptions,
    required this.nameOf,
    required this.onStart,
    required this.onRules,
    required this.onLeave,
    required this.onAddPlayers,
    this.target,
    this.striker,
    this.nonStriker,
    this.bowler,
  });

  final Team batting;
  final Team bowling;
  final List<String> Function() battingOrder;
  final List<String> Function() bowlingOptions;
  final String Function(String? id) nameOf;
  final void Function(String striker, String nonStriker, String bowler) onStart;
  final VoidCallback onRules;
  final VoidCallback onLeave;
  final Future<void> Function(Team team) onAddPlayers;

  /// Runs to win, before the chase.
  final int? target;
  final String? striker;
  final String? nonStriker;
  final String? bowler;

  @override
  State<StartInningsScreen> createState() => _StartInningsScreenState();
}

class _StartInningsScreenState extends State<StartInningsScreen> {
  late String? _striker = widget.striker;
  late String? _nonStriker = widget.nonStriker;
  late String? _bowler = widget.bowler;

  @override
  void initState() {
    super.initState();
    unawaited(SquadPhotos.instance.load(widget.batting.id));
    unawaited(SquadPhotos.instance.load(widget.bowling.id));
  }

  Future<void> _leave() async {
    if (await askToLeaveMatch(context) && mounted) widget.onLeave();
  }

  Future<void> _pick(
    String role,
    Team team,
    List<String> Function() squad,
    String? current,
    String? taken,
    ValueChanged<String> onChosen,
  ) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: 'Select $role for ${team.name}',
          selected: current,
          load: () => [
            for (final id in squad())
              if (id != taken) PickablePlayer(id, widget.nameOf(id)),
          ],
          onAdd: () => widget.onAddPlayers(team),
        ),
      ),
    );
    if (id != null && mounted) setState(() => onChosen(id));
  }

  void _start() {
    final missing = _striker == null
        ? 'Select the striker'
        : _nonStriker == null
        ? 'Select the non-striker'
        : _bowler == null
        ? 'Select the bowler'
        : null;
    if (missing != null) {
      flowWarn(context, missing);
      return;
    }
    widget.onStart(_striker!, _nonStriker!, _bowler!);
  }

  Widget _heading(String art, String text) => Row(
    children: [
      Container(
        width: 30,
        height: 30,
        padding: const EdgeInsets.all(3.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: FlowDrawing.paper,
        ),
        child: FlowDrawing.ink(art, 23),
      ),
      const SizedBox(width: 9),
      Expanded(child: FlowSectionTitle(text)),
    ],
  );

  /// Names of two lines need equally high cards.
  bool _long(List<String?> ids) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return [
      'Select non-striker',
      for (final id in ids)
        if (id != null) widget.nameOf(id),
    ].any((name) => name.length * 7.4 * scale > _width - 12);
  }

  /// Two beside each other, also on a small phone.
  double get _width =>
      math.min(140, (MediaQuery.sizeOf(context).width - 56) / 2);

  Widget _card(String key, String empty, String art, String? id, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: FlowPickCard(
          key: Key(key),
          width: _width,
          twoLines: _long([_striker, _nonStriker]),
          label: id == null ? empty : widget.nameOf(id),
          picture: id == null
              ? FlowDrawing(art)
              : FlowPlayerPicture(id: id, name: widget.nameOf(id)),
          onTap: onTap,
        ),
      );

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_leave());
      },
      child: Builder(
        builder: (context) => Scaffold(
          appBar: FlowAppBar(
            title: 'Start innings',
            onBack: _leave,
            actions: [
              FlowCircleButton(
                icon: Icons.photo_camera_outlined,
                tooltip: 'Share a photo of the match',
                onTap: () => shareMatchPhoto(
                  context,
                  '${widget.batting.name} vs ${widget.bowling.name} is about to '
                  'begin. Scored live with ActiScore.',
                ),
              ),
              const SizedBox(width: 8),
              FlowCircleButton(
                icon: Icons.help_outline_rounded,
                tooltip: 'Need help?',
                onTap: () => showSupportContact(context),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (widget.target != null) ...[
                FlowNotice(
                  icon: Icons.flag_outlined,
                  text:
                      '${widget.batting.name} need ${widget.target} runs to win.',
                ),
                const SizedBox(height: 18),
              ],
              _heading('batsman', 'Batting - ${widget.batting.name}'),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _card(
                    'pick-striker',
                    'Select striker',
                    'select_striker',
                    _striker,
                    () => _pick(
                      'Striker',
                      widget.batting,
                      widget.battingOrder,
                      _striker,
                      _nonStriker,
                      (id) => _striker = id,
                    ),
                  ),
                  _card(
                    'pick-non-striker',
                    'Select non-striker',
                    'select_non_striker',
                    _nonStriker,
                    () => _pick(
                      'Non Striker',
                      widget.batting,
                      widget.battingOrder,
                      _nonStriker,
                      _striker,
                      (id) => _nonStriker = id,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              _heading('bowling', 'Bowling - ${widget.bowling.name}'),
              const SizedBox(height: 12),
              Row(
                children: [
                  _card(
                    'pick-bowler',
                    'Select bowler',
                    'select_bowler',
                    _bowler,
                    () => _pick(
                      'Bowler',
                      widget.bowling,
                      widget.bowlingOptions,
                      _bowler,
                      null,
                      (id) => _bowler = id,
                    ),
                  ),
                ],
              ),
            ],
          ),
          bottomNavigationBar: FlowSplitBar(
            quiet: 'Match rules',
            onQuiet: widget.onRules,
            label: 'Start scoring',
            onPressed: _start,
          ),
        ),
      ),
    ),
  );
}
