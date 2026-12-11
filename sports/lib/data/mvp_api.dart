import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';

class MvpItem {
  const MvpItem({
    required this.section,
    required this.label,
    required this.detail,
    required this.points,
  });

  final String section;
  final String label;
  final String detail;
  final double points;

  factory MvpItem.fromJson(Map<String, dynamic> json) => MvpItem(
    section: json['section']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    detail: json['detail']?.toString() ?? '',
    points: (json['points'] as num?)?.toDouble() ?? 0,
  );
}

class MvpBreakdown {
  const MvpBreakdown({
    required this.battingBase,
    required this.battingSrBonus,
    required this.wicketBase,
    required this.milestoneBonus,
    required this.maidenBonus,
    required this.bowlingSrBonus,
    required this.fieldingPoints,
    required this.batting,
    required this.bowling,
    required this.fielding,
  });

  final double battingBase;
  final double battingSrBonus;
  final double wicketBase;
  final double milestoneBonus;
  final double maidenBonus;
  final double bowlingSrBonus;
  final double fieldingPoints;
  final double batting;
  final double bowling;
  final double fielding;

  static const empty = MvpBreakdown(
    battingBase: 0,
    battingSrBonus: 0,
    wicketBase: 0,
    milestoneBonus: 0,
    maidenBonus: 0,
    bowlingSrBonus: 0,
    fieldingPoints: 0,
    batting: 0,
    bowling: 0,
    fielding: 0,
  );

  factory MvpBreakdown.fromJson(Map<String, dynamic> json) {
    double value(String key) => (json[key] as num?)?.toDouble() ?? 0;
    return MvpBreakdown(
      battingBase: value('battingBase'),
      battingSrBonus: value('battingSrBonus'),
      wicketBase: value('wicketBase'),
      milestoneBonus: value('milestoneBonus'),
      maidenBonus: value('maidenBonus'),
      bowlingSrBonus: value('bowlingSrBonus'),
      fieldingPoints: value('fieldingPoints'),
      batting: value('batting'),
      bowling: value('bowling'),
      fielding: value('fielding'),
    );
  }
}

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
    this.items = const [],
    this.breakdown = MvpBreakdown.empty,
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
  final List<MvpItem> items;
  final MvpBreakdown breakdown;

  String get totalText => total.toStringAsFixed(3);

  String get componentsText =>
      'Bat: ${batting.toStringAsFixed(3)} · '
      'Bowl: ${bowling.toStringAsFixed(3)} · '
      'Field: ${fielding.toStringAsFixed(3)}';

  String get summaryText {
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
    items:
        (json['items'] as List?)
            ?.whereType<Map>()
            .map((e) => MvpItem.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [],
    breakdown: json['breakdown'] is Map
        ? MvpBreakdown.fromJson(
            (json['breakdown'] as Map).cast<String, dynamic>(),
          )
        : MvpBreakdown.empty,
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
    if (base == null) throw Exception('Cannot reach the ActiScore server.');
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
