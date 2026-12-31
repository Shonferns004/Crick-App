import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'theme.dart';

/// PRO gate for the ticker. Returns true when the user is (or just became) PRO.
Future<bool> ensureProForTicker(BuildContext context) async {
  if (AppScope.of(context).isPro) return true;
  final unlocked = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.workspace_premium_rounded, color: AppColors.amber),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Changing the ticker is PRO',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'PRO lets you put your own line on the overlay ticker — '
              'announcements, sponsors or match notes — without touching the '
              'admin panel.',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 46,
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  AppScope.of(sheetContext).setPro(true);
                  Navigator.pop(sheetContext, true);
                },
                icon: const Icon(Icons.lock_open_rounded, size: 17),
                label: const Text('Unlock PRO'),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext, false),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    ),
  );
  return unlocked == true;
}

/// Text editor for the per-match ticker line. Returns null on cancel, '' to
/// clear the line, or the trimmed text to save.
Future<String?> editTickerLine(BuildContext context, String initial) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      final scheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        scrollable: true,
        title: const Text('Change ticker'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This line scrolls on the overlay for this match. Leave it empty '
              'to hide it.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 120,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'e.g. Final starts in 10 minutes',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ''),
            child: const Text('Clear'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      );
    },
  );
}
