import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'repository.dart';
import 'scoring_lock.dart';
import 'scoring_results.dart';

/// Sends the match to the backend after each ball so the OBS overlay and any
/// viewer see the same score. Local scoring never waits for it, and balls
/// entered without a connection go out as soon as it is back.
class MatchApi {
  MatchApi(this._repo);

  final CricketRepository _repo;

  static final Map<String, Future<SaveResult>> _running = {};
  static final Set<String> _again = {};
  static final _results = StreamController<(String, SaveResult)>.broadcast();
  static Timer? _retry;
  static int _failures = 0;

  /// Seconds until the next try: soon after a short gap in the network, so the
  /// overlay is not behind for long, and calmer when the server stays away.
  static const _pauses = [2, 4, 8, 15];

  /// A save that takes longer than this gets a preview next to it.
  @visibleForTesting
  static Duration slowSave = const Duration(seconds: 3);

  /// Tests use fake servers; a preview there would reach for the network.
  @visibleForTesting
  static bool previewsInTests = false;
  static bool get _underTest =>
      Platform.environment['FLUTTER_TEST'] == 'true' ||
      Platform.executable.toLowerCase().contains('flutter_tester');

  /// What happened to each save, also the ones made after leaving the screen.
  static Stream<(String, SaveResult)> get results => _results.stream;

  @visibleForTesting
  static void stopRetrying() {
    _retry?.cancel();
    _retry = null;
    _failures = 0;
  }

  Future<SaveResult> push(String matchId) {
    final running = _running[matchId];
    if (running != null) {
      _again.add(matchId);
      // Viewers should not wait for the slow save: show this ball now.
      unawaited(_preview(matchId));
      return running;
    }
    return _running[matchId] = _drain(matchId);
  }

  Future<SaveResult> _drain(String matchId) async {
    try {
      var result = await _pushWatched(matchId);
      while (result.isSaved && _again.remove(matchId)) {
        result = await _pushWatched(matchId);
      }
      if (result.isSaved) _failures = 0;
      if (result.isStopped) {
        // The other phone's score is the right one now.
        _repo.dropUnsaved(matchId);
        ScoringLock.release(matchId);
        unawaited(_repo.refresh());
      } else if (!result.isSaved) {
        _retryLater();
      }
      _results.add((matchId, result));
      return result;
    } finally {
      _again.remove(matchId);
      _running.remove(matchId);
    }
  }

  /// One save. When its connection hangs, the ball goes to the overlay over a
  /// new one instead of waiting for the time limit.
  Future<SaveResult> _pushWatched(String matchId) async {
    final slow = Timer(slowSave, () => unawaited(_preview(matchId)));
    try {
      return await _pushOnce(matchId);
    } finally {
      slow.cancel();
    }
  }

  void _retryLater() {
    if (_retry != null) return;
    final pause = _pauses[_failures.clamp(0, _pauses.length - 1)];
    _failures += 1;
    _retry = Timer(Duration(seconds: pause), () {
      _retry = null;
      pushWaiting();
    });
  }

  /// Sends everything this account has not saved yet, for example after the
  /// person had to sign in again.
  void pushWaiting() {
    for (final id in _repo.unsavedMatches) {
      unawaited(push(id));
    }
  }

  Future<SaveResult> _pushOnce(String matchId) async {
    final match = await _repo.getMatch(matchId);
    if (match == null) return SaveResult.saved;
    final version = _repo.versionOf(matchId);

    // Opened without a connection: ask for the match before the first save.
    if (match.status != MatchStatus.setup &&
        ScoringLock.epochOf(matchId) == null) {
      final lock = await ScoringLock.acquire(_repo.client, matchId);
      if (lock.state == ScoringLockState.offline) return SaveResult.offline;
      if (lock.state == ScoringLockState.signIn) {
        return SaveResult(SaveState.waiting, lock.message);
      }
      if (!lock.granted) return SaveResult(SaveState.stopped, lock.message);
      if (!lock.resumed && lock.epoch > 1) {
        return const SaveResult(
          SaveState.stopped,
          'This match was scored on another phone in the meantime.',
        );
      }
    }

    final payload = await _payload(match);
    final result = await _repo.client.saveMatch(payload);
    if (result.isSaved) _repo.markSaved(matchId, version);
    return result;
  }

  /// The whole match as the server stores it.
  Future<Map<String, dynamic>> _payload(Match match, {bool preview = false}) async {
    final matchId = match.id;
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
      'scoring': {
        'deviceId': await ScoringLock.deviceId(),
        'epoch': ScoringLock.epochOf(matchId),
        // When this snapshot was made. On a slow network an older save can
        // reach the server after a newer one; the server skips it by this.
        'sentAt': DateTime.now().microsecondsSinceEpoch,
        if (preview) 'preview': true,
      },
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
        'oversPerBowler': match.oversPerBowler,
        'powerPlay': match.powerPlay,
        // Also when empty: that is how a break or the open toss goes away.
        'details': match.details.raw,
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
              'details': ?e.details.toJson(),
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
    return payload;
  }

  /// Puts the newest ball on the overlay while the last save is still being
  /// written. It saves nothing; the full save of this score follows. Only for
  /// a match this phone is scoring, and never waited for.
  Future<void> _preview(String matchId) async {
    try {
      if (_underTest && !previewsInTests) return;
      if (ScoringLock.epochOf(matchId) == null) return;
      final match = await _repo.getMatch(matchId);
      if (match == null || match.status == MatchStatus.setup) return;
      await _repo.client.previewMatch(await _payload(match, preview: true));
    } catch (_) {
      // The full save shows the same score a moment later.
    }
  }
}
