import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/match_details.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// Where a ball was hit, and with which stroke when the match asks for it.
typedef ShotChoice = ({ShotArea? area, String? stroke, bool wheelRuns});

/// The wagon wheel. Null when the sheet was closed: then nothing is scored.
Future<ShotChoice?> chooseShotArea(
  BuildContext context, {
  required bool wheelRuns,
  bool askStroke = false,
  bool leftHanded = false,
}) => showFlowSheet<ShotChoice>(
  context,
  builder: (_) => ShotAreaSheet(
    wheelRuns: wheelRuns,
    askStroke: askStroke,
    leftHanded: leftHanded,
  ),
);

class ShotAreaSheet extends StatefulWidget {
  const ShotAreaSheet({
    super.key,
    required this.wheelRuns,
    this.askStroke = false,
    this.leftHanded = false,
  });

  final bool wheelRuns;
  final bool askStroke;

  /// The leg side of a left-hander is on the other side of the field.
  final bool leftHanded;

  @override
  State<ShotAreaSheet> createState() => _ShotAreaSheetState();
}

class _ShotAreaSheetState extends State<ShotAreaSheet> {
  static const _strokes = [
    'Drive',
    'Cover drive',
    'Cut',
    'Pull',
    'Hook',
    'Flick',
    'Sweep',
    'Reverse sweep',
    'Glance',
    'Loft',
    'Scoop',
    'Defence',
    'Edge',
  ];

  late bool _wheelRuns = widget.wheelRuns;
  String? _stroke;

  void _choose(ShotArea? area) {
    // "Skip" while the ball still runs: the sheet has its answer already.
    if (ModalRoute.isCurrentOf(context) == false) return;
    Navigator.pop<ShotChoice>(context, (
      area: area,
      stroke: _stroke,
      wheelRuns: _wheelRuns,
    ));
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FlowSheetTitle(
          'Select Shot Area',
          trailing: TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _choose(null),
            child: const Text('Skip'),
          ),
        ),
        if (widget.askStroke)
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _strokes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => FlowChoiceChip(
                label: _strokes[i],
                selected: _stroke == _strokes[i],
                onTap: () => setState(
                  () => _stroke = _stroke == _strokes[i] ? null : _strokes[i],
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: WagonWheel(leftHanded: widget.leftHanded, onChosen: _choose),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Show Wagon Wheel for 1s, 2s and 3s',
                  style: TextStyle(fontSize: 13.5),
                ),
              ),
              Switch(
                value: _wheelRuns,
                onChanged: (on) => setState(() => _wheelRuns = on),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The ground with its eight areas, seen from above with the bowler at the
/// bottom. A tap answers the area.
class WagonWheel extends StatefulWidget {
  const WagonWheel({super.key, required this.onChosen, this.leftHanded = false});

  final ValueChanged<ShotArea> onChosen;
  final bool leftHanded;

  /// The areas clockwise, beginning behind the batter on the right.
  static const around = [
    ShotArea.deepFineLeg,
    ShotArea.deepSquareLeg,
    ShotArea.deepMidWicket,
    ShotArea.longOn,
    ShotArea.longOff,
    ShotArea.deepCover,
    ShotArea.deepPoint,
    ShotArea.thirdMan,
  ];

  /// The area at [at] of a wheel with [side], or null outside the field.
  static ShotArea? areaAt(Offset at, double side, {bool leftHanded = false}) {
    var from = at - Offset(side / 2, side / 2);
    if (from.distance > side / 2) return null;
    if (leftHanded) from = Offset(-from.dx, from.dy);
    // Clockwise from the top.
    final angle = (math.atan2(from.dx, -from.dy) + math.pi * 2) % (math.pi * 2);
    return around[(angle / (math.pi / 4)).floor() % 8];
  }

  @override
  State<WagonWheel> createState() => _WagonWheelState();
}

class _WagonWheelState extends State<WagonWheel>
    with SingleTickerProviderStateMixin {
  ShotArea? _pressed;

  /// Where the finger was: the ball runs there before the area is answered.
  Offset? _to;
  late final _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  Future<void> _hit(ShotArea area, Offset to) async {
    if (_to != null) return;
    setState(() {
      _pressed = area;
      _to = to;
    });
    if (!MediaQuery.disableAnimationsOf(context)) await _run.forward();
    if (mounted) widget.onChosen(area);
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: LayoutBuilder(
      builder: (context, box) {
        final side = box.maxWidth;
        ShotArea? at(Offset point) =>
            WagonWheel.areaAt(point, side, leftHanded: widget.leftHanded);
        return GestureDetector(
          key: const Key('wagon-wheel'),
          onTapDown: (tap) {
            if (_to == null) {
              setState(() => _pressed = at(tap.localPosition));
            }
          },
          onTapCancel: () {
            if (_to == null) setState(() => _pressed = null);
          },
          onTapUp: (tap) {
            final area = at(tap.localPosition);
            if (area != null) _hit(area, tap.localPosition);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _FieldPainter(
                  leftHanded: widget.leftHanded,
                  pressed: _pressed,
                ),
              ),
              if (_to != null)
                CustomPaint(painter: _ShotPainter(_to!, _run)),
              Align(
                alignment: const Alignment(0, 0.02),
                child: Transform.flip(
                  flipX: widget.leftHanded,
                  child: FlowMatchIcon(
                    'toss_bat',
                    size: side * 0.085,
                    color: const Color(0xFF1B1B1B),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The line the ball takes from the batter.
class _ShotPainter extends CustomPainter {
  _ShotPainter(this.to, this.run) : super(repaint: run);

  final Offset to;
  final Animation<double> run;

  @override
  bool shouldRepaint(_ShotPainter old) => old.to != to;

  @override
  void paint(Canvas canvas, Size size) {
    final from = size.center(Offset.zero);
    final ball = Offset.lerp(
      from,
      to,
      Curves.easeOut.transform((run.value * 1.4).clamp(0, 1)),
    )!;
    canvas.drawLine(
      from,
      ball,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(ball, 5, Paint()..color = const Color(0xFFE5383B));
  }
}

class _FieldPainter extends CustomPainter {
  const _FieldPainter({required this.leftHanded, this.pressed});

  final bool leftHanded;
  final ShotArea? pressed;

  @override
  bool shouldRepaint(_FieldPainter old) =>
      old.leftHanded != leftHanded || old.pressed != pressed;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final center = Offset(r, r);
    Paint line(double width, [double opacity = 0.75]) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = Colors.white.withValues(alpha: opacity);

    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF3E9A45), Color(0xFF2C7E38)],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    // Mown stripes.
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: r)),
    );
    for (var i = 0; i < 12; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(0, size.height / 12 * i, size.width, size.height / 12),
        Paint()..color = Colors.white.withValues(alpha: 0.045),
      );
    }
    if (pressed != null) {
      var at = WagonWheel.around.indexOf(pressed!);
      if (leftHanded) at = 7 - at;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -math.pi / 2 + at * math.pi / 4,
        math.pi / 4,
        true,
        Paint()..color = Colors.black.withValues(alpha: 0.34),
      );
    }
    canvas.restore();
    // The rope and the thirty-yard circle.
    canvas.drawCircle(center, r - 1.5, line(3, 0.95)..color = const Color(0xFFFFB020));
    canvas.drawCircle(center, r * 0.9, line(1.4));
    canvas.drawCircle(center, r * 0.34, line(1.2, 0.6));
    for (var i = 0; i < 8; i++) {
      final along = Offset.fromDirection(-math.pi / 2 + i * math.pi / 4);
      canvas.drawLine(
        center + along * r * 0.34,
        center + along * r * 0.9,
        line(1, 0.55),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: r * 0.17,
          height: r * 0.42,
        ),
        Radius.circular(r * 0.015),
      ),
      Paint()..color = const Color(0xFFE1C48F),
    );

    for (final (i, area) in WagonWheel.around.indexed) {
      final angle = -math.pi / 2 + (i + 0.5) * math.pi / 4;
      var along = Offset.fromDirection(angle);
      if (leftHanded) along = Offset(-along.dx, along.dy);
      canvas.drawCircle(
        center + along * r * 0.81,
        r * 0.022,
        Paint()..color = const Color(0xFFFFB020),
      );
      _words(canvas, area.label, center + along * r * 0.61, r * 0.088, r * 0.42);
    }
    final off = leftHanded ? 1.0 : -1.0;
    _words(canvas, 'Off', center + Offset(off * r * 0.21, -r * 0.05), r * 0.085, r);
    _words(canvas, 'Leg', center + Offset(-off * r * 0.21, -r * 0.05), r * 0.085, r);
  }

  void _words(Canvas canvas, String text, Offset at, double size, double width) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontSize: size,
          height: 1.1,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 3,
    )..layout(maxWidth: width);
    painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
    painter.dispose();
  }
}
