import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// A QR code of [data], black on white so that every camera can read it.
class QrCodeView extends StatelessWidget {
  const QrCodeView({super.key, required this.data, this.size = 180});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR code',
    image: true,
    child: CustomPaint(size: Size.square(size), painter: _QrPainter(data)),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data)
    : _image = QrImage(QrCode(payload: QrPayload.fromString(data)));

  final String data;
  final QrImage _image;

  /// White around the code, in squares, as the standard asks for.
  static const _margin = 4;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)),
      Paint()..color = Colors.white,
    );
    final count = _image.moduleCount;
    final square = size.width / (count + 2 * _margin);
    final dark = Path();
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (!_image.isDark(row, column)) continue;
        dark.addRect(
          Rect.fromLTWH(
            (column + _margin) * square,
            (row + _margin) * square,
            // A hair wider, so that no light line shows between two squares.
            square * 1.02,
            square * 1.02,
          ),
        );
      }
    }
    canvas.drawPath(dark, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}
