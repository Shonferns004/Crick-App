import 'package:flutter/material.dart';

import 'cricketer_avatar.dart';
import 'theme.dart';

/// The profile picture at [url], filling its box: a photo, or a cartoon
/// cricketer. [fallback] is shown without a picture and when it cannot load.
class PersonPicture extends StatelessWidget {
  const PersonPicture({
    super.key,
    required this.url,
    required this.fallback,
    this.animate = false,
    this.cacheWidth = 1080,
  });

  final String url;
  final Widget fallback;

  /// Lets a cartoon cricketer move; for large pictures.
  final bool animate;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final id = CricketerAvatars.idOf(url);
    if (id != null) {
      return SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: CricketerAvatar(
            id,
            size: 200,
            round: false,
            animate: animate,
          ),
        ),
      );
    }
    if (url.isEmpty) return fallback;
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

/// A person's round picture, or the first letter of their name.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.name,
    required this.url,
    this.radius = 18,
    this.animate = false,
    this.fallback,
  });

  final String name;
  final String url;
  final double radius;
  final bool animate;

  /// Instead of the letter.
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final id = CricketerAvatars.idOf(url);
    if (id != null) {
      return ExcludeSemantics(
        child: CricketerAvatar(id, size: radius * 2, animate: animate),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.neonSoft,
      foregroundColor: AppColors.textPrimary,
      foregroundImage: url.isEmpty
          ? null
          : ResizeImage(NetworkImage(url), width: (radius * 6).round()),
      onForegroundImageError: url.isEmpty ? null : (_, _) {},
      child:
          fallback ??
          Text(
            name.trim().isEmpty
                ? '?'
                : name.trim().characters.first.toUpperCase(),
            style: TextStyle(
              fontSize: radius * 0.8,
              fontWeight: FontWeight.w800,
            ),
          ),
    );
  }
}
