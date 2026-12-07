import 'package:flutter/material.dart';

/// A 3D medal used for achievement badges: metallic ring, coloured disc,
/// specular highlight and a soft depth shadow.
class AchievementBadge extends StatelessWidget {
  const AchievementBadge({
    super.key,
    required this.icon,
    required this.color,
    this.imageUrl = '',
    this.size = 64,
    this.locked = false,
  });

  final String icon;
  final String color;
  final String imageUrl;
  final double size;
  final bool locked;

  static Color parseColor(String value) {
    final hex = value.replaceAll('#', '').trim();
    if (hex.length == 6) {
      return Color(int.parse('FF$hex', radix: 16));
    }
    if (hex.length == 8) {
      return Color(int.parse(hex, radix: 16));
    }
    return const Color(0xFFE8A317);
  }

  @override
  Widget build(BuildContext context) {
    final base = parseColor(color);
    final medal = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.35, -0.4),
          radius: 0.95,
          colors: [
            Colors.white.withValues(alpha: 0.55),
            base.withValues(alpha: 0.95),
            Color.lerp(base, Colors.black, 0.65)!,
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: size * 0.16,
            offset: Offset(0, size * 0.08),
          ),
        ],
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: size * 0.03,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: size * 0.78,
        height: size * 0.78,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.lerp(base, Colors.black, 0.35),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.35),
            width: size * 0.02,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        child: imageUrl.isEmpty
            ? Text(icon, style: TextStyle(fontSize: size * 0.36))
            : ClipOval(
                child: Image.network(
                  imageUrl,
                  width: size * 0.7,
                  height: size * 0.7,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Text(icon, style: TextStyle(fontSize: size * 0.36)),
                ),
              ),
      ),
    );

    final content = locked
        ? ColorFiltered(
            colorFilter: const ColorFilter.matrix(<double>[
              0.2126,
              0.7152,
              0.0722,
              0,
              0,
              0.2126,
              0.7152,
              0.0722,
              0,
              0,
              0.2126,
              0.7152,
              0.0722,
              0,
              0,
              0,
              0,
              0,
              0.5,
              0,
            ]),
            child: medal,
          )
        : medal;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        content,
        if (locked)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.all(size * 0.05),
              decoration: BoxDecoration(
                color: const Color(0xFF2C2C2C),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
              ),
              child: Icon(
                Icons.lock_rounded,
                size: size * 0.2,
                color: Colors.white70,
              ),
            ),
          ),
      ],
    );
  }
}
