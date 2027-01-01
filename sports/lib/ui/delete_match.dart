import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'flow_widgets.dart';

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
  final sure = await flowAsk(
    context,
    title: 'Delete match',
    text:
        'This will remove **$title** with its player stats and update '
        'leaderboards, points tables and more. This cannot be undone. '
        'Continue?',
  );
  if (!sure || !context.mounted) return false;
  final overlay = Navigator.of(context, rootNavigator: true).overlay!;
  final navigator = Navigator.of(context);
  try {
    await AppScope.of(context).repository.deleteMatch(matchId);
  } on ApiException catch (e) {
    flowToastOn(overlay, e.message, good: false);
    return false;
  } catch (_) {
    flowToastOn(
      overlay,
      'Could not delete this match. Please try again.',
      good: false,
    );
    return false;
  }
  navigator.popUntil((route) => route.isFirst);
  flowToastOn(overlay, 'Match deleted successfully.');
  return true;
}
