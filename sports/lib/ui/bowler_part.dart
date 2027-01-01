import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/match_details.dart';
import 'theme.dart';

/// The bowler with their figures, and under them the balls of this over. The
/// stumps beside the name open the three ways to come to the wicket: they
/// slide in from the right over the balls, and out to the left again.
class BowlerPart extends StatefulWidget {
  const BowlerPart({
    super.key,
    required this.bowlerId,
    required this.name,
    required this.figures,
    required this.side,
    required this.onSide,
    required this.ask,
    required this.balls,
    required this.over,
    required this.onBowler,
  });

  final String? bowlerId;
  final String name;
  final String figures;
  final BowlingSide? side;

  /// Null while there is nobody who bowls.
  final ValueChanged<BowlingSide>? onSide;

  /// The three ways come by themselves: nobody said it for this bowler yet.
  final bool ask;

  /// How many balls [over] shows. One more puts the three ways away.
  final int balls;
  final Widget over;
  final VoidCallback onBowler;

  @override
  State<BowlerPart> createState() => _BowlerPartState();
}

class _BowlerPartState extends State<BowlerPart>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this);
  bool _open = false;

  /// The part of the way out in which the choice is only shown.
  double _rest = 0;

  static const _soft = Color(0xB3FFFFFF);

  @override
  void initState() {
    super.initState();
    if (widget.ask && widget.onSide != null) _show();
  }

  @override
  void didUpdateWidget(BowlerPart old) {
    super.didUpdateWidget(old);
    final ask = widget.ask && widget.onSide != null;
    final asked = old.ask && old.onSide != null;
    if (ask && (!asked || old.bowlerId != widget.bowlerId)) {
      _show();
    } else if (_open &&
        (widget.onSide == null ||
            widget.balls > old.balls ||
            (asked && !ask) ||
            old.bowlerId != widget.bowlerId)) {
      _hide();
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _show() {
    if (_open) return;
    _open = true;
    _slide
      ..duration = const Duration(milliseconds: 340)
      ..forward(from: 0);
  }

  void _hide({bool chosen = false}) {
    if (!_open) return;
    _open = false;
    _rest = chosen ? 0.64 : 0;
    _slide
      ..duration = Duration(milliseconds: chosen ? 620 : 230)
      ..forward(from: 0);
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _open ? _hide() : _show());
  }

  void _choose(BowlingSide side) {
    if (!_open) return;
    HapticFeedback.selectionClick();
    setState(() => _hide(chosen: true));
    widget.onSide?.call(side);
  }

  /// Where the three ways are: 1 is right of the page, -1 is left of it.
  double get _place {
    if (MediaQuery.disableAnimationsOf(context)) return _open ? 0 : -1;
    final t = _slide.value;
    if (_open) return 1 - Curves.easeOutCubic.transform(t);
    if (!_slide.isAnimating) return -1;
    return -Curves.easeIn.transform(((t - _rest) / (1 - _rest)).clamp(0, 1));
  }

  @override
  Widget build(BuildContext context) {
    final neon = AppColors.neon;
    return ColoredBox(
      color: const Color(0xCC26292C),
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 10),
        child: Column(
          children: [
            Row(
              children: [
                Flexible(
                  child: InkWell(
                    onTap: widget.onBowler,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.sports_baseball_rounded,
                            size: 17,
                            color: _soft,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.name.isEmpty
                                  ? 'Choose bowler'
                                  : widget.name,
                              key: const Key('bowler'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: widget.side?.label ?? 'Over or round the wicket',
                  child: PressFade(
                    key: const Key('sides'),
                    onTap: widget.onSide == null ? null : _toggle,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 7, 16, 7),
                      child: StumpsIcon(
                        side: widget.side,
                        color: neon,
                        others: Colors.white,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Text(
                    widget.figures,
                    style: const TextStyle(fontSize: 13, color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            AnimatedBuilder(
              animation: _slide,
              builder: (context, _) {
                final place = _place;
                final away = place.abs() >= 1;
                final ways = 46 + MediaQuery.textScalerOf(context).scale(18);
                // On a low page the balls get no more room than they need:
                // the score above them has little already.
                final low = MediaQuery.sizeOf(context).height < 640;
                return SizedBox(
                  height: low
                      ? 40 + (ways - 40) * (1 - place.abs().clamp(0, 1))
                      : ways,
                  child: ClipRect(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            ignoring: !away,
                            child: Opacity(
                              opacity: place.abs().clamp(0, 1),
                              child: widget.over,
                            ),
                          ),
                        ),
                        if (!away)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: ways,
                            child: FractionalTranslation(
                              translation: Offset(place, 0),
                              child: _ways(neon),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _ways(Color neon) => Row(
    children: [
      for (final way in BowlingSide.values)
        Expanded(
          child: Semantics(
            button: true,
            selected: widget.side == way,
            child: PressFade(
              key: Key('side-${way.name}'),
              onTap: () => _choose(way),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: 43,
                    height: 43,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.side == way
                          ? neon
                          : neon.withValues(alpha: 0),
                      border: Border.all(
                        color: widget.side == way
                            ? neon
                            : const Color(0x99FFFFFF),
                      ),
                    ),
                    child: StumpsIcon(
                      side: way,
                      color: widget.side == way
                          ? const Color(0xFF101214)
                          : neon,
                      others: widget.side == way
                          ? const Color(0x80101214)
                          : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          way.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: widget.side == way ? neon : Colors.white,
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
    ],
  );
}

/// Grows pale under the finger.
class PressFade extends StatefulWidget {
  const PressFade({super.key, required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  State<PressFade> createState() => _PressFadeState();
}

class _PressFadeState extends State<PressFade> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onTapDown: widget.onTap == null
        ? null
        : (_) => setState(() => _down = true),
    onTapUp: (_) => setState(() => _down = false),
    onTapCancel: () => setState(() => _down = false),
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 90),
      opacity: _down ? 0.35 : 1,
      child: widget.child,
    ),
  );
}

/// Three stumps with their bails. The one the bowler comes past has [color],
/// and so have all of them while nobody said which.
class StumpsIcon extends StatelessWidget {
  const StumpsIcon({
    super.key,
    required this.color,
    this.others,
    this.side,
    this.size = 23,
  });

  final Color color;
  final Color? others;
  final BowlingSide? side;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size * 0.8, size),
    painter: _StumpsPainter(color, others ?? color, side),
  );
}

class _StumpsPainter extends CustomPainter {
  const _StumpsPainter(this.color, this.others, this.side);

  final Color color;
  final Color others;
  final BowlingSide? side;

  @override
  bool shouldRepaint(_StumpsPainter old) =>
      old.color != color || old.others != others || old.side != side;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a paper of 18 by 23.
    canvas.scale(size.height / 23);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5;
    for (final way in BowlingSide.values) {
      final mine = side == null || side == way;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(1.4 + way.index * 5.8, 4.4, 3.6, 17.6),
          const Radius.circular(1.8),
        ),
        pen..color = mine ? color : others,
      );
    }
    pen
      ..strokeWidth = 1.7
      ..color = side == null ? color : others;
    canvas.drawLine(const Offset(3.4, 1.5), const Offset(7.6, 1.5), pen);
    canvas.drawLine(const Offset(10.4, 1.5), const Offset(14.6, 1.5), pen);
  }
}
