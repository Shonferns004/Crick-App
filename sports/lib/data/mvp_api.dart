import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';

class MvpPlayer {
  const MvpPlayer({
    required this.playerId,
    required this.name,
    required this.batting,
    required this.bowling,
    required this.fielding,
    required this.total,
    required this.runs,
    required this.balls,
    required this.wickets,
    required this.catches,
    this.matches = 0,
  });

  final String playerId;
  final String name;
  final double batting;
  final double bowling;
  final double fielding;
  final double total;
  final int runs;
  final int balls;
  final int wickets;
  final int catches;
  final int matches;

  String get totalText => total.toStringAsFixed(2);

  String get breakdown {
    final parts = <String>[];
    if (batting > 0) parts.add('Bat ${batting.toStringAsFixed(1)}');
    if (bowling > 0) parts.add('Bowl ${bowling.toStringAsFixed(1)}');
    if (fielding > 0) parts.add('Field ${fielding.toStringAsFixed(1)}');
    return parts.join(' · ');
  }

  factory MvpPlayer.fromJson(Map<String, dynamic> json) => MvpPlayer(
    playerId: json['playerId']?.toString() ?? '',
    name: json['name']?.toString() ?? 'Player',
    batting: (json['batting'] as num?)?.toDouble() ?? 0,
    bowling: (json['bowling'] as num?)?.toDouble() ?? 0,
    fielding: (json['fielding'] as num?)?.toDouble() ?? 0,
    total: (json['total'] as num?)?.toDouble() ?? 0,
    runs: (json['runs'] as num?)?.toInt() ?? 0,
    balls: (json['balls'] as num?)?.toInt() ?? 0,
    wickets: (json['wickets'] as num?)?.toInt() ?? 0,
    catches: (json['catches'] as num?)?.toInt() ?? 0,
    matches: (json['matches'] as num?)?.toInt() ?? 0,
  );
}

class MatchMvpResult {
  const MatchMvpResult({
    required this.players,
    required this.playerOfMatch,
    required this.fighterOfMatch,
    required this.winnerTeamId,
  });

  final List<MvpPlayer> players;
  final MvpPlayer? playerOfMatch;
  final MvpPlayer? fighterOfMatch;
  final String? winnerTeamId;

  static const empty = MatchMvpResult(
    players: [],
    playerOfMatch: null,
    fighterOfMatch: null,
    winnerTeamId: null,
  );

  factory MatchMvpResult.fromJson(Map<String, dynamic> json) {
    MvpPlayer? one(Object? value) =>
        value is Map ? MvpPlayer.fromJson(value.cast<String, dynamic>()) : null;
    return MatchMvpResult(
      players:
          (json['players'] as List?)
              ?.whereType<Map>()
              .map((e) => MvpPlayer.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      playerOfMatch: one(json['playerOfMatch']),
      fighterOfMatch: one(json['fighterOfMatch']),
      winnerTeamId: json['winnerTeamId']?.toString(),
    );
  }
}

class TournamentMvpResult {
  const TournamentMvpResult({
    required this.matches,
    required this.players,
    required this.heroes,
  });

  final int matches;
  final List<MvpPlayer> players;
  final ({String player, String batter, String bowler})? heroes;

  static const empty = TournamentMvpResult(
    matches: 0,
    players: [],
    heroes: null,
  );

  factory TournamentMvpResult.fromJson(Map<String, dynamic> json) {
    final heroes = json['heroes'];
    return TournamentMvpResult(
      matches: (json['matches'] as num?)?.toInt() ?? 0,
      players:
          (json['players'] as List?)
              ?.whereType<Map>()
              .map((e) => MvpPlayer.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      heroes: heroes is Map
          ? (
              player: heroes['player']?.toString() ?? '',
              batter: heroes['batter']?.toString() ?? '',
              bowler: heroes['bowler']?.toString() ?? '',
            )
          : null,
    );
  }
}

/// Reads MVP points computed by the backend engine (`/matches/:id/mvp`,
/// `/tournaments/:id/mvp`) so every client shows identical numbers.
class MvpApi {
  MvpApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;
  String? _baseCache;

  Future<Map<String, dynamic>> _get(String path) async {
    final base = _baseCache ?? await _client.baseUrl();
    if (base == null) throw Exception('Cannot reach the CrikApp server.');
    _baseCache = base;
    final res = await http
        .get(Uri.parse('$base/api$path'))
        .timeout(const Duration(seconds: 25));
    if (res.statusCode >= 400) {
      throw Exception('MVP request failed (${res.statusCode}).');
    }
    final decoded = jsonDecode(res.body);
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  Future<MatchMvpResult> forMatch(String matchId) async =>
      MatchMvpResult.fromJson(
        await _get('/matches/${Uri.encodeComponent(matchId)}/mvp'),
      );

  Future<TournamentMvpResult> forTournament(String tournamentId) async =>
      TournamentMvpResult.fromJson(
        await _get('/tournaments/${Uri.encodeComponent(tournamentId)}/mvp'),
      );
}
