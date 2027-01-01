import 'dart:convert';

import 'package:flutter/material.dart';

import 'match_details.dart';

/// ---------------------------------------------------------------------------
/// Core domain models. Everything is plain Dart + a toMap/fromMap pair so the
/// SQLite layer stays dumb. No code generation, no magic.
/// ---------------------------------------------------------------------------

enum MatchOfficialRole {
  scorer('scorer', 'Scorer'),
  umpire('umpire', 'Umpire'),
  referee('referee', 'Referee'),
  commentator('commentator', 'Commentator'),
  streamOperator('stream_operator', 'Stream operator');

  const MatchOfficialRole(this.code, this.label);
  final String code;
  final String label;

  static MatchOfficialRole fromCode(String? code) =>
      MatchOfficialRole.values.firstWhere(
        (role) => role.code == code,
        orElse: () => MatchOfficialRole.umpire,
      );
}

enum PlayerRole {
  batter('Batter'),
  bowler('Bowler'),
  allRounder('All-rounder'),
  wicketKeeper('Wicket-keeper');

  const PlayerRole(this.label);
  final String label;
}

enum BattingStyle {
  rightHanded('Right-hand bat', 'RHB'),
  leftHanded('Left-hand bat', 'LHB');

  const BattingStyle(this.label, this.short);
  final String label;
  final String short;
}

enum BowlingStyle {
  rightArmFast('Right-arm fast'),
  rightArmMedium('Right-arm medium'),
  rightArmOffSpin('Right-arm off spin'),
  rightArmLegSpin('Right-arm leg spin'),
  leftArmFast('Left-arm fast'),
  leftArmMedium('Left-arm medium'),
  leftArmOrthodox('Left-arm orthodox'),
  leftArmWristSpin('Left-arm wrist spin'),
  none('Does not bowl');

  const BowlingStyle(this.label);
  final String label;
}

class Player {
  const Player({
    required this.id,
    required this.name,
    this.role = PlayerRole.batter,
    this.battingStyle = BattingStyle.rightHanded,
    this.bowlingStyle = BowlingStyle.none,
    this.teamId,
    this.createdAt,
  });

  final String id;
  final String name;
  final PlayerRole role;
  final BattingStyle battingStyle;
  final BowlingStyle bowlingStyle;
  final String? teamId;
  final DateTime? createdAt;

  Player copyWith({
    String? name,
    PlayerRole? role,
    BattingStyle? battingStyle,
    BowlingStyle? bowlingStyle,
    String? teamId,
  }) => Player(
    id: id,
    name: name ?? this.name,
    role: role ?? this.role,
    battingStyle: battingStyle ?? this.battingStyle,
    bowlingStyle: bowlingStyle ?? this.bowlingStyle,
    teamId: teamId ?? this.teamId,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'role': role.name,
    'batting_style': battingStyle.name,
    'bowling_style': bowlingStyle.name,
    'team_id': teamId,
    'created_at': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
  };

  static Player fromMap(Map<String, Object?> m) => Player(
    id: m['id'] as String,
    name: m['name'] as String,
    role: PlayerRole.values.firstWhere(
      (e) => e.name == m['role'],
      orElse: () => PlayerRole.batter,
    ),
    battingStyle: BattingStyle.values.firstWhere(
      (e) => e.name == m['batting_style'],
      orElse: () => BattingStyle.rightHanded,
    ),
    bowlingStyle: BowlingStyle.values.firstWhere(
      (e) => e.name == m['bowling_style'],
      orElse: () => BowlingStyle.none,
    ),
    teamId: m['team_id'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (m['created_at'] as int?) ?? 0,
    ),
  );
}

class Team {
  const Team({
    required this.id,
    required this.name,
    required this.shortName,
    this.colorValue = 0xFF1B5E20,
    this.createdAt,
    this.city = '',
    this.logoUrl = '',
    this.captainId,
  });

  final String id;
  final String name;
  final String shortName;
  final int colorValue;
  final DateTime? createdAt;
  final String city;
  final String logoUrl;

  /// The squad player who is the captain.
  final String? captainId;

  Color get color => Color(colorValue);

  Team copyWith({
    String? name,
    String? shortName,
    int? colorValue,
    String? city,
    String? logoUrl,
    String? Function()? captainId,
  }) => Team(
    id: id,
    name: name ?? this.name,
    shortName: shortName ?? this.shortName,
    colorValue: colorValue ?? this.colorValue,
    createdAt: createdAt,
    city: city ?? this.city,
    logoUrl: logoUrl ?? this.logoUrl,
    captainId: captainId == null ? this.captainId : captainId(),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'short_name': shortName,
    'color': colorValue,
    'created_at': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
    'city': city,
    'logo_url': logoUrl,
    'captain_player_id': captainId,
  };

  static Team fromMap(Map<String, Object?> m) => Team(
    id: m['id'] as String,
    name: m['name'] as String,
    shortName: m['short_name'] as String,
    colorValue: (m['color'] as int?) ?? 0xFF1B5E20,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (m['created_at'] as int?) ?? 0,
    ),
    city: m['city']?.toString() ?? '',
    logoUrl: m['logo_url']?.toString() ?? '',
    captainId: m['captain_player_id']?.toString(),
  );
}

enum MatchStatus { setup, live, completed, abandoned }

enum TossDecision { bat, bowl }

class Match {
  const Match({
    required this.id,
    required this.teamAId,
    required this.teamBId,
    required this.overs,
    required this.tossWinnerId,
    required this.tossDecision,
    this.venue = '',
    this.tournament = 'ActiScore League',
    this.overlaySlug = '',
    this.overlayName = '',
    this.status = MatchStatus.setup,
    this.createdAt,
    this.completedAt,
    this.resultText = '',
    this.oversPerBowler,
    this.powerPlay,
    this.details = const MatchDetails(),
  });

  final String id;
  final String teamAId;
  final String teamBId;
  final int overs;
  final String tossWinnerId;
  final TossDecision tossDecision;
  final String venue;
  final String tournament;
  final String overlaySlug;
  final String overlayName;
  final MatchStatus status;
  final DateTime? createdAt;
  final DateTime? completedAt;
  final String resultText;

  /// Most overs one bowler may bowl in an innings; null for no limit
  /// (matches made before this was saved).
  final int? oversPerBowler;

  /// Power Play overs at the start of each innings; null or 0 for none.
  final int? powerPlay;

  /// Match type, ball, pitch, rules, captains, breaks, notes ...
  final MatchDetails details;

  /// Overs of innings [number]: a revised chase may be shorter than the first.
  int oversOf(int number) =>
      number == 1 ? details.firstOvers ?? overs : overs;

  /// Nothing more is bowled: there is a result, or the match was abandoned.
  bool get isOver =>
      status == MatchStatus.completed || status == MatchStatus.abandoned;

  /// What to write on a match that goes on: 'LIVE', or why play has stopped.
  String get liveLabel => details.breakStatus.isEmpty
      ? 'LIVE'
      : details.breakStatus.toUpperCase();

  /// True when the last batter bats on alone.
  bool get lastBatterBats => details.rules.lastBatter;

  /// The powerplay (1, 2 or 3) that over [number] belongs to; 0 for none.
  int powerPlayOf(int number) {
    final chosen = details.powerPlays;
    if (chosen.isEmpty) return number <= (powerPlay ?? 0) ? 1 : 0;
    return chosen.indexWhere((overs) => overs.contains(number)) + 1;
  }

  Match copyWith({
    String? tossWinnerId,
    TossDecision? tossDecision,
    String? venue,
    MatchStatus? status,
    String? resultText,
    DateTime? Function()? completedAt,
    int? overs,
    int? oversPerBowler,
    int? powerPlay,
    MatchDetails? details,
  }) => Match(
    id: id,
    teamAId: teamAId,
    teamBId: teamBId,
    overs: overs ?? this.overs,
    tossWinnerId: tossWinnerId ?? this.tossWinnerId,
    tossDecision: tossDecision ?? this.tossDecision,
    venue: venue ?? this.venue,
    tournament: tournament,
    overlaySlug: overlaySlug,
    overlayName: overlayName,
    status: status ?? this.status,
    createdAt: createdAt,
    completedAt: completedAt == null ? this.completedAt : completedAt(),
    resultText: resultText ?? this.resultText,
    oversPerBowler: oversPerBowler ?? this.oversPerBowler,
    powerPlay: powerPlay ?? this.powerPlay,
    details: details ?? this.details,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'team_a_id': teamAId,
    'team_b_id': teamBId,
    'overs': overs,
    'toss_winner_id': tossWinnerId,
    'toss_decision': tossDecision.name,
    'venue': venue,
    'tournament': tournament,
    'overlay_slug': overlaySlug,
    'overlay_name': overlayName,
    'status': status.name,
    'created_at': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
    'completed_at': completedAt?.millisecondsSinceEpoch,
    'result_text': resultText,
    'overs_per_bowler': oversPerBowler,
    'power_play': powerPlay,
    if (!details.isEmpty) 'details': details.raw,
  };

  static Match fromMap(Map<String, Object?> m) => Match(
    id: m['id'] as String,
    teamAId: m['team_a_id'] as String,
    teamBId: m['team_b_id'] as String,
    overs: (m['overs'] as num?)?.toInt() ?? 20,
    tossWinnerId:
        (m['toss_winner_id'] as String?) ?? (m['team_a_id'] as String? ?? ''),
    tossDecision: TossDecision.values.firstWhere(
      (e) => e.name == m['toss_decision'],
      orElse: () => TossDecision.bat,
    ),
    venue: (m['venue'] as String?) ?? '',
    tournament: (m['tournament'] as String?) ?? 'ActiScore League',
    overlaySlug: (m['overlay_slug'] as String?) ?? '',
    overlayName: (m['overlay_name'] as String?) ?? '',
    status: MatchStatus.values.firstWhere(
      (e) => e.name == m['status'],
      orElse: () => MatchStatus.setup,
    ),
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (m['created_at'] as int?) ?? 0,
    ),
    completedAt: (m['completed_at'] as int?) == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(m['completed_at'] as int),
    resultText: (m['result_text'] as String?) ?? '',
    oversPerBowler: (m['overs_per_bowler'] as num?)?.toInt(),
    powerPlay: (m['power_play'] as num?)?.toInt(),
    details: MatchDetails.fromJson(_json(m['details'])),
  );
}

/// The server sends JSON columns as objects; a text is read as well.
Object? _json(Object? value) {
  if (value is! String) return value;
  try {
    return jsonDecode(value);
  } catch (_) {
    return null;
  }
}

/// One innings of a match. The scoring engine derives everything else.
class Innings {
  const Innings({
    required this.id,
    required this.matchId,
    required this.battingTeamId,
    required this.bowlingTeamId,
    required this.number,
    this.target,
  });

  final String id;
  final String matchId;
  final String battingTeamId;
  final String bowlingTeamId;
  final int number;
  final int? target;

  Innings withTarget(int? target) => Innings(
    id: id,
    matchId: matchId,
    battingTeamId: battingTeamId,
    bowlingTeamId: bowlingTeamId,
    number: number,
    target: target,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'match_id': matchId,
    'batting_team_id': battingTeamId,
    'bowling_team_id': bowlingTeamId,
    'number': number,
    'target': target,
  };

  static Innings fromMap(Map<String, Object?> m) => Innings(
    id: m['id'] as String,
    matchId: m['match_id'] as String,
    battingTeamId: m['batting_team_id'] as String,
    bowlingTeamId: m['bowling_team_id'] as String,
    number: m['number'] as int,
    target: m['target'] as int?,
  );
}

/// Which players are in a match, and their batting order.
class MatchPlayer {
  const MatchPlayer({
    required this.matchId,
    required this.teamId,
    required this.playerId,
    required this.battingOrder,
  });

  final String matchId;
  final String teamId;
  final String playerId;
  final int battingOrder;

  Map<String, Object?> toMap() => {
    'match_id': matchId,
    'team_id': teamId,
    'player_id': playerId,
    'batting_order': battingOrder,
  };

  static MatchPlayer fromMap(Map<String, Object?> m) => MatchPlayer(
    matchId: m['match_id'] as String,
    teamId: m['team_id'] as String,
    playerId: m['player_id'] as String,
    battingOrder: m['batting_order'] as int,
  );
}

/// [penalty] is not a ball: penalty or bonus runs, or a batter who leaves
/// between two balls.
enum ExtraType { none, wide, noBall, bye, legBye, penalty }

enum WicketType {
  bowled('Bowled', true),
  caught('Caught', true),
  lbw('LBW', true),
  runOut('Run out', false),
  stumped('Stumped', true),
  hitWicket('Hit wicket', true),
  retiredHurt('Retired hurt', false),
  obstructing('Obstructing the field', false),
  timedOut('Timed out', false),
  retired('Retired', false),
  retiredOut('Retired out', false),
  absent('Absent', false),
  hitBallTwice('Hit the ball twice', false);

  const WicketType(this.label, this.creditedToBowler);
  final String label;
  final bool creditedToBowler;

  /// The batter leaves the field but is not out, and may bat again.
  bool get isNotOut =>
      this == WicketType.retiredHurt || this == WicketType.retired;
}

/// The atomic unit of the whole app: one delivery.
class BallEvent {
  const BallEvent({
    required this.id,
    required this.inningsId,
    required this.seq,
    required this.batterId,
    required this.nonStrikerId,
    required this.bowlerId,
    this.runsBat = 0,
    this.extraRuns = 0,
    this.extraType = ExtraType.none,
    this.isWicket = false,
    this.wicketType,
    this.dismissedPlayerId,
    this.fielderId,
    this.details = BallDetails.none,
  });

  final String id;
  final String inningsId;
  final int seq;
  final String batterId;
  final String nonStrikerId;
  final String bowlerId;
  final int runsBat;
  final int extraRuns;
  final ExtraType extraType;
  final bool isWicket;
  final WicketType? wicketType;
  final String? dismissedPlayerId;
  final String? fielderId;
  final BallDetails details;

  BallEvent copyWith({
    String? batterId,
    String? nonStrikerId,
    String? bowlerId,
    int? runsBat,
    int? extraRuns,
    ExtraType? extraType,
    WicketType? wicketType,
    String? dismissedPlayerId,
    String? Function()? fielderId,
    BallDetails? details,
  }) => BallEvent(
    id: id,
    inningsId: inningsId,
    seq: seq,
    batterId: batterId ?? this.batterId,
    nonStrikerId: nonStrikerId ?? this.nonStrikerId,
    bowlerId: bowlerId ?? this.bowlerId,
    runsBat: runsBat ?? this.runsBat,
    extraRuns: extraRuns ?? this.extraRuns,
    extraType: extraType ?? this.extraType,
    isWicket: isWicket,
    wicketType: wicketType ?? this.wicketType,
    dismissedPlayerId: dismissedPlayerId ?? this.dismissedPlayerId,
    fielderId: fielderId == null ? this.fielderId : fielderId(),
    details: details ?? this.details,
  );

  /// This player batted, bowled or fielded on this ball.
  bool involves(String playerId) =>
      batterId == playerId ||
      nonStrikerId == playerId ||
      bowlerId == playerId ||
      fielderId == playerId ||
      dismissedPlayerId == playerId;

  int get totalRuns => runsBat + extraRuns;

  /// False for a batter who retires hurt: they leave, but nobody is out.
  bool get countsAsWicket => isWicket && !(wicketType?.isNotOut ?? false);

  /// False for what is written down between two balls.
  bool get isDelivery => extraType != ExtraType.penalty;

  /// A ball the striker faced.
  bool get isFaced => isDelivery && extraType != ExtraType.wide;

  /// Runs off the bat.
  int get batRuns =>
      extraType == ExtraType.none || extraType == ExtraType.noBall
      ? runsBat
      : 0;

  bool get isFour => batRuns == 4 && !details.ran;
  bool get isSix => batRuns == 6 && !details.ran;

  /// Runs of a wide or no-ball that nobody ran.
  int get givenRuns =>
      extraType == ExtraType.wide || extraType == ExtraType.noBall
      ? (details.given ?? 1).clamp(0, extraRuns)
      : 0;

  /// Byes and leg byes, also the ones taken off a no-ball.
  int get byes => switch (extraType) {
    ExtraType.bye || ExtraType.legBye => extraRuns,
    ExtraType.noBall when details.via != null => extraRuns - givenRuns,
    _ => 0,
  };

  /// Runs that count against the bowler.
  int get bowlerRuns => isDelivery ? batRuns + extraRuns - byes : 0;

  /// Runs the batters ran between the ends. The runs of a wide or a no-ball
  /// itself are given: nobody runs them.
  int get runsRun => isDelivery ? batRuns + extraRuns - givenRuns : 0;

  /// One of the six balls of the over.
  bool get isLegalDelivery =>
      isDelivery &&
      ((extraType != ExtraType.wide && extraType != ExtraType.noBall) ||
          details.counts);

  Map<String, Object?> toMap() => {
    'id': id,
    'innings_id': inningsId,
    'seq': seq,
    'batter_id': batterId,
    'non_striker_id': nonStrikerId,
    'bowler_id': bowlerId,
    'runs_bat': runsBat,
    'extra_runs': extraRuns,
    'extra_type': extraType.name,
    'is_wicket': isWicket ? 1 : 0,
    'wicket_type': wicketType?.name,
    'dismissed_player_id': dismissedPlayerId,
    'fielder_id': fielderId,
    'details': details.toJson(),
  };

  static BallEvent fromMap(Map<String, Object?> m) => BallEvent(
    id: m['id'] as String,
    inningsId: m['innings_id'] as String,
    seq: m['seq'] as int,
    batterId: m['batter_id'] as String,
    nonStrikerId: (m['non_striker_id'] as String?) ?? '',
    bowlerId: m['bowler_id'] as String,
    runsBat: (m['runs_bat'] as int?) ?? 0,
    extraRuns: (m['extra_runs'] as int?) ?? 0,
    extraType: ExtraType.values.firstWhere(
      (e) => e.name == m['extra_type'],
      orElse: () => ExtraType.none,
    ),
    isWicket: (m['is_wicket'] as int? ?? 0) == 1,
    wicketType: m['wicket_type'] == null
        ? null
        : WicketType.values.firstWhere(
            (e) => e.name == m['wicket_type'],
            orElse: () => WicketType.bowled,
          ),
    dismissedPlayerId: m['dismissed_player_id'] as String?,
    fielderId: m['fielder_id'] as String?,
    details: BallDetails.fromJson(_json(m['details'])),
  );

  /// Human readable, the way a scorecard margin shows it.
  String get display {
    if (!isDelivery) {
      if (countsAsWicket) return 'W';
      return extraRuns > 0 ? 'P$extraRuns' : '';
    }
    final parts = <String>[];
    if (extraType == ExtraType.wide) {
      parts.add(extraRuns > 1 ? '${extraRuns}wd' : 'wd');
    } else if (extraType == ExtraType.noBall) {
      parts.add(runsBat > 0 ? '${runsBat}nb' : 'nb');
    } else if (extraType == ExtraType.bye) {
      parts.add('${extraRuns}b');
    } else if (extraType == ExtraType.legBye) {
      parts.add('${extraRuns}lb');
    } else if (runsBat > 0) {
      parts.add('$runsBat');
    } else {
      if (countsAsWicket) return 'W';
      parts.add('•');
    }
    if (countsAsWicket) parts.add('W');
    return parts.join('+');
  }
}
