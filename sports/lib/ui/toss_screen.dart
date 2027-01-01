import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/models.dart';
import 'flow_widgets.dart';
import 'share_sheet.dart';
import 'start_match_shared.dart';
import 'support_sheet.dart';
import 'toss_coin.dart';

/// Asks before somebody leaves a match that has not begun.
Future<bool> askToLeaveMatch(BuildContext context) =>
    flowAsk(context, title: 'Leave match?', text: 'Want to leave match?');

/// Takes a photo with the camera and opens the share sheet of the phone.
Future<void> shareMatchPhoto(BuildContext context, String text) async {
  final overlay = Navigator.of(context, rootNavigator: true).overlay!;
  try {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (photo == null) return;
    await shareWithPhone(
      text,
      image: await photo.readAsBytes(),
      imageName: 'actiscore-match.jpg',
    );
  } catch (_) {
    flowToastOn(overlay, 'The camera could not be opened.', good: false);
  }
}

/// The toss: a coin to flip, who won it, and what they chose.
class TossScreen extends StatefulWidget {
  const TossScreen({
    super.key,
    required this.teamA,
    required this.teamB,
    required this.onPlay,
    required this.onLeave,
    this.random,
  });

  final Team teamA;
  final Team teamB;
  final Future<void> Function(String winnerId, TossDecision decision) onPlay;
  final VoidCallback onLeave;

  /// Tests decide how the coin lands.
  final math.Random? random;

  @override
  State<TossScreen> createState() => _TossScreenState();
}

class _TossScreenState extends State<TossScreen> {
  CoinSide? _side;
  bool _flying = false;
  String? _winnerId;
  TossDecision? _decision;
  bool _busy = false;

  Future<void> _leave() async {
    if (_busy) return;
    if (await askToLeaveMatch(context) && mounted) widget.onLeave();
  }

  /// The team comes first, then what it chose.
  void _elect(TossDecision decision) {
    if (_winnerId == null) {
      unawaited(flowTell(context, 'Select the team that won the toss'));
      return;
    }
    setState(() => _decision = decision);
  }

  Future<void> _play() async {
    final winner = _winnerId;
    final decision = _decision;
    if (winner == null) {
      return flowTell(context, 'Select the team that won the toss');
    }
    if (decision == null) {
      return flowTell(context, 'Select what the winner of the toss elected to');
    }
    setState(() => _busy = true);
    await widget.onPlay(winner, decision);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final teams = [widget.teamA, widget.teamB];
    return FlowTheme(
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_leave());
        },
        child: Builder(
          builder: (context) => Scaffold(
            appBar: FlowAppBar(
              title: 'Toss',
              onBack: _leave,
              actions: [
                FlowCircleButton(
                  icon: Icons.photo_camera_outlined,
                  tooltip: 'Share a photo of the toss',
                  onTap: () => shareMatchPhoto(
                    context,
                    'Toss time: ${widget.teamA.name} vs ${widget.teamB.name}. '
                    'Scored live with ActiScore.',
                  ),
                ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              children: [
                // The words go while the coin is in the air, the space stays.
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 120),
                  opacity: _flying ? 0 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _side?.label ?? 'Tap to flip the coin',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _side == null ? '' : 'Tap on coin to try again',
                        style: TextStyle(fontSize: 12, color: flowMuted),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 30, bottom: 10),
                  child: Center(
                    child: TossCoin(
                      random: widget.random,
                      onFlip: () => setState(() => _flying = true),
                      onLanded: (side) => setState(() {
                        _side = side;
                        _flying = false;
                      }),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const FlowSectionTitle('Who won the toss?'),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final team in teams)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: FlowPickCard(
                          key: Key('toss-${team.id}'),
                          label: team.name,
                          twoLines: teams.any((team) => team.name.length > 13),
                          picture: FlowTeamPicture(team),
                          selected: _winnerId == team.id,
                          onTap: _busy
                              ? null
                              : () => setState(() => _winnerId = team.id),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                const FlowSectionTitle('Winner of the toss elected to?'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (decision, label, art) in const [
                      (TossDecision.bat, 'Bat', 'toss_bat'),
                      (TossDecision.bowl, 'Bowl', 'toss_bowl'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: FlowPickCard(
                          key: Key('toss-${decision.name}'),
                          label: label,
                          picture: ColoredBox(
                            color: const Color(0xFFD63B36),
                            child: Padding(
                              padding: const EdgeInsets.all(13),
                              child: FlowMatchIcon(art, size: 94),
                            ),
                          ),
                          selected: _decision == decision,
                          onTap: _busy ? null : () => _elect(decision),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            bottomNavigationBar: FlowSplitBar(
              quiet: 'Need help?',
              onQuiet: () => showSupportContact(context),
              label: "Let's play",
              loading: _busy,
              onPressed: _play,
            ),
          ),
        ),
      ),
    );
  }
}
