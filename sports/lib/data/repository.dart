import 'api.dart';
import 'api_client.dart';
import 'models.dart';

/// Online source of truth. Everything lives in Supabase behind the API; this
/// class keeps a small in-memory view for the widgets and scoring engine.
class CricketRepository {
  CricketRepository({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  final Map<String, Team> _teams = {};
  final Map<String, Player> _players = {};
  final Map<String, Match> _matches = {};
  final Map<String, Innings> _innings = {};
  final Map<String, BallEvent> _events = {};
  final List<MatchPlayer> _matchPlayers = [];
  final Set<String> _removedTeams = {};
  final Set<String> _removedPlayers = {};

  bool _loaded = false;
  bool get loaded => _loaded;

  static Map<String, Object?> _map(dynamic value) =>
      Map<String, Object?>.from(value as Map);

  static List<dynamic> _list(dynamic value) =>
      value is List ? value : const <dynamic>[];

  /// Pull the complete state from Supabase. Returns false when offline.
  Future<bool> refresh() async {
    final state = await _client.state();
    if (state == null) return false;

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

    _removedTeams.clear();
    _removedPlayers.clear();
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

  Future<void> upsertTeam(Team team) async {
    _teams[team.id] = team;
    _removedTeams.remove(team.id);
    await _pushCatalog(required: true);
  }

  Future<void> deleteTeam(String id) async {
    _teams.remove(id);
    _removedTeams.add(id);
    for (final player
        in _players.values.where((p) => p.teamId == id).toList()) {
      _players[player.id] = Player(
        id: player.id,
        name: player.name,
        role: player.role,
        battingStyle: player.battingStyle,
        bowlingStyle: player.bowlingStyle,
        teamId: null,
        createdAt: player.createdAt,
      );
    }
    await _pushCatalog(required: true);
  }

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
    _players[player.id] = player;
    _removedPlayers.remove(player.id);
    await _pushCatalog(required: true);
  }

  Future<void> deletePlayer(String id) async {
    _players.remove(id);
    _removedPlayers.add(id);
    await _pushCatalog(required: true);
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
  }

  Future<void> deleteMatch(String id) async {
    final inningsIds = _innings.values
        .where((i) => i.matchId == id)
        .map((i) => i.id)
        .toSet();
    _matches.remove(id);
    _innings.removeWhere((_, innings) => innings.matchId == id);
    _events.removeWhere((_, e) => inningsIds.contains(e.inningsId));
    _matchPlayers.removeWhere((p) => p.matchId == id);
    await _client.deleteMatch(id, key: kSyncKey);
  }

  // ---------------------------------------------------------------- innings
  Future<List<Innings>> getInnings(String matchId) async {
    final list = _innings.values.where((i) => i.matchId == matchId).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    return list;
  }

  Future<void> upsertInnings(Innings innings) async {
    _innings[innings.id] = innings;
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
  }

  Future<void> deleteLastEvent(String inningsId) async {
    BallEvent? last;
    for (final e in _events.values) {
      if (e.inningsId != inningsId) continue;
      if (last == null || e.seq > last.seq) last = e;
    }
    if (last != null) _events.remove(last.id);
  }

  Future<void> deleteEventsForInnings(String inningsId) async {
    _events.removeWhere((_, e) => e.inningsId == inningsId);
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
      final batRuns =
          e.extraType == ExtraType.none || e.extraType == ExtraType.noBall
          ? e.runsBat
          : 0;
      bump(runs, e.batterId, batRuns);
      if (batRuns == 4) bump(fours, e.batterId, 1);
      if (batRuns == 6) bump(sixes, e.batterId, 1);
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

  Future<void> _pushCatalog({bool required = false}) async {
    final ok = await _client.saveCatalog({
      'teams': _teams.values
          .map(
            (t) => {
              'id': t.id,
              'name': t.name,
              'shortName': t.shortName,
              'color': t.colorValue,
            },
          )
          .toList(),
      'players': _players.values
          .map(
            (p) => {
              'id': p.id,
              'name': p.name,
              'teamId': p.teamId,
              'role': p.role.name,
            },
          )
          .toList(),
      'removedTeamIds': _removedTeams.toList(),
      'removedPlayerIds': _removedPlayers.toList(),
    }, key: kSyncKey);
    if (ok) {
      _removedTeams.clear();
      _removedPlayers.clear();
    } else if (required) {
      throw Exception(
        'Cannot reach the ActiScore server. Check your connection.',
      );
    }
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
