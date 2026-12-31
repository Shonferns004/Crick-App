import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Asks once, then deletes the match for everybody: its score, its squads
/// and its live page. Only the match's organiser (or a tournament organiser)
/// may do this; the server checks again.
///
/// Returns true when the match was deleted, after taking the person back to
/// the first screen.
Future<bool> confirmDeleteMatch(
  BuildContext context, {
  required String matchId,
  required String title,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(Icons.delete_outline_rounded, color: AppColors.red),
      title: const Text('Delete this match?'),
      content: Text(
        '$title will be removed for everyone: the score, the squads and the '
        'live page. Use this for a test match or one made by mistake. '
        'This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.red),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete match'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    await AppScope.of(context).repository.deleteMatch(matchId);
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Could not delete this match. Please try again.'),
      ),
    );
    return false;
  }
  navigator.popUntil((route) => route.isFirst);
  messenger.showSnackBar(const SnackBar(content: Text('Match deleted.')));
  return true;
}
