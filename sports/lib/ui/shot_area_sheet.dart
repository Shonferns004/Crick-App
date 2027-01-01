import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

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
  int? runs,
  bool askStroke = false,
  bool leftHanded = false,
}) => showFlowSheet<ShotChoice>(
  context,
  builder: (_) => ShotAreaSheet(
    wheelRuns: wheelRuns,
    runs: runs,
    askStroke: askStroke,
    leftHanded: leftHanded,
  ),
);

class ShotAreaSheet extends StatefulWidget {
  const ShotAreaSheet({
    super.key,
    required this.wheelRuns,
    this.runs,
    this.askStroke = false,
    this.leftHanded = false,
  });

  final bool wheelRuns;

  /// What the ball brought; null for a wicket.
  final int? runs;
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
            child: WagonWheel(
              runs: widget.runs,
              leftHanded: widget.leftHanded,
              onChosen: _choose,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Flexible(
                child: Text(
                  'Show Wagon Wheel for 1s, 2s and 3s',
                  style: TextStyle(fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 8),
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
/// bottom. While the finger is down a line runs from the batter to the rope
/// and turns with it, like a hand of a radar. Letting go answers the area.
class WagonWheel extends StatefulWidget {
  const WagonWheel({
    super.key,
    required this.onChosen,
    this.runs,
    this.leftHanded = false,
  });

  final ValueChanged<ShotArea> onChosen;

  /// Gives the line its colour; null for a wicket.
  final int? runs;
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

  /// The area in the direction [angle], clockwise from the top.
  static ShotArea areaAt(double angle, {bool leftHanded = false}) {
    final at = (angle / (math.pi / 4)).floor() % 8;
    return around[leftHanded ? 7 - at : at];
  }

  @override
  State<WagonWheel> createState() => _WagonWheelState();
}

class _WagonWheelState extends State<WagonWheel>
    with SingleTickerProviderStateMixin {
  /// The finger that turns the line; a second one is ignored.
  int? _finger;

  /// Where the line points, clockwise from the top.
  double? _angle;
  ShotArea? _chosen;

  /// The chosen area turns dark and its name grows, then it stays for a
  /// moment so that the scorer sees what was chosen.
  late final _show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void dispose() {
    _show.dispose();
    super.dispose();
  }

  ShotArea? get _area => _angle == null
      ? null
      : WagonWheel.areaAt(_angle!, leftHanded: widget.leftHanded);

  void _point(Offset at, double side) {
    final from = at - Offset(side / 2, side / 2);
    final before = _area;
    setState(() {
      // On the batter there is no direction: letting go there chooses nothing.
      _angle = from.distance < side * 0.035
          ? null
          : (math.atan2(from.dx, -from.dy) + math.pi * 2) % (math.pi * 2);
    });
    if (_area != null && _area != before) HapticFeedback.selectionClick();
  }

  Future<void> _choose(ShotArea area) async {
    if (_chosen != null) return;
    setState(() {
      _finger = null;
      _chosen = area;
    });
    await _show.forward();
    if (mounted) widget.onChosen(area);
  }

  /// For a screen reader, which chooses by name and not by direction.
  void _chooseNamed(ShotArea area) {
    final at = WagonWheel.around.indexOf(area);
    _angle = ((widget.leftHanded ? 7 - at : at) + 0.5) * math.pi / 4;
    _choose(area);
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: LayoutBuilder(
      builder: (context, box) {
        final side = box.maxWidth;
        return RawGestureDetector(
          // Otherwise the sheet would move with the finger.
          gestures: {
            EagerGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new,
                  (_) {},
                ),
          },
          child: Listener(
            key: const Key('wagon-wheel'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (finger) {
              final at = finger.localPosition;
              if (_finger != null || _chosen != null) return;
              if ((at - Offset(side / 2, side / 2)).distance > side / 2) return;
              _finger = finger.pointer;
              _point(at, side);
            },
            onPointerMove: (finger) {
              if (finger.pointer == _finger) _point(finger.localPosition, side);
            },
            onPointerUp: (finger) {
              if (finger.pointer != _finger) return;
              final area = _area;
              if (area != null) {
                _choose(area);
              } else {
                _finger = null;
              }
            },
            onPointerCancel: (finger) {
              if (finger.pointer != _finger) return;
              setState(() => _finger = _angle = null);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _GroundPainter(
                      leftHanded: widget.leftHanded,
                      chosen: _chosen,
                      onChosen: _chooseNamed,
                    ),
                  ),
                ),
                CustomPaint(
                  painter: _ShotPainter(
                    angle: _angle,
                    chosen: _chosen,
                    leftHanded: widget.leftHanded,
                    color: switch (widget.runs) {
                      4 => const Color(0xFFB238AD),
                      6 => const Color(0xFFE0281E),
                      _ => Colors.white,
                    },
                    show: _show,
                  ),
                ),
                Center(
                  child: Transform.flip(
                    flipX: widget.leftHanded,
                    child: FlowMatchIcon(
                      'toss_bat',
                      size: side * 0.08,
                      color: const Color(0xFF1B1B1B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// How far from the middle the white rope lies; the line ends on it.
const _rope = 0.88;

/// An area of the ground: its fielder and its name, as parts of the radius
/// from the middle. The name stands at the inner side of the fielder.
typedef _Spot = ({Offset fielder, Offset name, TextAlign align});

const _spots = <ShotArea, _Spot>{
  ShotArea.thirdMan: (
    fielder: Offset(-0.26, -0.71),
    name: Offset(-0.26, -0.59),
    align: TextAlign.center,
  ),
  ShotArea.deepFineLeg: (
    fielder: Offset(0.26, -0.73),
    name: Offset(0.26, -0.59),
    align: TextAlign.center,
  ),
  ShotArea.deepSquareLeg: (
    fielder: Offset(0.71, -0.2),
    name: Offset(0.64, -0.2),
    align: TextAlign.right,
  ),
  ShotArea.deepMidWicket: (
    fielder: Offset(0.71, 0.24),
    name: Offset(0.64, 0.24),
    align: TextAlign.right,
  ),
  ShotArea.longOn: (
    fielder: Offset(0.26, 0.75),
    name: Offset(0.26, 0.63),
    align: TextAlign.center,
  ),
  ShotArea.longOff: (
    fielder: Offset(-0.26, 0.75),
    name: Offset(-0.26, 0.63),
    align: TextAlign.center,
  ),
  ShotArea.deepCover: (
    fielder: Offset(-0.71, 0.24),
    name: Offset(-0.64, 0.24),
    align: TextAlign.left,
  ),
  ShotArea.deepPoint: (
    fielder: Offset(-0.71, -0.2),
    name: Offset(-0.64, -0.2),
    align: TextAlign.left,
  ),
};

/// Writes [text] beside [at]: to its left, to its right or over it.
void _write(
  Canvas canvas,
  String text,
  Offset at, {
  required double size,
  required double opacity,
  TextAlign align = TextAlign.center,
}) {
  final words = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: AppFonts.body,
        fontSize: size,
        height: 1.16,
        fontWeight: FontWeight.w600,
        color: Colors.white.withValues(alpha: opacity),
      ),
    ),
    textAlign: align,
    textDirection: TextDirection.ltr,
  )..layout();
  final left = switch (align) {
    TextAlign.left => 0.0,
    TextAlign.right => words.width,
    _ => words.width / 2,
  };
  words.paint(canvas, at - Offset(left, words.height / 2));
  words.dispose();
}

/// The name of [area] as it stands on the ground: "Deep mid wicket" takes
/// three lines.
void _writeArea(
  Canvas canvas,
  ShotArea area,
  double r, {
  required bool leftHanded,
  double grown = 1,
  double opacity = 0.8,
}) {
  final spot = _spots[area]!;
  final side = leftHanded ? -1.0 : 1.0;
  _write(
    canvas,
    switch (area) {
      ShotArea.thirdMan || ShotArea.longOn || ShotArea.longOff => area.label,
      ShotArea.deepFineLeg => 'Deep\nfine leg',
      _ => area.label.replaceAll(' ', '\n'),
    },
    Offset(r + spot.name.dx * side * r, r + spot.name.dy * r),
    size: r * 0.078 * grown,
    opacity: opacity,
    align: leftHanded && spot.align != TextAlign.center
        ? (spot.align == TextAlign.left ? TextAlign.right : TextAlign.left)
        : spot.align,
  );
}

class _GroundPainter extends CustomPainter {
  const _GroundPainter({
    required this.leftHanded,
    required this.chosen,
    required this.onChosen,
  });

  final bool leftHanded;

  /// Its name is painted larger by [_ShotPainter].
  final ShotArea? chosen;
  final ValueChanged<ShotArea> onChosen;

  @override
  bool shouldRepaint(_GroundPainter old) =>
      old.leftHanded != leftHanded || old.chosen != chosen;

  @override
  bool shouldRebuildSemantics(_GroundPainter old) =>
      old.leftHanded != leftHanded;

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final r = size.width / 2;
    return [
      for (final MapEntry(key: area, value: spot) in _spots.entries)
        CustomPainterSemantics(
          rect: Rect.fromCircle(
            center: Offset(
              r + (leftHanded ? -1 : 1) * spot.fielder.dx * r * 0.85,
              r + spot.fielder.dy * r * 0.85,
            ),
            radius: r * 0.2,
          ),
          properties: SemanticsProperties(
            label: area.label,
            button: true,
            textDirection: TextDirection.ltr,
            onTap: () => onChosen(area),
          ),
        ),
    ];
  };

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final center = Offset(r, r);
    Paint line(double width, double opacity) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * width
      ..color = Colors.white.withValues(alpha: opacity);

    canvas.drawCircle(center, r, Paint()..color = const Color(0xFF5B9A26));
    canvas.drawCircle(
      center,
      r * 0.992,
      line(0.016, 1)..color = const Color(0xFFF07D0C),
    );
    canvas.drawRect(
      Rect.fromLTRB(r * 0.905, r * 0.9, r * 1.095, r * 1.27),
      Paint()..color = const Color(0xFFDDBC7E),
    );
    for (var i = 0; i < 8; i++) {
      canvas.drawLine(
        center,
        center + Offset.fromDirection(i * math.pi / 4, r * _rope),
        line(0.007, 0.5),
      );
    }
    canvas.drawCircle(center, r * _rope, line(0.013, 1));
    canvas.drawOval(
      Rect.fromCenter(center: center, width: r * 0.72, height: r * 0.9),
      line(0.008, 0.95),
    );

    // The keeper behind the batter, and a fielder in each area.
    canvas.drawCircle(
      center - Offset(0, r * 0.215),
      r * 0.033,
      Paint()..color = const Color(0xFFFDB913),
    );
    final fielder = Paint()..color = const Color(0xB3F59E0B);
    for (final MapEntry(key: area, value: spot) in _spots.entries) {
      canvas.drawCircle(
        center + Offset((leftHanded ? -1 : 1) * spot.fielder.dx, spot.fielder.dy) * r,
        r * 0.032,
        fielder,
      );
      if (area != chosen) _writeArea(canvas, area, r, leftHanded: leftHanded);
    }
    final off = leftHanded ? 1.0 : -1.0;
    for (final (word, x) in [('Off', off), ('Leg', -off)]) {
      _write(
        canvas,
        word,
        center + Offset(x * r * 0.205, -r * 0.062),
        size: r * 0.078,
        opacity: 0.95,
      );
    }
  }
}

/// The line of the ball, and the area it was let go in.
class _ShotPainter extends CustomPainter {
  _ShotPainter({
    required this.angle,
    required this.chosen,
    required this.leftHanded,
    required this.color,
    required this.show,
  }) : super(repaint: show);

  final double? angle;
  final ShotArea? chosen;
  final bool leftHanded;
  final Color color;
  final Animation<double> show;

  static const _grow = Interval(0, 0.35, curve: Curves.easeOut);

  @override
  bool shouldRepaint(_ShotPainter old) =>
      old.angle != angle || old.chosen != chosen || old.color != color;

  @override
  void paint(Canvas canvas, Size size) {
    final angle = this.angle;
    if (angle == null) return;
    final r = size.width / 2;
    final center = Offset(r, r);
    final grown = _grow.transform(show.value);
    if (chosen != null) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -math.pi / 2 + (angle / (math.pi / 4)).floor() * math.pi / 4,
        math.pi / 4,
        true,
        Paint()..color = Colors.black.withValues(alpha: 0.45 * grown),
      );
    }
    canvas.drawLine(
      center,
      center + Offset.fromDirection(angle - math.pi / 2, r * _rope),
      Paint()
        ..color = color
        ..strokeWidth = r * 0.019
        ..strokeCap = StrokeCap.round,
    );
    if (chosen != null) {
      _writeArea(
        canvas,
        chosen!,
        r,
        leftHanded: leftHanded,
        grown: 1 + 0.35 * grown,
        opacity: 0.8 + 0.2 * grown,
      );
    }
  }
}
