import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// Paid PRO plans and the Store are not open yet. While these are false the
/// buttons show a lock and explain that the feature is coming soon.
const bool kProLive = false;
const bool kStoreLive = false;

/// Only debug builds (`flutter run`) can unlock PRO on the phone for testing;
/// a release build never shows that button.
bool get canUnlockProForTesting => kDebugMode;

/// One calm, consistent message for a feature that is not live yet.
Future<void> showComingSoon(
  BuildContext context, {
  required String feature,
  String? body,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: AppColors.amber.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.lock_clock_rounded,
          color: AppColors.amber,
          size: 26,
        ),
      ),
      title: Text('$feature is coming soon', textAlign: TextAlign.center),
      content: Text(
        body ??
            'We are putting the finishing touches on this. It will be live in '
                'an upcoming update, and we will let you know in the app as '
                'soon as it is ready.',
        textAlign: TextAlign.center,
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Got it'),
        ),
      ],
    ),
  );
}

/// A small "lock · Soon" tag for buttons and tiles that are not live yet.
class SoonTag extends StatelessWidget {
  const SoonTag({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? AppColors.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_rounded, size: 11, color: tint),
          const SizedBox(width: 3),
          Text(
            'SOON',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: tint,
            ),
          ),
        ],
      ),
    );
  }
}
