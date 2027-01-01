import 'dart:math' as math;

import 'package:flutter/material.dart';

/// What a cartoon cricketer wears on the head.
enum _Head { helmet, cap, sunHat, patka, band, none }

enum _Hair { short, side, curls, plait, tail, bun, long, bob, scarf }

enum _Beard { none, stubble, moustache, full }

class _Look {
  const _Look({
    required this.label,
    required this.back,
    required this.skin,
    required this.hair,
    required this.shirt,
    required this.trim,
    required this.style,
    this.head = _Head.none,
    this.gear = const Color(0xFF1B3F8F),
    this.beard = _Beard.none,
    this.female = false,
    this.zinc = false,
  });

  final String label;

  /// Behind the person; the rays are a little lighter.
  final Color back;
  final Color skin;
  final Color hair;
  final Color shirt;
  final Color trim;
  final _Hair style;
  final _Head head;
  final Color gear;
  final _Beard beard;
  final bool female;
  final bool zinc;
}

const _hairBlack = Color(0xFF221A1A);
const _hairBrown = Color(0xFF4A2C1E);

const _looks = <String, _Look>{
  'male-1': _Look(
    label: 'Opener',
    back: Color(0xFF2F7BEA),
    skin: Color(0xFFD99A6C),
    hair: _hairBlack,
    shirt: Color(0xFF1746A2),
    trim: Color(0xFFFF9F1C),
    style: _Hair.short,
    head: _Head.helmet,
    gear: Color(0xFF17398A),
    beard: _Beard.stubble,
  ),
  'male-2': _Look(
    label: 'All-rounder',
    back: Color(0xFFF4B22B),
    skin: Color(0xFFB87446),
    hair: _hairBlack,
    shirt: Color(0xFF0E7C4A),
    trim: Color(0xFFFFD23F),
    style: _Hair.short,
    head: _Head.cap,
    gear: Color(0xFF0B6239),
    beard: _Beard.full,
  ),
  'male-3': _Look(
    label: 'Finisher',
    back: Color(0xFF21A7A0),
    skin: Color(0xFFE0A679),
    hair: _hairBlack,
    shirt: Color(0xFF2B2F6B),
    trim: Color(0xFFFF7A2F),
    style: _Hair.short,
    head: _Head.patka,
    gear: Color(0xFFFF7A2F),
    beard: _Beard.full,
  ),
  'male-4': _Look(
    label: 'Fast bowler',
    back: Color(0xFFE5484D),
    skin: Color(0xFFEDB68C),
    hair: _hairBrown,
    shirt: Color(0xFFFFFFFF),
    trim: Color(0xFFC21F2C),
    style: _Hair.side,
    beard: _Beard.moustache,
  ),
  'male-5': _Look(
    label: 'Test star',
    back: Color(0xFF55A630),
    skin: Color(0xFF7A4A2D),
    hair: _hairBlack,
    shirt: Color(0xFFF7F4EA),
    trim: Color(0xFF1E5B34),
    style: _Hair.short,
    head: _Head.sunHat,
    gear: Color(0xFFFBF7EA),
    zinc: true,
  ),
  'male-6': _Look(
    label: 'Young gun',
    back: Color(0xFF8B5CF6),
    skin: Color(0xFFC98A5B),
    hair: _hairBlack,
    shirt: Color(0xFF3B1D7A),
    trim: Color(0xFFC8F92E),
    style: _Hair.curls,
    head: _Head.band,
    gear: Color(0xFFC8F92E),
  ),
  'female-1': _Look(
    label: 'Opener',
    back: Color(0xFF3BA5F2),
    skin: Color(0xFFD99A6C),
    hair: _hairBlack,
    shirt: Color(0xFF1746A2),
    trim: Color(0xFFFF9F1C),
    style: _Hair.plait,
    head: _Head.helmet,
    gear: Color(0xFF17398A),
    female: true,
  ),
  'female-2': _Look(
    label: 'Captain',
    back: Color(0xFFF06292),
    skin: Color(0xFFEDB68C),
    hair: _hairBrown,
    shirt: Color(0xFF9C1F58),
    trim: Color(0xFFFFD23F),
    style: _Hair.tail,
    head: _Head.cap,
    gear: Color(0xFF7D1546),
    female: true,
  ),
  'female-3': _Look(
    label: 'Spinner',
    back: Color(0xFF14B8A6),
    skin: Color(0xFFB87446),
    hair: _hairBlack,
    shirt: Color(0xFF0B4F4A),
    trim: Color(0xFFFFFFFF),
    style: _Hair.bun,
    head: _Head.band,
    gear: Color(0xFFFFFFFF),
    female: true,
  ),
  'female-4': _Look(
    label: 'All-rounder',
    back: Color(0xFFFF8A3D),
    skin: Color(0xFFE0A679),
    hair: _hairBrown,
    shirt: Color(0xFFFFC93C),
    trim: Color(0xFF1746A2),
    style: _Hair.long,
    female: true,
  ),
  'female-5': _Look(
    label: 'Fast bowler',
    back: Color(0xFF7CB342),
    skin: Color(0xFFD9A273),
    hair: _hairBlack,
    shirt: Color(0xFF0E5C3B),
    trim: Color(0xFFFFFFFF),
    style: _Hair.scarf,
    head: _Head.cap,
    gear: Color(0xFF0B4A30),
    female: true,
  ),
  'female-6': _Look(
    label: 'Keeper',
    back: Color(0xFF7E6BF2),
    skin: Color(0xFF7A4A2D),
    hair: _hairBlack,
    shirt: Color(0xFFF7F4EA),
    trim: Color(0xFF3B2AA8),
    style: _Hair.bob,
    head: _Head.sunHat,
    gear: Color(0xFFFBF7EA),
    female: true,
    zinc: true,
  ),
};

/// Cricketers people can take as their profile picture.
abstract final class CricketerAvatars {
  static final List<String> male = [
    for (final id in _looks.keys)
      if (!_looks[id]!.female) id,
  ];
  static final List<String> female = [
    for (final id in _looks.keys)
      if (_looks[id]!.female) id,
  ];

  static String label(String id) => _looks[id]?.label ?? '';

  /// The avatar at the address [url] of the server; null for a photo.
  static String? idOf(String url) {
    final id = RegExp(r'/avatars/((?:fe)?male-\d+)\.webp$')
        .firstMatch(url)
        ?.group(1);
    return _looks.containsKey(id) ? id : null;
  }
}

/// A cartoon cricketer. With [animate] they breathe, blink and tap the bat.
class CricketerAvatar extends StatefulWidget {
  const CricketerAvatar(
    this.id, {
    super.key,
    this.size = 96,
    this.animate = false,
    this.round = true,
  });

  final String id;
  final double size;
  final bool animate;
  final bool round;

  @override
  State<CricketerAvatar> createState() => _CricketerAvatarState();
}

class _CricketerAvatarState extends State<CricketerAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );

  void _update() {
    // People who asked their phone for less movement get a still picture.
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.animate && !still) {
      if (!_loop.isAnimating) _loop.repeat();
    } else {
      _loop
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(CricketerAvatar old) {
    super.didUpdateWidget(old);
    if (old.animate != widget.animate) _update();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = _looks[widget.id] ?? _looks.values.first;
    final picture = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: CricketerPainter._(look, _loop),
      ),
    );
    return Semantics(
      image: true,
      label:
          '${look.label}, cartoon of a ${look.female ? 'female' : 'male'} cricketer',
      child: widget.round ? ClipOval(child: picture) : picture,
    );
  }
}

/// A wide picture in the colours of the avatar [id]: the same rays, over a
/// ground with stumps, a bat and a ball.
class CricketerCover extends StatelessWidget {
  const CricketerCover(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _CoverPainter(_looks[id] ?? _looks.values.first),
    ),
  );
}

class _CoverPainter extends CustomPainter {
  const _CoverPainter(this.look);

  final _Look look;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // 100 high; as wide as the space is. The scene stands at the right, clear
    // of the round picture and of the buttons above.
    final unit = size.height / 100;
    canvas.scale(unit);
    final width = size.width / unit;
    final middle = width * 0.68;
    final all = Rect.fromLTWH(0, 0, width, 100);
    final line = CricketerPainter._line;
    final fill = CricketerPainter._fill;
    final shade = CricketerPainter._shade;
    canvas.drawRect(
      all,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(middle / width * 2 - 1, 0.1),
          radius: 1.5,
          colors: [
            shade(look.back, 0.34),
            look.back,
            shade(look.back, -0.24),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(all),
    );
    final ray = fill(Colors.white.withValues(alpha: 0.10));
    for (var i = 0; i < 14; i++) {
      final from = i * math.pi / 7 + 0.12;
      Offset at(double angle) => Offset(
        middle + 2 * width * math.cos(angle),
        62 + 2 * width * math.sin(angle),
      );
      final a = at(from), b = at(from + 0.22);
      canvas.drawPath(
        Path()
          ..moveTo(middle, 62)
          ..lineTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..close(),
        ray,
      );
    }

    // The stand, with people in it, and two floodlights.
    final stand = shade(look.back, -0.38);
    canvas.drawPath(
      Path()
        ..moveTo(0, 60)
        ..quadraticBezierTo(width / 2, 68, width, 60)
        ..lineTo(width, 86)
        ..lineTo(0, 86)
        ..close(),
      fill(stand),
    );
    final people = [
      Colors.white.withValues(alpha: 0.55),
      look.trim.withValues(alpha: 0.75),
      shade(look.back, 0.45),
    ];
    for (var row = 0; row < 3; row++) {
      for (var x = 2.0 + row * 1.7; x < width; x += 4.6) {
        final bow = 4 * x / width * (1 - x / width) * 4;
        canvas.drawCircle(
          Offset(x, 65 + row * 5 + bow),
          1.1,
          fill(people[(x * 7 + row * 5).floor() % people.length]),
        );
      }
    }
    for (final x in [width * 0.44, width * 0.95]) {
      canvas.drawLine(Offset(x, 26), Offset(x, 64), line(stand, 2.2));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, 22), width: 17, height: 11),
          const Radius.circular(2),
        ),
        fill(stand),
      );
      for (final (dx, dy) in const [
        (-5.0, -2.5), (0.0, -2.5), (5.0, -2.5),
        (-5.0, 2.5), (0.0, 2.5), (5.0, 2.5), //
      ]) {
        canvas.drawCircle(
          Offset(x + dx, 22 + dy),
          1.7,
          fill(const Color(0xFFFFF8DC)),
        );
      }
    }

    // Grass and the pitch.
    canvas.drawRect(
      Rect.fromLTWH(0, 82, width, 18),
      fill(const Color(0xFF3F9142)),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 82, width, 2),
      fill(Colors.white.withValues(alpha: 0.7)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(middle - 26, 88)
        ..lineTo(middle + 26, 88)
        ..lineTo(middle + 40, 100)
        ..lineTo(middle - 40, 100)
        ..close(),
      fill(const Color(0xFFD9B27C)),
    );

    // Stumps with bails.
    const wood = Color(0xFFF0CB94);
    const dark = Color(0xFFCF9C5B);
    for (final dx in const [-9.0, 0.0, 9.0]) {
      final stump = RRect.fromRectAndRadius(
        Rect.fromLTWH(middle + dx - 2.2, 40, 4.4, 53),
        const Radius.circular(2),
      );
      canvas.drawRRect(stump, fill(wood));
      canvas.drawRect(
        Rect.fromLTWH(middle + dx + 0.6, 42, 1.6, 50),
        fill(dark),
      );
      canvas.drawRect(
        Rect.fromLTWH(middle + dx - 2.2, 52, 4.4, 5),
        fill(look.trim),
      );
    }
    canvas.drawLine(
      Offset(middle - 9, 39),
      Offset(middle - 1, 39),
      line(dark, 2.4),
    );
    canvas.drawLine(
      Offset(middle + 1, 39),
      Offset(middle + 9, 39),
      line(dark, 2.4),
    );

    // The avatar's own bat, leaning on them.
    canvas.save();
    canvas.translate(middle + 13, 35);
    canvas.rotate(math.pi - 0.42);
    canvas.scale(0.44);
    CricketerPainter._(look, const AlwaysStoppedAnimation(0))
        ._batShape(canvas);
    canvas.restore();

    // The ball.
    final ball = Offset(middle - 27, 89);
    canvas.drawCircle(ball, 6.4, fill(const Color(0xFFC62828)));
    canvas.drawCircle(
      ball.translate(-1.8, -2),
      1.9,
      fill(Colors.white.withValues(alpha: 0.35)),
    );
    canvas.drawArc(
      Rect.fromCircle(center: ball.translate(7, 0), radius: 8),
      math.pi - 0.65,
      1.3,
      false,
      line(Colors.white, 1),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.look != look;
}

class CricketerPainter extends CustomPainter {
  CricketerPainter._(this.look, this.loop) : super(repaint: loop);

  /// A still picture of the avatar [id].
  CricketerPainter.still(String id)
    : this._(_looks[id]!, const AlwaysStoppedAnimation(0));

  final _Look look;
  final Animation<double> loop;

  static Color _shade(Color color, double by) => by < 0
      ? Color.lerp(color, const Color(0xFF14060A), -by)!
      : Color.lerp(color, Colors.white, by)!;

  static Paint _fill(Color color) => Paint()
    ..color = color
    ..isAntiAlias = true;

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  /// 1 with open eyes, 0 in the middle of a blink.
  double get _eyes {
    for (final at in const [0.18, 0.62, 0.67]) {
      final d = (loop.value - at).abs();
      if (d < 0.014) return (d / 0.014).clamp(0.08, 1.0);
    }
    return 1;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / 200, size.height / 200);
    final wave = math.sin(loop.value * math.pi * 4);
    final sway = math.sin(loop.value * math.pi * 2);

    _background(canvas);
    _bat(canvas, sway);
    canvas.save();
    canvas.translate(0, wave * 0.9);
    _hairBehind(canvas, sway);
    _body(canvas);
    canvas.save();
    // The head tilts around the neck.
    canvas.translate(100, 140);
    canvas.rotate(sway * 0.028);
    canvas.translate(-100, -140 - wave * 0.6);
    _face(canvas);
    canvas.restore();
    canvas.restore();
    canvas.restore();
  }

  void _background(Canvas canvas) {
    const all = Rect.fromLTWH(0, 0, 200, 200);
    canvas.drawRect(
      all,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.25),
          radius: 0.95,
          colors: [
            _shade(look.back, 0.34),
            look.back,
            _shade(look.back, -0.16),
          ],
          stops: const [0, 0.62, 1],
        ).createShader(all),
    );
    final ray = _fill(Colors.white.withValues(alpha: 0.09));
    for (var i = 0; i < 12; i++) {
      final from = i * math.pi / 6 + 0.12;
      canvas.drawPath(
        Path()
          ..moveTo(100, 92)
          ..lineTo(100 + 190 * math.cos(from), 92 + 190 * math.sin(from))
          ..lineTo(
            100 + 190 * math.cos(from + 0.26),
            92 + 190 * math.sin(from + 0.26),
          )
          ..close(),
        ray,
      );
    }
  }

  /// Over the right shoulder.
  void _bat(Canvas canvas, double sway) {
    canvas.save();
    canvas.translate(150, 176);
    canvas.rotate(0.36 + sway * 0.03);
    _batShape(canvas);
    canvas.restore();
  }

  /// Upright, with the end of the handle a little below the origin.
  void _batShape(Canvas canvas) {
    const wood = Color(0xFFE9BE85);
    final blade = RRect.fromRectAndCorners(
      const Rect.fromLTWH(-14, -146, 28, 104),
      topLeft: const Radius.circular(12),
      topRight: const Radius.circular(12),
      bottomLeft: const Radius.circular(7),
      bottomRight: const Radius.circular(7),
    );
    canvas.drawRRect(blade, _fill(wood));
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTWH(4, -146, 10, 104),
        topRight: const Radius.circular(12),
        bottomRight: const Radius.circular(7),
      ),
      _fill(const Color(0xFFD29F61)),
    );
    canvas.drawRect(const Rect.fromLTWH(-14, -96, 28, 15), _fill(look.trim));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-5.5, -44, 11, 52),
        const Radius.circular(5),
      ),
      _fill(const Color(0xFF2B2D42)),
    );
    final grip = _line(Colors.white.withValues(alpha: 0.35), 1.6);
    for (var y = -36.0; y < 2; y += 7) {
      canvas.drawLine(Offset(-5, y), Offset(5, y + 3), grip);
    }
  }

  void _hairBehind(Canvas canvas, double sway) {
    final hair = _fill(look.hair);
    final light = _line(_shade(look.hair, 0.16), 2.2);
    switch (look.style) {
      case _Hair.long:
        canvas.drawPath(
          Path()
            ..moveTo(62, 84)
            ..cubicTo(40, 112, 52, 138, 42, 168)
            ..cubicTo(60, 186, 140, 186, 158, 168)
            ..cubicTo(148, 138, 160, 112, 138, 84)
            ..close(),
          hair,
        );
        canvas.drawPath(
          Path()
            ..moveTo(56, 112)
            ..cubicTo(52, 134, 58, 146, 52, 166),
          light,
        );
        canvas.drawPath(
          Path()
            ..moveTo(144, 112)
            ..cubicTo(148, 134, 142, 146, 148, 166),
          light,
        );
      case _Hair.bob:
        canvas.drawPath(
          Path()
            ..moveTo(60, 84)
            ..cubicTo(48, 104, 50, 128, 56, 142)
            ..cubicTo(72, 150, 128, 150, 144, 142)
            ..cubicTo(150, 128, 152, 104, 140, 84)
            ..close(),
          hair,
        );
      case _Hair.tail:
        canvas.save();
        canvas.translate(138, 78);
        canvas.rotate(sway * 0.09);
        canvas.drawPath(
          Path()
            ..moveTo(-8, -10)
            ..cubicTo(34, -24, 40, 26, 24, 66)
            ..cubicTo(20, 44, 12, 24, -8, 12)
            ..close(),
          hair,
        );
        canvas.drawPath(
          Path()
            ..moveTo(6, -6)
            ..cubicTo(26, 0, 27, 24, 22, 46),
          light,
        );
        canvas.restore();
      case _Hair.bun:
        canvas.drawCircle(const Offset(100, 38), 19, hair);
        canvas.drawArc(
          const Rect.fromLTWH(88, 26, 24, 22),
          3.6,
          1.7,
          false,
          light,
        );
        canvas.drawOval(const Rect.fromLTWH(86, 48, 28, 9), _fill(look.trim));
      case _:
    }
  }

  void _body(Canvas canvas) {
    final skinDark = _shade(look.skin, -0.2);
    // Neck.
    canvas.drawPath(
      Path()
        ..moveTo(84, 122)
        ..lineTo(84, 154)
        ..quadraticBezierTo(100, 170, 116, 154)
        ..lineTo(116, 122)
        ..close(),
      _fill(skinDark),
    );
    final shoulders = Path()
      ..moveTo(22, 204)
      ..cubicTo(24, 172, 42, 160, 82, 150)
      ..quadraticBezierTo(100, 170, 118, 150)
      ..cubicTo(158, 160, 176, 172, 178, 204)
      ..close();
    canvas.drawPath(shoulders, _fill(look.shirt));
    canvas.save();
    canvas.clipPath(shoulders);
    // Darker towards the arms, and a stripe on each shoulder.
    canvas.drawPath(
      Path()
        ..moveTo(20, 204)
        ..cubicTo(30, 184, 40, 180, 52, 178)
        ..lineTo(56, 206)
        ..close(),
      _fill(_shade(look.shirt, -0.16)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(180, 204)
        ..cubicTo(170, 184, 160, 180, 148, 178)
        ..lineTo(144, 206)
        ..close(),
      _fill(_shade(look.shirt, -0.16)),
    );
    for (final side in const [-1.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(100 + side * 24, 148)
          ..quadraticBezierTo(100 + side * 58, 156, 100 + side * 78, 184),
        _line(look.trim, 5),
      );
    }
    canvas.restore();
    // Collar.
    for (final side in const [-1.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(100 + side * 19, 143)
          ..lineTo(100 + side * 33, 153)
          ..lineTo(100 + side * 17, 175)
          ..lineTo(100, 163)
          ..quadraticBezierTo(100 + side * 16, 158, 100 + side * 19, 143)
          ..close(),
        _fill(look.trim),
      );
    }
    canvas.drawLine(
      const Offset(100, 165),
      const Offset(100, 200),
      _line(_shade(look.shirt, -0.22), 1.6),
    );
    // A small ball as the badge.
    canvas.drawCircle(
      const Offset(127, 184),
      6.5,
      _fill(const Color(0xFFD62839)),
    );
    canvas.drawArc(
      const Rect.fromLTWH(117.5, 178, 12, 12),
      -0.9,
      1.8,
      false,
      _line(Colors.white, 1.3),
    );
    if (look.style == _Hair.plait) {
      // Over the left shoulder.
      final hair = _fill(look.hair);
      for (var i = 0; i < 5; i++) {
        canvas.save();
        canvas.translate(63 - i * 1.2 + (i.isEven ? 1.6 : -1.6), 132 + i * 12);
        canvas.rotate(i.isEven ? 0.45 : -0.45);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 19 - i * 1.6, height: 15),
          hair,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset.zero, width: 11, height: 8),
          3.4,
          1.7,
          false,
          _line(_shade(look.hair, 0.2), 1.4),
        );
        canvas.restore();
      }
      canvas.drawOval(const Rect.fromLTWH(51, 184, 13, 7), _fill(look.trim));
    }
    if (look.style == _Hair.scarf) {
      canvas.drawPath(
        Path()
          ..moveTo(58, 104)
          ..cubicTo(56, 140, 60, 158, 82, 168)
          ..quadraticBezierTo(100, 176, 118, 168)
          ..cubicTo(140, 158, 144, 140, 142, 104)
          ..close(),
        _fill(_shade(look.gear, 0.12)),
      );
      canvas.drawPath(
        Path()
          ..moveTo(70, 150)
          ..quadraticBezierTo(98, 172, 130, 148),
        _line(_shade(look.gear, -0.18), 2),
      );
    }
  }

  static final Path _headShape = Path()
    ..moveTo(65, 90)
    ..cubicTo(64, 56, 82, 46, 100, 46)
    ..cubicTo(118, 46, 136, 56, 135, 90)
    ..cubicTo(135, 116, 122, 140, 100, 140)
    ..cubicTo(78, 140, 65, 116, 65, 90)
    ..close();

  void _face(Canvas canvas) {
    final skin = _fill(look.skin);
    final dark = _shade(look.skin, -0.2);
    if (look.style != _Hair.scarf) {
      for (final side in const [-1.0, 1.0]) {
        final ear = Offset(100 + side * 36, 98);
        canvas.drawOval(
          Rect.fromCenter(center: ear, width: 15, height: 21),
          skin,
        );
        canvas.drawOval(
          Rect.fromCenter(center: ear, width: 7, height: 11),
          _fill(dark),
        );
        if (look.female) {
          canvas.drawCircle(
            ear + const Offset(0, 12),
            3,
            _fill(const Color(0xFFFFD166)),
          );
        }
      }
    }
    canvas.drawPath(_headShape, skin);
    canvas.save();
    canvas.clipPath(_headShape);
    // Soft shadow on one side, warm cheeks.
    canvas.drawPath(
      Path()
        ..moveTo(136, 60)
        ..cubicTo(124, 90, 128, 118, 100, 142)
        ..lineTo(140, 142)
        ..close(),
      _fill(dark.withValues(alpha: 0.28)),
    );
    final cheek = _fill(const Color(0xFFE4574C).withValues(alpha: 0.17));
    canvas.drawCircle(const Offset(77, 112), 8.5, cheek);
    canvas.drawCircle(const Offset(123, 112), 8.5, cheek);
    _beard(canvas);
    canvas.restore();
    _features(canvas, dark);
    _hairFront(canvas);
    _headgear(canvas);
  }

  void _beard(Canvas canvas) {
    switch (look.beard) {
      case _Beard.stubble:
      case _Beard.full:
        final full = look.beard == _Beard.full;
        canvas.drawPath(
          Path()
            ..moveTo(62, 96)
            ..cubicTo(70, 104, 71, 114, 80, 115)
            ..quadraticBezierTo(90, 109, 100, 112)
            ..quadraticBezierTo(110, 109, 120, 115)
            ..cubicTo(129, 114, 130, 104, 138, 96)
            ..lineTo(140, 146)
            ..lineTo(60, 146)
            ..close(),
          _fill(look.hair.withValues(alpha: full ? 0.96 : 0.24)),
        );
      case _Beard.moustache:
      case _Beard.none:
    }
  }

  void _features(Canvas canvas, Color dark) {
    final open = _eyes;
    const ink = Color(0xFF2A1A16);
    for (final side in const [-1.0, 1.0]) {
      final eye = Offset(100 + side * 15, 98);
      canvas.save();
      canvas.translate(eye.dx, eye.dy);
      canvas.scale(1, open);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 15, height: 13.5),
        _fill(Colors.white),
      );
      canvas.drawCircle(
        const Offset(0, 0.6),
        5,
        _fill(const Color(0xFF3B2314)),
      );
      canvas.drawCircle(const Offset(0, 0.6), 2.6, _fill(Colors.black));
      canvas.drawCircle(const Offset(1.9, -1.6), 1.7, _fill(Colors.white));
      canvas.restore();
      // Upper lid; it goes down with the blink.
      final lid = eye.dy - 6.4 * open;
      canvas.drawPath(
        Path()
          ..moveTo(eye.dx - 8.2, eye.dy - 1)
          ..quadraticBezierTo(
            eye.dx,
            lid - 3.4 * open,
            eye.dx + 8.2,
            eye.dy - 1,
          ),
        _line(ink, look.female ? 2.6 : 1.9),
      );
      if (look.female) {
        final outer = eye.dx + side * 8.2;
        canvas.drawLine(
          Offset(outer, eye.dy - 1),
          Offset(outer + side * 4, eye.dy - 4.6),
          _line(ink, 2.2),
        );
        canvas.drawLine(
          Offset(outer - side * 2, eye.dy - 3.2),
          Offset(outer + side * 1, eye.dy - 7.4),
          _line(ink, 1.8),
        );
      }
      // Brow.
      canvas.drawPath(
        Path()
          ..moveTo(eye.dx - side * 7, 86)
          ..quadraticBezierTo(
            eye.dx + side * 1,
            look.female ? 81.5 : 82.5,
            eye.dx + side * 9,
            look.female ? 86 : 86.5,
          ),
        _line(_shade(look.hair, 0.05), look.female ? 2.6 : 4),
      );
    }
    // Nose.
    canvas.drawPath(
      Path()
        ..moveTo(100, 100)
        ..quadraticBezierTo(105, 109, 100.5, 111)
        ..quadraticBezierTo(98, 111.6, 96.4, 110),
      _line(dark, 2.2),
    );
    if (look.zinc) {
      final stripe = _line(Colors.white.withValues(alpha: 0.92), 5);
      canvas.drawLine(const Offset(71, 108), const Offset(83, 111), stripe);
      canvas.drawLine(const Offset(129, 108), const Offset(117, 111), stripe);
    }
    // A smile with teeth.
    final mouth = Path()
      ..moveTo(86.5, 119)
      ..quadraticBezierTo(100, 122, 113.5, 119)
      ..quadraticBezierTo(110, 131.5, 100, 131.5)
      ..quadraticBezierTo(90, 131.5, 86.5, 119)
      ..close();
    canvas.drawPath(mouth, _fill(const Color(0xFF7C1F28)));
    canvas.save();
    canvas.clipPath(mouth);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(87, 117, 26, 7.6),
        const Radius.circular(3),
      ),
      _fill(Colors.white),
    );
    canvas.drawOval(
      const Rect.fromLTWH(92, 126.5, 16, 8),
      _fill(const Color(0xFFE8747C)),
    );
    canvas.restore();
    if (look.female) {
      canvas.drawPath(mouth, _line(const Color(0xFFC2414F), 2));
    }
    if (look.beard == _Beard.moustache || look.beard == _Beard.full) {
      canvas.drawPath(
        Path()
          ..moveTo(100, 113)
          ..cubicTo(92, 110, 85, 113, 81, 119)
          ..cubicTo(88, 120, 95, 119.4, 100, 117.4)
          ..cubicTo(105, 119.4, 112, 120, 119, 119)
          ..cubicTo(115, 113, 108, 110, 100, 113)
          ..close(),
        _fill(look.hair),
      );
    }
  }

  void _hairFront(Canvas canvas) {
    final hair = _fill(look.hair);
    final light = _line(_shade(look.hair, 0.18), 2.4);
    switch (look.style) {
      case _Hair.side:
        canvas.drawPath(
          Path()
            ..moveTo(63, 92)
            ..cubicTo(56, 62, 66, 40, 88, 36)
            ..cubicTo(104, 26, 132, 32, 138, 52)
            ..cubicTo(143, 66, 140, 82, 137, 92)
            ..cubicTo(134, 78, 130, 70, 122, 66)
            ..cubicTo(106, 74, 86, 72, 76, 64)
            ..cubicTo(68, 70, 66, 80, 63, 92)
            ..close(),
          hair,
        );
        canvas.drawPath(
          Path()
            ..moveTo(82, 46)
            ..cubicTo(98, 38, 118, 40, 128, 52),
          light,
        );
      case _Hair.curls:
        for (final (x, y, r) in const [
          (68.0, 70.0, 11.0),
          (74.0, 55.0, 13.0),
          (88.0, 45.0, 14.0),
          (104.0, 42.0, 14.5),
          (120.0, 48.0, 13.5),
          (130.0, 60.0, 12.0),
          (134.0, 73.0, 9.5),
          (96.0, 54.0, 13.0),
          (113.0, 56.0, 12.0),
        ]) {
          canvas.drawCircle(Offset(x, y), r, hair);
        }
        for (final (x, y) in const [
          (84.0, 42.0),
          (103.0, 38.0),
          (121.0, 46.0),
        ]) {
          canvas.drawArc(
            Rect.fromCenter(center: Offset(x, y), width: 13, height: 11),
            3.5,
            1.9,
            false,
            light,
          );
        }
      case _Hair.long:
      case _Hair.bun:
      case _Hair.tail:
      case _Hair.bob:
      case _Hair.plait:
        // Parted; the forehead stays free.
        canvas.drawPath(
          Path()
            ..moveTo(62, 102)
            ..cubicTo(54, 60, 74, 38, 100, 38)
            ..cubicTo(126, 38, 146, 60, 138, 102)
            ..cubicTo(136, 84, 128, 74, 108, 58)
            ..cubicTo(92, 74, 68, 78, 62, 102)
            ..close(),
          hair,
        );
        canvas.drawPath(
          Path()
            ..moveTo(108, 58)
            ..cubicTo(106, 50, 108, 44, 112, 40),
          light,
        );
        canvas.drawPath(
          Path()
            ..moveTo(74, 64)
            ..cubicTo(80, 54, 90, 48, 98, 46),
          light,
        );
      case _Hair.scarf:
        final scarf = _fill(_shade(look.gear, 0.12));
        canvas.drawPath(
          Path.combine(
            PathOperation.difference,
            Path()
              ..moveTo(58, 108)
              ..cubicTo(50, 58, 74, 36, 100, 36)
              ..cubicTo(126, 36, 150, 58, 142, 108)
              ..cubicTo(140, 134, 122, 152, 100, 152)
              ..cubicTo(78, 152, 60, 134, 58, 108)
              ..close(),
            Path()..addOval(const Rect.fromLTWH(67, 62, 66, 80)),
          ),
          scarf,
        );
      case _Hair.short:
        canvas.drawPath(
          Path()
            ..moveTo(64, 94)
            ..cubicTo(58, 60, 74, 38, 100, 38)
            ..cubicTo(126, 38, 142, 60, 136, 94)
            ..cubicTo(134, 78, 128, 68, 120, 66)
            ..lineTo(80, 66)
            ..cubicTo(72, 68, 66, 78, 64, 94)
            ..close(),
          hair,
        );
    }
  }

  void _headgear(Canvas canvas) {
    final gear = _fill(look.gear);
    final darker = _fill(_shade(look.gear, -0.22));
    final shine = _line(Colors.white.withValues(alpha: 0.35), 4);
    switch (look.head) {
      case _Head.helmet:
        canvas.drawPath(
          Path()
            ..moveTo(58, 88)
            ..cubicTo(50, 44, 74, 24, 100, 24)
            ..cubicTo(126, 24, 150, 44, 142, 88)
            ..lineTo(142, 112)
            ..quadraticBezierTo(134, 112, 132, 104)
            ..lineTo(131, 80)
            ..lineTo(69, 80)
            ..lineTo(68, 104)
            ..quadraticBezierTo(66, 112, 58, 112)
            ..close(),
          gear,
        );
        // Peak.
        canvas.drawPath(
          Path()
            ..moveTo(56, 78)
            ..quadraticBezierTo(100, 58, 144, 78)
            ..quadraticBezierTo(147, 86, 140, 87)
            ..quadraticBezierTo(100, 71, 60, 87)
            ..quadraticBezierTo(53, 86, 56, 78)
            ..close(),
          darker,
        );
        canvas.drawPath(
          Path()
            ..moveTo(72, 56)
            ..quadraticBezierTo(78, 38, 96, 33),
          shine,
        );
        canvas.drawCircle(const Offset(100, 52), 8, _fill(look.trim));
        canvas.drawCircle(const Offset(100, 52), 4, _fill(Colors.white));
        // Grille in front of the chin.
        final bar = _line(const Color(0xFFD9DEE7), 3);
        final under = _line(
          const Color(0xFF596173).withValues(alpha: 0.35),
          4.6,
        );
        for (final paint in [under, bar]) {
          for (final (y, drop) in const [
            (108.0, 7.0),
            (120.0, 10.0),
            (131.0, 13.0),
          ]) {
            canvas.drawPath(
              Path()
                ..moveTo(61, y - 8)
                ..quadraticBezierTo(100, y + drop * 1.7, 139, y - 8),
              paint,
            );
          }
          canvas.drawPath(
            Path()
              ..moveTo(61, 98)
              ..cubicTo(60, 118, 66, 130, 72, 135),
            paint,
          );
          canvas.drawPath(
            Path()
              ..moveTo(139, 98)
              ..cubicTo(140, 118, 134, 130, 128, 135),
            paint,
          );
        }
      case _Head.cap:
        canvas.drawPath(
          Path()
            ..moveTo(60, 76)
            ..cubicTo(56, 42, 76, 28, 100, 28)
            ..cubicTo(124, 28, 144, 42, 140, 76)
            ..quadraticBezierTo(100, 62, 60, 76)
            ..close(),
          gear,
        );
        for (final x in const [84.0, 116.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(100, 28)
              ..quadraticBezierTo(x, 44, x + (x - 100) * 0.25, 68),
            _line(_shade(look.gear, -0.2), 1.6),
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(58, 74)
            ..quadraticBezierTo(100, 56, 142, 74)
            ..quadraticBezierTo(152, 82, 140, 86)
            ..quadraticBezierTo(100, 70, 60, 86)
            ..quadraticBezierTo(48, 82, 58, 74)
            ..close(),
          darker,
        );
        canvas.drawPath(
          Path()
            ..moveTo(62, 80)
            ..quadraticBezierTo(100, 63, 138, 80),
          _line(look.trim, 2.4),
        );
        canvas.drawCircle(const Offset(100, 48), 8.5, _fill(look.trim));
        canvas.drawPath(_star(const Offset(100, 48.3), 6.2), gear);
      case _Head.sunHat:
        canvas.drawPath(
          Path()
            ..moveTo(68, 72)
            ..cubicTo(66, 40, 80, 28, 100, 28)
            ..cubicTo(120, 28, 134, 40, 132, 72)
            ..close(),
          gear,
        );
        canvas.drawPath(
          Path()
            ..moveTo(68, 62)
            ..quadraticBezierTo(100, 54, 132, 62)
            ..lineTo(132, 74)
            ..quadraticBezierTo(100, 65, 68, 74)
            ..close(),
          _fill(look.trim),
        );
        canvas.drawPath(
          Path()
            ..moveTo(36, 84)
            ..cubicTo(50, 64, 150, 64, 164, 84)
            ..cubicTo(150, 90, 130, 80, 100, 80)
            ..cubicTo(70, 80, 50, 90, 36, 84)
            ..close(),
          _fill(_shade(look.gear, -0.06)),
        );
        canvas.drawPath(
          Path()
            ..moveTo(38, 85)
            ..cubicTo(60, 88, 72, 80, 100, 80)
            ..cubicTo(128, 80, 140, 88, 162, 85),
          _line(_shade(look.gear, -0.24), 2),
        );
      case _Head.patka:
        canvas.drawPath(
          Path()
            ..moveTo(61, 82)
            ..cubicTo(56, 50, 74, 34, 100, 34)
            ..cubicTo(126, 34, 144, 50, 139, 82)
            ..quadraticBezierTo(100, 58, 61, 82)
            ..close(),
          gear,
        );
        canvas.drawCircle(const Offset(100, 32), 13, gear);
        canvas.drawPath(
          Path()
            ..moveTo(89, 38)
            ..quadraticBezierTo(100, 45, 111, 38),
          _line(_shade(look.gear, -0.25), 2.4),
        );
        for (final x in const [-1.0, 1.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(100 + x * 36, 74)
              ..quadraticBezierTo(100 + x * 26, 52, 100 + x * 8, 44),
            _line(_shade(look.gear, -0.18), 2),
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(62, 80)
            ..quadraticBezierTo(100, 57, 138, 80),
          _line(_shade(look.gear, -0.25), 3),
        );
      case _Head.band:
        canvas.drawPath(
          Path()
            ..moveTo(63, 76)
            ..quadraticBezierTo(100, 58, 137, 76)
            ..lineTo(137, 86)
            ..quadraticBezierTo(100, 68, 63, 86)
            ..close(),
          gear,
        );
        canvas.drawPath(
          Path()
            ..moveTo(63, 81)
            ..quadraticBezierTo(100, 63, 137, 81),
          _line(look.shirt, 1.8),
        );
      case _Head.none:
    }
  }

  static Path _star(Offset at, double r) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final reach = i.isEven ? r : r * 0.44;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final p = at + Offset(math.cos(angle) * reach, math.sin(angle) * reach);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(CricketerPainter old) => old.look != look;
}
