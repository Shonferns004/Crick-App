import 'package:flutter/material.dart';

import 'match_center_screen.dart';
import 'public_tournament_screen.dart';
import 'scorer_invite_screen.dart';
import 'tournament_collab_screens.dart';

/// The page behind a shared link such as `/t/<id>`; null when the app has none
/// for it.
Widget? pageForLink(String route) {
  final link = Uri.tryParse(route);
  if (link == null) return null;
  final parts = link.path.split('/').where((part) => part.isNotEmpty).toList();
  final code = link.queryParameters['scorer'];
  return switch (parts) {
    ['m', final id] when code != null => ScorerInviteScreen(
      matchId: id,
      code: code,
    ),
    ['t', final id] => PublicTournamentScreen(tournamentId: id),
    ['m', final id] => MatchCenterScreen(matchId: id),
    ['invite', final token] => TournamentInvitationAcceptScreen(
      inviteToken: token,
      inviteType: 'legacy',
    ),
    ['invite', final type && ('team' || 'tournament'), final token] =>
      TournamentInvitationAcceptScreen(inviteToken: token, inviteType: type),
    _ => null,
  };
}
