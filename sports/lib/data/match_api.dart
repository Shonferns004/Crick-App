import 'api.dart';
import 'api_client.dart';
import 'models.dart';
import 'repository.dart';

import 'package:flutter/foundation.dart';

/// Sends the match to the backend after each ball so the OBS overlay and any
/// viewer see the same score. Fire-and-forget: local scoring is unaffected.
class MatchApi {
  MatchApi(this._repo);

  final CricketRepository _repo;

  static bool _running = false;
  static bool _again = false;

  Future<bool> push(String matchId) async {
    if (_running) {
      _again = true;
      return false;
    }
    _running = true;
    var lastOk = false;
    try {
      var retries = 0;
      do {
        _again = false;
        lastOk = await _pushOnce(matchId);
        // Render's free tier sleeps; a failed push usually just needs one more
        // attempt after the instance has woken up.
        if (!lastOk && retries < 2) {
          retries++;
          await Future.delayed(const Duration(seconds: 10));
          _again = true;
        }
      } while (_again);
    } finally {
      _running = false;
    }
    return lastOk;
  }

  /// Upload the local team/player catalogue. Called at startup and after a
  /// team or player is saved so every device sees the same roster in Neon.
  Future<void> pushCatalog() async {
    final teams = await _repo.getTeams();
    final players = await _repo.getPlayers();
    final ok = await ApiClient().saveCatalog({
      'teams': teams
          .map(
            (t) => {
              'id': t.id,
              'name': t.name,
              'shortName': t.shortName,
              'color': t.colorValue,
            },
          )
          .toList(),
      'players': players
          .map(
            (p) => {
              'id': p.id,
              'name': p.name,
              'teamId': p.teamId,
              'role': p.role.name,
            },
          )
          .toList(),
    }, key: kSyncKey);
    debugPrint(
      'CATALOG push teams=${teams.length} players=${players.length} ok=$ok',
    );
  }

  /// Startup catch-up: push the catalogue and any match that has not reached
  /// the backend yet. Completed matches are already synced when they finished.
  Future<void> bootstrap() async {
    debugPrint('BOOTSTRAP start');
    await pushCatalog();
    final matches = await _repo.getMatches(limit: 25);
    debugPrint('BOOTSTRAP matches=${matches.length}');
    for (final m in matches) {
      if (m.status == MatchStatus.completed) continue;
      await push(m.id);
    }
    debugPrint('BOOTSTRAP done');
  }

  Future<bool> _pushOnce(String matchId) async {
    final match = await _repo.getMatch(matchId);
    if (match == null) return true;

    final teams = await _repo.getTeams();
    final players = await _repo.getPlayers();
    final innings = await _repo.getInnings(matchId);

    final events = <BallEvent>[];
    for (final inningsRow in innings) {
      events.addAll(await _repo.getEvents(inningsRow.id));
    }

    final teamIds = {match.teamAId, match.teamBId};
    final matchPlayers = await _repo.getMatchPlayers(matchId);

    final payload = {
      'match': {
        'id': match.id,
        'teamAId': match.teamAId,
        'teamBId': match.teamBId,
        'overs': match.overs,
        'venue': match.venue,
        'tournament': match.tournament,
        'overlaySlug': match.overlaySlug,
        'overlayName': match.overlayName,
        'status': match.status.name,
        'resultText': match.resultText,
        'tossWinnerId': match.tossWinnerId,
        'tossDecision': match.tossDecision.name,
        'completedAt': match.completedAt?.millisecondsSinceEpoch,
        'createdAt': (match.createdAt ?? DateTime.now()).millisecondsSinceEpoch,
      },
      'teams': teams
          .where((t) => teamIds.contains(t.id))
          .map(
            (t) => {
              'id': t.id,
              'name': t.name,
              'shortName': t.shortName,
              'color': t.colorValue,
            },
          )
          .toList(),
      'players': players
          .where((p) => p.teamId != null && teamIds.contains(p.teamId))
          .map(
            (p) => {
              'id': p.id,
              'name': p.name,
              'teamId': p.teamId,
              'role': p.role.name,
            },
          )
          .toList(),
      'innings': innings
          .map(
            (i) => {
              'id': i.id,
              'number': i.number,
              'battingTeamId': i.battingTeamId,
              'bowlingTeamId': i.bowlingTeamId,
              'target': i.target,
            },
          )
          .toList(),
      'events': events
          .map(
            (e) => {
              'id': e.id,
              'inningsId': e.inningsId,
              'seq': e.seq,
              'batterId': e.batterId,
              'nonStrikerId': e.nonStrikerId,
              'bowlerId': e.bowlerId,
              'runsBat': e.runsBat,
              'extraRuns': e.extraRuns,
              'extraType': e.extraType.name,
              'isWicket': e.isWicket,
              'wicketType': e.wicketType?.name,
              'dismissedPlayerId': e.dismissedPlayerId,
              'fielderId': e.fielderId,
            },
          )
          .toList(),
      'matchPlayers': matchPlayers
          .map(
            (p) => {
              'matchId': p.matchId,
              'teamId': p.teamId,
              'playerId': p.playerId,
              'battingOrder': p.battingOrder,
            },
          )
          .toList(),
    };

    return ApiClient().saveMatch(payload, key: kSyncKey);
  }
}
