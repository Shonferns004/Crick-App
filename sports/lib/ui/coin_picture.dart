import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The golden ActiScore coin as a solid thing: two struck faces, lit from
/// above, and a milled edge of real thickness. [angle] says how far it has
/// turned; at 0 heads look at us, at pi tails.
class CoinPicture extends StatefulWidget {
  const CoinPicture({
    super.key,
    required this.size,
    required this.angle,
    this.sideways = false,
    this.shade = 0,
  });

  final double size;
  final double angle;

  /// It turns from the left to the right, and not head over heels.
  final bool sideways;

  /// 0 to 1: darker while a finger is on it.
  final double shade;

  static const _heads = AssetImage('assets/match/coin/heads.webp');
  static const _tails = AssetImage('assets/match/coin/tails.webp');

  /// Loads the faces before the page with the coin opens.
  static Future<void> warm(BuildContext context) => Future.wait([
    precacheImage(_heads, context),
    precacheImage(_tails, context),
  ]);

  @override
  State<CoinPicture> createState() => _CoinPictureState();
}

class _CoinPictureState extends State<CoinPicture> {
  final _streams = <ImageStream>[];
  late final _listeners = [
    for (final heads in const [true, false])
      ImageStreamListener((info, _) {
        if (!mounted) return info.dispose();
        setState(() {
          if (heads) {
            _heads?.dispose();
            _heads = info;
          } else {
            _tails?.dispose();
            _tails = info;
          }
        });
      }, onError: (_, _) {}),
  ];
  ImageInfo? _heads;
  ImageInfo? _tails;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_streams.isNotEmpty) return;
    final look = createLocalImageConfiguration(context);
    for (final (i, face) in const [
      CoinPicture._heads,
      CoinPicture._tails,
    ].indexed) {
      _streams.add(face.resolve(look)..addListener(_listeners[i]));
    }
  }

  @override
  void dispose() {
    for (final (i, stream) in _streams.indexed) {
      stream.removeListener(_listeners[i]);
    }
    _heads?.dispose();
    _tails?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(widget.size),
    painter: _CoinPainter(
      heads: _heads?.image,
      tails: _tails?.image,
      angle: widget.angle,
      sideways: widget.sideways,
      shade: widget.shade,
    ),
  );
}

class _CoinPainter extends CustomPainter {
  const _CoinPainter({
    required this.heads,
    required this.tails,
    required this.angle,
    required this.sideways,
    required this.shade,
  });

  final ui.Image? heads;
  final ui.Image? tails;
  final double angle;
  final bool sideways;
  final double shade;

  @override
  bool shouldRepaint(_CoinPainter old) =>
      old.heads != heads ||
      old.tails != tails ||
      old.angle != angle ||
      old.sideways != sideways ||
      old.shade != shade;

  /// How the face is lit when it looks up or down, and to a side: the degrees
  /// and the place of each picture on the sheet.
  static const _upright = [(-60, 4), (-30, 3), (0, 0), (30, 1), (60, 2)];
  static const _aside = [(-45, 6), (0, 0), (45, 5)];

  static const _reeds = 84;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    // The tilt of the side we see: 0 looks at us, a quarter turn shows the edge.
    final front = math.cos(angle) >= 0;
    final lean = front
        ? math.atan2(math.sin(angle), math.cos(angle))
        : math.atan2(-math.sin(angle), -math.cos(angle));
    final flat = math.cos(lean).abs();
    final side = math.sin(lean);

    canvas.save();
    canvas.translate(r, r);
    // From here on the coin turns head over heels; a quarter turn of the paper
    // makes the other direction of it.
    if (sideways) canvas.rotate(math.pi / 2);

    // Half of its thickness: the face we see is in front of the middle.
    final half = r * 0.085 * side;
    final face = Offset(0, -half);
    final back = Offset(0, half);
    Rect round(Offset at) =>
        Rect.fromCenter(center: at, width: r * 2, height: r * 2 * flat);

    canvas.drawOval(
      round(back).shift(sideways ? Offset(r * 0.07, 0) : Offset(0, r * 0.07)),
      Paint()
        ..color = const Color(0x73000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.12),
    );

    if (half.abs() > 0.3) _edge(canvas, r, flat, face, back);
    _face(canvas, r, flat, face, front ? heads : tails, lean);
    canvas.restore();
  }

  void _edge(Canvas canvas, double r, double flat, Offset face, Offset back) {
    final body = Path()
      ..addOval(
        Rect.fromCenter(center: back, width: r * 2, height: r * 2 * flat),
      )
      ..addRect(Rect.fromPoints(Offset(-r, face.dy), Offset(r, back.dy)));
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(-r, 0),
          Offset(r, 0),
          const [
            Color(0xFF3B2108),
            Color(0xFFB98022),
            Color(0xFFFFE9A4),
            Color(0xFFC88E2C),
            Color(0xFF7A4B12),
            Color(0xFFDDA843),
            Color(0xFF3B2108),
          ],
          const [0, 0.14, 0.3, 0.44, 0.66, 0.84, 1],
        ),
    );
    // The milling, closer together where the edge turns away.
    final down = back.dy > face.dy ? 1.0 : -1.0;
    final groove = Paint()
      ..color = const Color(0x8C351C05)
      ..strokeWidth = r * 0.011;
    for (var i = 1; i < _reeds; i++) {
      final at = i * math.pi / _reeds;
      final on = Offset(-r * math.cos(at), down * r * flat * math.sin(at));
      canvas.drawLine(on + face, on + back, groove);
    }
  }

  void _face(
    Canvas canvas,
    double r,
    double flat,
    Offset at,
    ui.Image? sheet,
    double lean,
  ) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(1, math.max(flat, 0.004));
    final paper = Rect.fromCircle(center: Offset.zero, radius: r);
    if (sheet == null) {
      // For the moment until the pictures are there.
      canvas.drawCircle(
        Offset.zero,
        r,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE2B552), Color(0xFF7A4B12)],
          ).createShader(paper),
      );
    } else {
      if (sideways) canvas.rotate(-math.pi / 2);
      final lights = sideways ? _aside : _upright;
      // Turned a quarter, "up" of the paper is "right" of the page.
      final degrees = lean * 180 / math.pi;
      var i = 0;
      while (i < lights.length - 2 && degrees > lights[i + 1].$1) {
        i++;
      }
      final (from, first) = lights[i];
      final (to, second) = lights[i + 1];
      final mix = ((degrees - from) / (to - from)).clamp(0.0, 1.0);
      _lit(canvas, sheet, paper, first, 1);
      if (mix > 0) _lit(canvas, sheet, paper, second, mix);
    }
    final dark = ((1 - flat) * 0.22 + shade).clamp(0.0, 0.8);
    if (dark > 0) {
      canvas.drawCircle(
        Offset.zero,
        r,
        Paint()..color = const Color(0xFF140A01).withValues(alpha: dark),
      );
    }
    canvas.restore();
  }

  void _lit(Canvas canvas, ui.Image sheet, Rect paper, int place, double all) {
    final tile = sheet.width / 4;
    canvas.drawImageRect(
      sheet,
      Rect.fromLTWH(place % 4 * tile, place ~/ 4 * tile, tile, tile).deflate(
        tile / 102,
      ),
      paper,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, all),
    );
  }
}
