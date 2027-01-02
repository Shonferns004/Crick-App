import 'dart:async';
import 'dart:convert';

import 'api_client.dart';
import 'contact_player.dart';
import 'models.dart';
import 'session_store.dart';
import 'team_access.dart';

/// Online source of truth. Everything lives in Supabase behind the API; this
/// class keeps a small in-memory view for the widgets and scoring engine.
class CricketRepository {
  CricketRepository({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;
  ApiClient get client => _client;

  final Map<String, Team> _teams = {};
  final Map<String, Player> _players = {};
  final Map<String, Match> _matches = {};
  final Map<String, Innings> _innings = {};
  final Map<String, BallEvent> _events = {};
  final List<MatchPlayer> _matchPlayers = [];

  // Matches changed on this phone, and the ones the server does not have yet.
  int _version = 0;
  final Map<String, int> _versions = {};
  /// Match id to the account that scored it. Another account on this phone may
  /// not send these balls; they wait until that person signs in again.
  final Map<String, String> _unsaved = {};

  // Balls scored without a connection are kept on the phone so they survive
  // the app being closed, and go out when it is back. Each match is stored as
  // a self-contained slice (teams, players, innings, events) that MatchApi can
  // send unchanged after a restart.
  final SessionStore _store = SessionStore();
  static const _outboxKey = 'unsaved_matches';
  final Map<String, Map<String, Object?>> _outbox = {};
  bool _flushing = false;
  bool _dirty = false;
  List<Completer<void>> _flushWaiters = [];
  /// Matches read back from the phone at start-up, with their version then.
  final Map<String, int> _restored = {};

  /// Set at start-up: the signed-in account.
  static String Function() account = () => '';

  List<String> get unsavedMatches => [
    for (final entry in _unsaved.entries)
      if (entry.value == account()) entry.key,
  ];
  bool hasUnsaved(String matchId) => _unsaved.containsKey(matchId);
  int versionOf(String matchId) => _versions[matchId] ?? 0;

  void _changed(String? matchId) {
    if (matchId == null) return;
    _versions[matchId] = ++_version;
    _unsaved[matchId] = account();
    _persist(matchId);
  }

  /// The server has everything up to [version] of this match.
  void markSaved(String matchId, int version) {
    if (versionOf(matchId) == version) {
      _unsaved.remove(matchId);
      _removePersisted(matchId);
    }
  }

  /// Lets the next [refresh] replace this match with the server's copy.
  void dropUnsaved(String matchId) {
    _unsaved.remove(matchId);
    _versions.remove(matchId);
    _removePersisted(matchId);
  }

  /// Reloads matches with balls the server does not have yet. Call once at
  /// start-up, before the first [refresh], so those balls survive a restart.
  Future<void> loadUnsaved() async {
    String? raw;
    try {
      raw = await _store.read(_outboxKey);
    } catch (_) {
      return;
    }
    if (raw == null || raw.isEmpty) return;
    Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    for (final entry in data.entries) {
      final snap = _map(entry.value);
      _outbox[entry.key] = snap;
      for (final row in _list(snap['teams'])) {
        final team = Team.fromMap(_map(row));
        _teams[team.id] = team;
      }
      for (final row in _list(snap['players'])) {
        final player = Player.fromMap(_map(row));
        _players[player.id] = player;
      }
      final rawMatch = snap['match'];
      if (rawMatch != null) {
        final match = Match.fromMap(_map(rawMatch));
        _matches[match.id] = match;
      }
      for (final row in _list(snap['innings'])) {
        final innings = Innings.fromMap(_map(row));
        _innings[innings.id] = innings;
      }
      for (final row in _list(snap['events'])) {
        final event = BallEvent.fromMap(_map(row));
        _events[event.id] = event;
      }
      for (final row in _list(snap['matchPlayers'])) {
        _matchPlayers.add(MatchPlayer.fromMap(_map(row)));
      }
      final version = (snap['version'] as num?)?.toInt() ?? 0;
      _versions[entry.key] = version;
      if (version > _version) _version = version;
      _unsaved[entry.key] = (snap['account'] as String?) ?? account();
      _restored[entry.key] = version;
    }
  }

  Map<String, Object?> _snapshot(String matchId) {
    final match = _matches[matchId];
    if (match == null) return const {};
    final innings = _innings.values.where((i) => i.matchId == matchId).toList();
    final inningsIds = {for (final i in innings) i.id};
    final events = _events.values
        .where((e) => inningsIds.contains(e.inningsId))
        .toList();
    final squad = _matchPlayers.where((p) => p.matchId == matchId).toList();
    final teamIds = {match.teamAId, match.teamBId};
    final teams = _teams.values.where((t) => teamIds.contains(t.id)).toList();
    final players = _players.values
        .where((p) => p.teamId != null && teamIds.contains(p.teamId))
        .toList();
    return {
      'account': _unsaved[matchId] ?? account(),
      'version': versionOf(matchId),
      'match': match.toMap(),
      'teams': [for (final t in teams) t.toMap()],
      'players': [for (final p in players) p.toMap()],
      'innings': [for (final i in innings) i.toMap()],
      'events': [for (final e in events) e.toMap()],
      'matchPlayers': [for (final p in squad) p.toMap()],
    };
  }

  void _persist(String matchId) {
    final snap = _snapshot(matchId);
    if (snap.isEmpty) return;
    _outbox[matchId] = snap;
    _saveOutbox();
  }

  void _removePersisted(String matchId) {
    if (_outbox.remove(matchId) != null) _saveOutbox();
  }

  void _saveOutbox() {
    _dirty = true;
    unawaited(_runFlush());
  }

  Future<void> _runFlush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      while (_dirty) {
        _dirty = false;
        await _store.write(_outboxKey, jsonEncode(_outbox));
      }
    } catch (_) {
      // A failed write is tried again shortly, so the copy on the phone never
      // stays behind the score on screen.
      _dirty = true;
      Timer(const Duration(seconds: 3), () {
        if (_dirty) unawaited(_runFlush());
      });
    } finally {
      _flushing = false;
      final waiters = _flushWaiters;
      _flushWaiters = [];
      for (final c in waiters) {
        c.complete();
      }
    }
  }

  /// Completes when every pending disk write has finished.
  Future<void> flushUnsaved() {
    if (!_flushing && !_dirty) return Future.value();
    final completer = Completer<void>();
    _flushWaiters.add(completer);
    return completer.future;
  }

  /// A copy read back from the phone is only worth sending when it has balls
  /// the server does not. If the server already has every one of them, the
  /// copy is old (for example it was saved before more balls were scored) and
  /// sending it would put an old score back, so the server's copy is used.
  void _dropStaleRestored(Map<String, dynamic> state) {
    if (_restored.isEmpty) return;
    final serverInnings = <String, String>{};
    for (final raw in _list(state['innings'])) {
      final innings = Innings.fromMap(_map(raw));
      serverInnings[innings.id] = innings.matchId;
    }
    final serverMatches = {
      for (final raw in _list(state['matches'])) Match.fromMap(_map(raw)).id,
    };
    final serverBalls = <String, Set<String>>{};
    for (final raw in _list(state['events'])) {
      final event = BallEvent.fromMap(_map(raw));
      final matchId = serverInnings[event.inningsId];
      if (matchId != null) (serverBalls[matchId] ??= <String>{}).add(event.id);
    }
    for (final entry in _restored.entries.toList()) {
      final matchId = entry.key;
      _restored.remove(matchId);
      // Scored again since start-up: that is newer than both copies.
      if (versionOf(matchId) != entry.value) continue;
      if (!serverMatches.contains(matchId)) continue;
      final inningsIds = {
        for (final i in _innings.values)
          if (i.matchId == matchId) i.id,
      };
      final local = [
        for (final e in _events.values)
          if (inningsIds.contains(e.inningsId)) e.id,
      ];
      final saved = serverBalls[matchId] ?? const <String>{};
      if (local.every(saved.contains)) dropUnsaved(matchId);
    }
  }

  bool _loaded = false;
  bool get loaded => _loaded;

  static Map<String, Object?> _map(dynamic value) =>
      Map<String, Object?>.from(value as Map);

  static List<dynamic> _list(dynamic value) =>
      value is List ? value : const <dynamic>[];

  static const _startPauses = [
    Duration(milliseconds: 250),
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(milliseconds: 1500),
    Duration(seconds: 2),
  ];

  /// Loads everything when the app starts, or when the user asks again. The
  /// internet of a phone can be a moment late, and then a try fails at once:
  /// only after about five seconds of that it counts as offline.
  Future<bool> connect() async {
    final asked = Stopwatch()..start();
    for (var i = 0; ; i++) {
      // Forced: a try that failed moments ago must not stand in the way.
      if (await _client.baseUrl(force: true) != null && await refresh()) {
        return true;
      }
      if (i == _startPauses.length || asked.elapsed.inSeconds >= 5) {
        return false;
      }
      await Future<void>.delayed(_startPauses[i]);
    }
  }

  /// Pull the complete state from Supabase. Returns false when offline.
  /// Matches being scored here keep the balls the server may not have yet.
  Future<bool> refresh() async {
    final asked = _version;
    final waiting = {..._unsaved.keys};
    final state = await _client.state();
    if (state == null) return false;
    _dropStaleRestored(state);

    final keep = {
      ...waiting.where(_versions.containsKey),
      ..._unsaved.keys,
      for (final entry in _versions.entries)
        if (entry.value > asked) entry.key,
    };
    final matches = _matches.values.where((m) => keep.contains(m.id)).toList();
    final innings = _innings.values
        .where((i) => keep.contains(i.matchId))
        .toList();
    final inningsIds = {for (final i in innings) i.id};
    final events = _events.values
        .where((e) => inningsIds.contains(e.inningsId))
        .toList();
    final squads = _matchPlayers
        .where((p) => keep.contains(p.matchId))
        .toList();

    _teams.clear();
    _players.clear();
    _matches.clear();
    _innings.clear();
    _events.clear();
    _matchPlayers.clear();

    for (final raw in _list(state['teams'])) {
      final team = Team.fromMap(_map(raw));
      _teams[team.id] = team;
    }
    for (final raw in _list(state['players'])) {
      final player = Player.fromMap(_map(raw));
      _players[player.id] = player;
    }
    for (final raw in _list(state['matches'])) {
      final match = Match.fromMap(_map(raw));
      _matches[match.id] = match;
    }
    for (final raw in _list(state['innings'])) {
      final innings = Innings.fromMap(_map(raw));
      _innings[innings.id] = innings;
    }
    for (final raw in _list(state['events'])) {
      final event = BallEvent.fromMap(_map(raw));
      _events[event.id] = event;
    }
    for (final raw in _list(state['matchPlayers'])) {
      _matchPlayers.add(MatchPlayer.fromMap(_map(raw)));
    }
    if (keep.isNotEmpty) {
      final replaced = {
        for (final i in _innings.values)
          if (keep.contains(i.matchId)) i.id,
      };
      _innings.removeWhere((id, _) => replaced.contains(id));
      _events.removeWhere((_, e) => replaced.contains(e.inningsId));
      _matchPlayers.removeWhere((p) => keep.contains(p.matchId));
      for (final match in matches) {
        _matches[match.id] = match;
      }
      for (final i in innings) {
        _innings[i.id] = i;
      }
      for (final event in events) {
        _events[event.id] = event;
      }
      _matchPlayers.addAll(squads);
    }

    _loaded = true;
    return true;
  }

  // ------------------------------------------------------------------ teams
  Future<List<Team>> getTeams() async {
    final list = _teams.values.toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    return list;
  }

  /// Saves on the server first, so a refused change never shows on this phone.
  Future<void> upsertTeam(Team team) async {
    final fields = {
      'name': team.name,
      'shortName': team.shortName,
      'color': team.colorValue,
      'city': team.city,
      'logoUrl': team.logoUrl,
    };
    if (_teams.containsKey(team.id)) {
      await _client.v1('PATCH', '/teams/${team.id}', fields);
    } else {
      await _client.v1('POST', '/teams', {'id': team.id, ...fields});
      TeamAccess.update(team.id, 'owner');
    }
    _teams[team.id] = team;
  }

  /// "Create your team": the team, its captain and, with [myPlayerId], the
  /// person themself. Asking again with the same ids adds nothing twice.
  /// Answers the captain's invitation link when they still have to join.
  Future<String?> createTeam(
    Team team, {
    ContactPlayer? captain,
    bool captainMayAdd = true,
    String? myPlayerId,
  }) async {
    final reply = await _client.v1('POST', '/teams', {
      'id': team.id,
      'name': team.name,
      'shortName': team.shortName,
      'color': team.colorValue,
      'city': team.city,
      'logoUrl': team.logoUrl,
      if (captain != null)
        'captain': {
          'id': captain.id,
          'name': captain.name,
          if (captain.phone != null) 'phone': captain.phone,
          'canAddPlayers': captainMayAdd,
        },
      if (myPlayerId != null) 'me': {'playerId': myPlayerId},
    });
    TeamAccess.update(team.id, 'owner');
    _teams[team.id] = team.copyWith(captainId: () => captain?.id);
    // The squad with the names the server gave it.
    await refresh();
    final invite = reply['captainInvite'];
    return invite is Map ? invite['url']?.toString() : null;
  }

  Future<void> setTeamCaptain(Team team, String? playerId) async {
    await _client.v1('PATCH', '/teams/${team.id}', {
      'captainPlayerId': playerId,
    });
    _teams[team.id] = team.copyWith(captainId: () => playerId);
  }

  Future<void> deleteTeam(String id) async {
    await _client.v1('DELETE', '/teams/$id');
    _teams.remove(id);
    TeamAccess.update(id, null);
    for (final player in _players.values.where((p) => p.teamId == id).toList()) {
      _withoutTeam(player);
    }
  }

  /// Old scorecards still need the name.
  void _withoutTeam(Player player) => _players[player.id] = Player(
    id: player.id,
    name: player.name,
    role: player.role,
    battingStyle: player.battingStyle,
    bowlingStyle: player.bowlingStyle,
    teamId: null,
    createdAt: player.createdAt,
  );

  // ---------------------------------------------------------------- players
  Future<List<Player>> getPlayers({String? teamId}) async {
    final list =
        _players.values
            .where((p) => teamId == null || p.teamId == teamId)
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return list;
  }

  Future<void> upsertPlayer(Player player) async {
    if (!_players.containsKey(player.id)) {
      await addPlayer(player);
      return;
    }
    await _client.v1('PATCH', '/teams/${player.teamId}/players/${player.id}', {
      'name': player.name,
      'role': player.role.name,
    });
    _players[player.id] = player;
  }

  /// False when the team already had this player, from an earlier try.
  Future<bool> addPlayer(Player player) async {
    final reply = await _client.v1('POST', '/teams/${player.teamId}/players', {
      'id': player.id,
      'name': player.name,
      'role': player.role.name,
    });
    _players[player.id] = player;
    return reply['created'] != false;
  }

  Future<void> deletePlayer(String id) async {
    final player = _players[id];
    if (player == null) return;
    await _client.v1('DELETE', '/teams/${player.teamId}/players/$id');
    _withoutTeam(player);
  }

  // ---------------------------------------------------------------- matches
  Future<List<Match>> getMatches({int limit = 100}) async {
    final list = _matches.values.toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    return list.take(limit).toList();
  }

  Future<Match?> getMatch(String id) async => _matches[id];

  Future<void> upsertMatch(Match match) async {
    _matches[match.id] = match;
    _changed(match.id);
  }

  Future<void> deleteMatch(String id) async {
    if (!await _client.deleteMatch(id)) {
      throw const ApiException('Could not delete this match. Please try again.');
    }
    forgetMatch(id);
  }

  /// Takes a match off this phone only, e.g. one that never reached the server.
  void forgetMatch(String id) {
    dropUnsaved(id);
    final inningsIds = _innings.values
        .where((i) => i.matchId == id)
        .map((i) => i.id)
        .toSet();
    _matches.remove(id);
    _innings.removeWhere((_, innings) => innings.matchId == id);
    _events.removeWhere((_, e) => inningsIds.contains(e.inningsId));
    _matchPlayers.removeWhere((p) => p.matchId == id);
  }

  // ---------------------------------------------------------------- innings
  Future<List<Innings>> getInnings(String matchId) async {
    final list = _innings.values.where((i) => i.matchId == matchId).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    return list;
  }

  Future<void> upsertInnings(Innings innings) async {
    _innings[innings.id] = innings;
    _changed(innings.matchId);
  }

  /// Forgets an innings and its balls: the scorer went back to the one before.
  Future<void> removeInnings(String id) async {
    final matchId = _innings.remove(id)?.matchId;
    _events.removeWhere((_, e) => e.inningsId == id);
    _changed(matchId);
  }

  // ------------------------------------------------------------ match squad
  Future<List<MatchPlayer>> getMatchPlayers(
    String matchId, {
    String? teamId,
  }) async {
    final list =
        _matchPlayers
            .where(
              (p) =>
                  p.matchId == matchId &&
                  (teamId == null || p.teamId == teamId),
            )
            .toList()
          ..sort((a, b) => a.battingOrder.compareTo(b.battingOrder));
    return list;
  }

  Future<void> setMatchPlayers(
    String matchId,
    List<MatchPlayer> players,
  ) async {
    _matchPlayers.removeWhere((p) => p.matchId == matchId);
    _matchPlayers.addAll(players);
    _changed(matchId);
  }

  // ----------------------------------------------------------------- events
  Future<List<BallEvent>> getEvents(String inningsId) async {
    final list = _events.values.where((e) => e.inningsId == inningsId).toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    return list;
  }

  Future<int> nextSequence(String inningsId) async {
    var max = 0;
    for (final e in _events.values) {
      if (e.inningsId == inningsId && e.seq > max) max = e.seq;
    }
    return max + 1;
  }

  Future<void> addEvent(BallEvent event) async {
    _events[event.id] = event;
    _changed(_innings[event.inningsId]?.matchId);
  }

  /// Saves balls that were corrected.
  Future<void> updateEvents(Iterable<BallEvent> events) async {
    String? matchId;
    for (final event in events) {
      _events[event.id] = event;
      matchId = _innings[event.inningsId]?.matchId;
    }
    _changed(matchId);
  }

  Future<void> deleteLastEvent(String inningsId) async {
    BallEvent? last;
    for (final e in _events.values) {
      if (e.inningsId != inningsId) continue;
      if (last == null || e.seq > last.seq) last = e;
    }
    if (last == null) return;
    _events.remove(last.id);
    _changed(_innings[inningsId]?.matchId);
  }

  Future<void> deleteEventsForInnings(String inningsId) async {
    _events.removeWhere((_, e) => e.inningsId == inningsId);
    _changed(_innings[inningsId]?.matchId);
  }

  // ------------------------------------------------------------------ stats
  Future<List<PlayerAggregate>> leaderboard() async {
    final runs = <String, int>{};
    final wickets = <String, int>{};
    final fours = <String, int>{};
    final sixes = <String, int>{};

    void bump(Map<String, int> map, String id, int value) {
      if (value == 0) return;
      map[id] = (map[id] ?? 0) + value;
    }

    for (final e in _events.values) {
      bump(runs, e.batterId, e.batRuns);
      if (e.isFour) bump(fours, e.batterId, 1);
      if (e.isSix) bump(sixes, e.batterId, 1);
      if (e.isWicket && e.wicketType?.creditedToBowler == true) {
        bump(wickets, e.bowlerId, 1);
      }
    }

    final ids = <String>{
      ...runs.keys,
      ...wickets.keys,
      ...fours.keys,
      ...sixes.keys,
    };
    final rows =
        ids
            .map(
              (id) => PlayerAggregate(
                playerId: id,
                name: _players[id]?.name ?? id,
                runs: runs[id] ?? 0,
                wickets: wickets[id] ?? 0,
                fours: fours[id] ?? 0,
                sixes: sixes[id] ?? 0,
              ),
            )
            .toList()
          ..sort((a, b) {
            final byRuns = b.runs.compareTo(a.runs);
            return byRuns != 0 ? byRuns : b.wickets.compareTo(a.wickets);
          });
    return rows;
  }
}

class PlayerAggregate {
  const PlayerAggregate({
    required this.playerId,
    required this.name,
    required this.runs,
    required this.wickets,
    required this.fours,
    required this.sixes,
  });

  final String playerId;
  final String name;
  final int runs;
  final int wickets;
  final int fours;
  final int sixes;
}
