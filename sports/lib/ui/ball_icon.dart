import 'package:flutter/material.dart';

/// The picture of a ball type: Tennis, Leather or anything else.
class BallIcon extends StatelessWidget {
  const BallIcon(this.type, {super.key, this.size = 22});

  /// As the server writes it.
  final String type;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/balls/${switch (type) {
      'Tennis' => 'tennis',
      'Leather' => 'leather',
      _ => 'other',
    }}.webp',
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    // The name of the ball is always written next to it.
    excludeFromSemantics: true,
  );
}
