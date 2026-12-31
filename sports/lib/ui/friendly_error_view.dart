import 'package:flutter/material.dart';

import 'theme.dart';

/// Shown in place of a widget that failed to build. It can end up anywhere,
/// from a full page to a small tile, so it brings its own text direction and
/// shrinks to the space it gets.
class FriendlyErrorView extends StatelessWidget {
  const FriendlyErrorView({super.key});

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      decoration: TextDecoration.none,
      fontWeight: FontWeight.w400,
      color: AppTheme.onSurfaceVariant,
      fontSize: 13,
      height: 1.4,
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: AppTheme.bg,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 260,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.sports_cricket_rounded,
                  size: 36,
                  color: AppTheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  'Something went wrong',
                  textAlign: TextAlign.center,
                  style: base.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Please go back and try again.',
                  textAlign: TextAlign.center,
                  style: base,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
