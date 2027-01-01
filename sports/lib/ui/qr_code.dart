import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// A QR code of [data], black on white so that every camera can read it.
class QrCodeView extends StatelessWidget {
  const QrCodeView({
    super.key,
    required this.data,
    this.size = 180,
    this.logo = false,
  });

  final String data;
  final double size;

  /// The ActiScore sign in the middle. The code is made so that a camera can
  /// do without the squares behind it.
  final bool logo;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR code',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _QrPainter(data, logo),
        child: logo
            ? Center(
                child: Container(
                  width: size * 0.2,
                  height: size * 0.2,
                  padding: EdgeInsets.all(size * 0.016),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                  child: ClipOval(
                    child: Image.asset('assets/branding/logo.png'),
                  ),
                ),
              )
            : null,
      ),
    ),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data, this.logo)
    : _image = QrImage(
        QrCode(
          payload: QrPayload.fromString(data),
          errorCorrectLevel: logo
              ? QrErrorCorrectLevel.quartile
              : QrErrorCorrectLevel.medium,
        ),
      );

  final String data;
  final bool logo;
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
  bool shouldRepaint(_QrPainter old) => old.data != data || old.logo != logo;
}
