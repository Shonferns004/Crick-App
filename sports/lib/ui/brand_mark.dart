import 'dart:ui';

/// The ActiScore sign as shapes, in the measures of assets/branding/logo.png:
/// sharp at every size, and its parts can move.
abstract final class BrandMark {
  /// What the whole sign covers.
  static const box = Rect.fromLTRB(90.3, 158.3, 385.3, 369.8);
  static const white = Color(0xFFFFFFFF);
  static const green = Color(0xFF71F403);

  /// The white A, in two parts.
  static final letter = Path()
    ..addPath(_curves(_left), Offset.zero)
    ..addPath(_curves(_right), Offset.zero);

  /// The green sweep through the A, from its tip at the lower left.
  static final sweep = _curves(_sweep);

  /// A start point, then three points for every curve.
  static Path _curves(List<double> p) {
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i < p.length; i += 6) {
      path.cubicTo(p[i], p[i + 1], p[i + 2], p[i + 3], p[i + 4], p[i + 5]);
    }
    return path..close();
  }

  static const List<double> _left = [
    135.2, 316.4, 174.6, 265.7, 214, 215.1, 253.4, 164.4, 256.6, 160.2, 259.6,
    158.3, 264.4, 158.3, 267.8, 158.3, 271.2, 158.3, 274.6, 158.3, 278.4,
    158.3, 280, 159.6, 281.8, 162.8, 292.7, 180.7, 303.5, 198.7, 314.4, 216.6,
    301.1, 220.2, 288.1, 224.1, 275, 228.4, 272.3, 222.7, 269.7, 217.1, 267,
    211.4, 266.2, 209.6, 264.8, 209.4, 263.6, 211, 256.1, 221.3, 248.7, 231.5,
    241.2, 241.8, 202.5, 262.2, 168.2, 287.8, 135.2, 316.4,
  ];
  static const List<double> _right = [
    292.9, 268, 308, 263.9, 322.8, 260.8, 338.3, 258.3, 348.2, 276.5, 358.2,
    294.7, 368.1, 312.9, 349.3, 312.9, 330.6, 312.9, 311.8, 312.9, 305.5,
    297.9, 299.2, 283, 292.9, 268,
  ];
  static const List<double> _sweep = [
    90.3, 369.8, 168.2, 285.2, 267.9, 220.1, 385.3, 213.9, 380.4, 229.3,
    375.6, 244.6, 370.7, 260, 369.6, 255.5, 369.6, 248.8, 366.8, 248.7, 308.8,
    250.1, 256.4, 267.5, 208.6, 300.2, 202.4, 304.6, 200.6, 311.4, 194.4, 314,
    158, 330.1, 123.6, 347.9, 90.3, 369.8,
  ];
}
