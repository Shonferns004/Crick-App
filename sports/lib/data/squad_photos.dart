import 'package:flutter/foundation.dart';

import 'player_api.dart';

/// The pictures of players by their id. Lists of players are shown before the
/// pictures are here, and without internet; then the first letter is shown.
class SquadPhotos extends ChangeNotifier {
  SquadPhotos._();

  static final instance = SquadPhotos._();

  final Map<String, String> _photos = {};
  final Map<String, DateTime> _asked = {};

  String of(String? playerId) => _photos[playerId] ?? '';

  /// Asks for the players of [teamId], at most once in five minutes.
  Future<void> load(String? teamId) async {
    if (teamId == null || teamId.isEmpty) return;
    final last = _asked[teamId];
    final now = DateTime.now();
    if (last != null && now.difference(last).inMinutes < 5) return;
    _asked[teamId] = now;
    try {
      final players = await const PlayerApi().squad(teamId);
      for (final player in players) {
        _photos[player.id] = player.avatarUrl;
      }
      notifyListeners();
    } catch (_) {
      _asked.remove(teamId);
    }
  }
}
