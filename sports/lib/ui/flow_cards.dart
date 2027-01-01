import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// Small line drawings for the round shields of [FlowDiscCards].
enum FlowArt {
  allOut,
  declare,
  penalty,
  newBall,
  oldBall,
  rain,
  hour,
  note,
  other,
}

/// One card of a row to choose from.
typedef FlowDiscCard = ({String value, String label, FlowArt art});

/// Cards beside each other, each with a drawing in a round shield. More cards
/// than fit are a slide to the right away.
class FlowDiscCards extends StatefulWidget {
  const FlowDiscCards({
    super.key,
    required this.cards,
    required this.chosen,
    required this.onChosen,
    this.keyPrefix = 'card-',
  });

  final List<FlowDiscCard> cards;
  final String? chosen;
  final ValueChanged<String> onChosen;

  /// The key of a card is this and its value.
  final String keyPrefix;

  @override
  State<FlowDiscCards> createState() => _FlowDiscCardsState();
}

class _FlowDiscCardsState extends State<FlowDiscCards> {
  static const _width = 112.0;
  static const _disc = 74.0;

  bool _more = true;

  bool _looked(ScrollMetrics metrics) {
    final more = metrics.extentAfter > 4;
    if (more != _more) {
      // The news can come while the page is laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _more = more);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (news) => _looked(news.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (news) => _looked(news.metrics),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, card) in widget.cards.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  _card(card),
                ],
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 9),
      AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: _more ? 1 : 0,
        child: Text(
          'Slide right >',
          textAlign: TextAlign.end,
          style: TextStyle(fontSize: 11.5, color: flowMuted),
        ),
      ),
    ],
  );

  Widget _card(FlowDiscCard card) {
    final on = widget.chosen == card.value;
    final dark = Appearance.palette.isDark;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        key: Key('${widget.keyPrefix}${card.value}'),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onChosen(card.value);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: _width,
          padding: const EdgeInsets.fromLTRB(6, 15, 6, 13),
          decoration: BoxDecoration(
            color: on ? AppColors.neonSoft : flowSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: on ? flowTeal : flowLine,
              width: on ? 1.6 : 1,
            ),
          ),
          child: Column(
            children: [
              Container(
                width: _disc,
                height: _disc,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // Light falls on the middle, the rim lies in the shade.
                  gradient: RadialGradient(
                    stops: const [0.72, 1],
                    colors: dark
                        ? const [Color(0xFF333B43), Color(0xFF20262C)]
                        : const [Colors.white, Color(0xFFDADDE3)],
                  ),
                  border: Border.all(
                    color: on
                        ? flowTeal
                        : dark
                        ? const Color(0xFF47515B)
                        : const Color(0xFFCDD1D8),
                  ),
                ),
                child: FlowArtPicture(
                  card.art,
                  size: 46,
                  ink: on ? flowTeal : flowIconInk,
                ),
              ),
              const SizedBox(height: 12),
              // One height for all, also when a long word is made smaller.
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(19),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    card.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: flowText,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A drawing of [FlowArt] in lines of [ink].
class FlowArtPicture extends StatelessWidget {
  const FlowArtPicture(
    this.art, {
    super.key,
    required this.size,
    required this.ink,
  });

  final FlowArt art;
  final double size;
  final Color ink;

  @override
  Widget build(BuildContext context) => switch (art) {
    FlowArt.rain => Icon(
      Icons.thunderstorm_outlined,
      size: size * 0.8,
      color: ink,
    ),
    FlowArt.newBall || FlowArt.oldBall || FlowArt.hour || FlowArt.note =>
      FlowMatchIcon(
        switch (art) {
          FlowArt.newBall => 'notes/new_ball_change',
          FlowArt.oldBall => 'notes/old_ball_change',
          FlowArt.hour => 'notes/last_hour_start',
          _ => 'notes/other_notes',
        },
        size: size,
        color: ink,
      ),
    FlowArt.other => Icon(
      Icons.more_horiz_rounded,
      size: size * 0.8,
      color: ink,
    ),
    _ => ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _FlowArtPainter(art, ink),
      ),
    ),
  };
}

class _FlowArtPainter extends CustomPainter {
  const _FlowArtPainter(this.art, this.ink);

  final FlowArt art;
  final Color ink;

  @override
  bool shouldRepaint(_FlowArtPainter old) => old.art != art || old.ink != ink;

  Paint _pen([double width = 1.7]) => Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _word(
    Canvas canvas,
    String text,
    Offset middle,
    double size,
    Color color,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppFonts.display,
          fontSize: size,
          height: 1,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    painter.paint(
      canvas,
      middle - Offset(painter.width / 2, painter.height / 2),
    );
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Everything is drawn on a paper of 48 by 48.
    canvas.scale(size.width / 48);
    switch (art) {
      case FlowArt.allOut:
        _umpire(canvas);
      case FlowArt.declare:
        _word(canvas, 'dec', const Offset(24, 24), 21, ink);
      case FlowArt.penalty:
        _cardInHand(canvas);
      case _:
        break;
    }
  }

  /// The umpire lifts a finger: all of them are out.
  void _umpire(Canvas canvas) {
    final pen = _pen();
    _word(canvas, 'ALL', const Offset(21, 5), 7.5, ink);
    // Hat, face, collar and shoulders.
    canvas.drawPath(
      Path()
        ..moveTo(14.5, 18)
        ..lineTo(15.6, 12.6)
        ..quadraticBezierTo(21, 10.6, 26.4, 12.6)
        ..lineTo(27.5, 18)
        ..moveTo(9.5, 18.4)
        ..quadraticBezierTo(21, 21.4, 32.5, 18.4)
        ..moveTo(15.4, 20.4)
        ..lineTo(15.4, 24.5)
        ..cubicTo(15.4, 33, 26.6, 33, 26.6, 24.5)
        ..lineTo(26.6, 20.4)
        ..moveTo(6, 45)
        ..quadraticBezierTo(6.6, 35.6, 16.4, 33.4)
        ..lineTo(21, 38)
        ..lineTo(25.6, 33.4)
        ..quadraticBezierTo(30, 34.4, 32.4, 37),
      pen,
    );
    canvas.drawLine(const Offset(19, 27.4), const Offset(23, 27.4), _pen(1.4));
    for (final x in const [18.6, 23.4]) {
      canvas.drawCircle(Offset(x, 23.4), 0.9, Paint()..color = ink);
    }
    // The arm beside the head, the fist and its finger.
    canvas.drawPath(
      Path()
        ..moveTo(32.4, 37)
        ..lineTo(36.4, 27.6)
        ..moveTo(33, 45)
        ..lineTo(41.6, 28.4),
      pen,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(35, 20.4, 8.4, 7.4),
        const Radius.circular(2.8),
      ),
      pen,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(37.4, 9.4, 3.6, 11),
        const Radius.circular(1.8),
      ),
      pen,
    );
  }

  /// A hand holds up the card.
  void _cardInHand(Canvas canvas) {
    final pen = _pen();
    // The card, as far as the fingers do not hide it.
    canvas.drawPath(
      Path()
        ..moveTo(20.4, 20)
        ..lineTo(20.4, 6)
        ..lineTo(37, 6)
        ..lineTo(37, 28.6)
        ..lineTo(29.6, 28.6),
      pen,
    );
    // The thumb in front of it, the hand, the wrist and the cuff.
    canvas.drawPath(
      Path()
        ..moveTo(17.6, 42)
        ..lineTo(17.6, 37.4)
        ..cubicTo(13.4, 32.4, 11.6, 28.6, 12, 25)
        ..quadraticBezierTo(14.6, 20.6, 20.4, 16.4)
        ..moveTo(23.4, 28.4)
        ..cubicTo(20.6, 27.4, 20.2, 25, 21.6, 22.8)
        ..lineTo(25.4, 17.6)
        ..cubicTo(27, 15.6, 30, 17, 29.4, 19.6)
        ..lineTo(28.2, 24.4)
        ..cubicTo(31.4, 29, 31.2, 33, 29.4, 37.4)
        ..lineTo(29.4, 42)
        ..moveTo(13.6, 42.6)
        ..lineTo(33.4, 42.6),
      pen,
    );
  }
}
