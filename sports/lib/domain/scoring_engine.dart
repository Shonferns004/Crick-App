import '../data/models.dart';

/// ---------------------------------------------------------------------------
/// The scoring engine. Pure functions, no Flutter, no database.
///
/// Everything is derived by replaying the ball events from scratch. That makes
/// undo trivial (drop the last event, replay) and makes the whole thing unit
/// testable, which is exactly how the app we studied does it — local first,
/// server sync later.
/// ---------------------------------------------------------------------------

class BatterStat {
  BatterStat({
    required this.playerId,
    required this.battingOrder,
    this.runs = 0,
    this.balls = 0,
    this.fours = 0,
    this.sixes = 0,
    this.isOut = false,
    this.retiredHurt = false,
    this.dismissal = '',
    this.atCrease = false,
  });

  final String playerId;
  final int battingOrder;
  int runs;
  int balls;
  int fours;
  int sixes;
  bool isOut;

  /// Left the field hurt. Not out, and back again if nobody else is left.
  bool retiredHurt;
  String dismissal;
  bool atCrease;

  bool get hasBatted => balls > 0 || atCrease || isOut || retiredHurt;

  double get strikeRate => balls == 0 ? 0 : (runs / balls) * 100;
}

class BowlerStat {
  BowlerStat({required this.playerId});

  final String playerId;
  int balls = 0;
  int runs = 0;
  int wickets = 0;
  int maidens = 0;
  int wides = 0;
  int noBalls = 0;

  String get oversText => '${balls ~/ 6}.${balls % 6}';

  double get economy => balls == 0 ? 0 : runs / (balls / 6);
}

class FallOfWicket {
  const FallOfWicket({
    required this.score,
    required this.wicket,
    required this.overText,
    required this.playerId,
  });
  final int score;
  final int wicket;
  final String overText;
  final String playerId;
}

/// Runs added by one pair of batters between two wickets.
class Partnership {
  Partnership({required this.wicket, required this.startScore});

  /// Which wicket this stand is for: 1 is the opening pair.
  final int wicket;

  /// Team score when the pair came together.
  final int startScore;

  /// The pair, in the order they were first seen together.
  final List<String> batterIds = [];
  final Map<String, int> batterRuns = {};
  final Map<String, int> batterBalls = {};

  /// Everything the team scored during the stand, extras included.
  int runs = 0;

  /// Legal deliveries, matching [InningsState.partnershipBalls].
  int balls = 0;

  /// Null while the pair has not been separated by a wicket.
  String? dismissedPlayerId;
  bool isBroken = false;

  int get extras =>
      runs - batterRuns.values.fold<int>(0, (sum, value) => sum + value);

  double get runRate => balls == 0 ? 0 : runs / (balls / 6);

  /// Adds the pair for a delivery. False when somebody new is at the crease
  /// and this stand already has its two batters.
  bool _accepts(String strikerId, String nonStrikerId) {
    final fresh = <String>{strikerId, nonStrikerId}
      ..removeWhere((id) => id.isEmpty || batterIds.contains(id));
    if (batterIds.length + fresh.length > 2) return false;
    batterIds.addAll(fresh);
    return true;
  }
}

class InningsState {
  InningsState({
    required this.innings,
    required this.batters,
    required this.bowlers,
    required this.strikerId,
    required this.nonStrikerId,
    required this.bowlerId,
    required this.runs,
    required this.wickets,
    required this.legalBalls,
    required this.extrasWide,
    required this.extrasNoBall,
    required this.extrasBye,
    required this.extrasLegBye,
    required this.extrasPenalty,
    required this.fallOfWickets,
    required this.isComplete,
    required this.completionReason,
    required this.partnershipRuns,
    required this.partnershipBalls,
    required this.oversLimit,
    this.target,
    this.yetToBat = const [],
    this.partnerships = const [],
  });

  final Innings innings;
  final Map<String, BatterStat> batters;
  final Map<String, BowlerStat> bowlers;
  final String? strikerId;
  final String? nonStrikerId;
  final String? bowlerId;
  final int runs;
  final int wickets;
  final int legalBalls;
  final int extrasWide;
  final int extrasNoBall;
  final int extrasBye;
  final int extrasLegBye;
  final int extrasPenalty;
  final List<FallOfWicket> fallOfWickets;
  final bool isComplete;
  final String completionReason;
  final int partnershipRuns;
  final int partnershipBalls;
  final int oversLimit;
  final int? target;
  final List<String> yetToBat;

  /// Every stand of the innings in order, the current one last.
  final List<Partnership> partnerships;

  int get extrasTotal =>
      extrasWide + extrasNoBall + extrasBye + extrasLegBye + extrasPenalty;

  String get oversText => '${legalBalls ~/ 6}.${legalBalls % 6}';

  int get ballsRemaining => (oversLimit * 6) - legalBalls;

  double get runRate => legalBalls == 0 ? 0 : runs / (legalBalls / 6);

  double? get requiredRate {
    if (target == null) return null;
    final need = target! - runs;
    if (need <= 0) return 0;
    if (ballsRemaining <= 0) return null;
    return need / (ballsRemaining / 6);
  }

  int? get runsNeeded =>
      target == null ? null : (target! - runs).clamp(0, 9999);

  BatterStat? get striker => strikerId == null ? null : batters[strikerId];
  BatterStat? get nonStriker =>
      nonStrikerId == null ? null : batters[nonStrikerId];
  BowlerStat? get currentBowler => bowlerId == null ? null : bowlers[bowlerId];
}

/// Balls of the over in progress. A finished over stays until the next ball.
List<BallEvent> ballsOfThisOver(List<BallEvent> events) {
  final over = <BallEvent>[];
  var legal = 0;
  for (final event in events) {
    if (legal == 6) {
      over.clear();
      legal = 0;
    }
    over.add(event);
    if (event.isLegalDelivery) legal++;
  }
  return over;
}

class ScoringEngine {
  const ScoringEngine();

  /// Replay [events] (already ordered by seq) for one innings.
  InningsState compute({
    required Innings innings,
    required List<String> battingOrder,
    required List<BallEvent> events,
    required int oversLimit,
    int? target,
  }) {
    final batters = <String, BatterStat>{};
    for (var i = 0; i < battingOrder.length; i++) {
      batters[battingOrder[i]] = BatterStat(
        playerId: battingOrder[i],
        battingOrder: i,
      );
    }
    final bowlers = <String, BowlerStat>{};
    final fow = <FallOfWicket>[];
    final partnerships = <Partnership>[];

    var runs = 0;
    var wickets = 0;
    var legalBalls = 0;
    var wides = 0, noBalls = 0, byes = 0, legByes = 0, penalty = 0;
    String? strikerId;
    String? nonStrikerId;
    String? bowlerId;
    var partnershipRuns = 0;
    var partnershipBalls = 0;
    var isComplete = false;
    var completionReason = '';

    // Runs charged to the bowler of the current over, for maiden calculation.
    var overConceded = 0;
    var overBalls = 0;
    var overBowlerId = '';

    // The next one in the order who has not batted. When there is nobody, a
    // batter who retired hurt earlier returns. Null when the side has run out.
    String? takeNextBatter({String? leaving}) {
      final free = battingOrder.map((id) => batters[id]!).where(
        (b) => b.playerId != leaving && !b.isOut && !b.atCrease,
      );
      final next =
          free.where((b) => b.balls == 0 && !b.retiredHurt).firstOrNull ??
          free.firstOrNull;
      next?.atCrease = true;
      return next?.playerId;
    }

    strikerId = takeNextBatter();
    nonStrikerId = takeNextBatter();

    for (final e in events) {
      if (isComplete) break;

      // Trust the recorded striker: it is what the user saw on screen.
      strikerId = e.batterId;
      nonStrikerId = e.nonStrikerId;
      bowlerId = e.bowlerId;

      final striker = batters[e.batterId];
      final nonStriker = batters[e.nonStrikerId];
      for (final batter in batters.values) {
        batter.atCrease = batter == striker || batter == nonStriker;
        if (batter.atCrease && batter.retiredHurt) {
          batter.retiredHurt = false;
          batter.dismissal = '';
        }
      }

      final bowler = bowlers.putIfAbsent(
        e.bowlerId,
        () => BowlerStat(playerId: e.bowlerId),
      );

      // A maiden needs all six balls from one bowler.
      if (e.bowlerId != overBowlerId) {
        overBowlerId = e.bowlerId;
        overConceded = 0;
        overBalls = 0;
      }
      final concededBefore = bowler.runs;

      final isWide = e.extraType == ExtraType.wide;
      final isNoBall = e.extraType == ExtraType.noBall;

      // Contract: extraRuns is the TOTAL extra awarded, penalty included.
      // A plain wide is extraRuns == 1, a plain no-ball is extraRuns == 1.
      final batRuns = (e.extraType == ExtraType.none || isNoBall)
          ? e.runsBat
          : 0;
      final extras = e.extraRuns;
      final total = batRuns + extras;

      // A wicket closes the stand; so does a batter being swapped without one.
      var stand = partnerships.isEmpty ? null : partnerships.last;
      if (stand == null ||
          stand.isBroken ||
          !stand._accepts(e.batterId, e.nonStrikerId)) {
        stand = Partnership(wicket: wickets + 1, startScore: runs)
          .._accepts(e.batterId, e.nonStrikerId);
        partnerships.add(stand);
      }
      stand.runs += total;
      stand.batterRuns[e.batterId] =
          (stand.batterRuns[e.batterId] ?? 0) + batRuns;
      if (!isWide) {
        stand.batterBalls[e.batterId] =
            (stand.batterBalls[e.batterId] ?? 0) + 1;
      }

      runs += total;
      partnershipRuns += total;

      // Batter bookkeeping.
      if (striker != null) {
        striker.runs += batRuns;
        if (!isWide) striker.balls += 1;
        if (batRuns == 4) striker.fours += 1;
        if (batRuns == 6) striker.sixes += 1;
      }

      // Bowler bookkeeping: byes, leg byes and penalty runs are not charged.
      switch (e.extraType) {
        case ExtraType.wide:
          wides += extras;
          bowler.wides += 1;
          bowler.runs += extras;
        case ExtraType.noBall:
          noBalls += extras;
          bowler.noBalls += 1;
          bowler.runs += batRuns + extras;
        case ExtraType.bye:
          byes += extras;
          bowler.runs += batRuns;
        case ExtraType.legBye:
          legByes += extras;
          bowler.runs += batRuns;
        case ExtraType.penalty:
          penalty += extras;
        case ExtraType.none:
          bowler.runs += batRuns;
      }

      // Legal delivery accounting.
      final legal = e.isLegalDelivery;
      if (legal) {
        legalBalls += 1;
        bowler.balls += 1;
        partnershipBalls += 1;
        stand.balls += 1;
        overBalls += 1;
      }
      overConceded += bowler.runs - concededBefore;

      // Wicket, or a batter who retires hurt: both bring in the next batter.
      if (e.isWicket) {
        final isOut = e.countsAsWicket;
        if (isOut) wickets += 1;
        final dismissedId = e.dismissedPlayerId ?? e.batterId;
        stand.isBroken = true;
        stand.dismissedPlayerId = dismissedId;
        final dismissed = batters[dismissedId];
        if (dismissed != null) {
          dismissed.isOut = isOut;
          dismissed.retiredHurt = !isOut;
          dismissed.atCrease = false;
          dismissed.dismissal = _dismissalText(e);
          if (isOut) {
            fow.add(
              FallOfWicket(
                score: runs,
                wicket: wickets,
                overText: oversOf(legalBalls),
                playerId: dismissedId,
              ),
            );
          }
        }
        if (e.wicketType != null && e.wicketType!.creditedToBowler)
          bowler.wickets += 1;
        partnershipRuns = 0;
        partnershipBalls = 0;

        // New batter takes the dismissed batter's end.
        final incoming = takeNextBatter(leaving: dismissedId);
        if (dismissedId == strikerId) {
          strikerId = incoming;
        } else {
          nonStrikerId = incoming;
        }
      }

      // Batters change ends when they ran an odd number.
      if (e.runsRun.isOdd) {
        final tmp = strikerId;
        strikerId = nonStrikerId;
        nonStrikerId = tmp;
      }

      // End of over: swap ends, bowler changes next over.
      if (legal && legalBalls % 6 == 0) {
        final tmp = strikerId;
        strikerId = nonStrikerId;
        nonStrikerId = tmp;
        if (overBalls == 6 && overConceded == 0) bowler.maidens += 1;
        overConceded = 0;
        overBalls = 0;
      }

      // Innings completion checks.
      final allOut =
          wickets >= battingOrder.length - 1 ||
          strikerId == null ||
          nonStrikerId == null;
      if (target != null && runs >= target) {
        isComplete = true;
        completionReason = 'target';
      } else if (allOut) {
        isComplete = true;
        completionReason = 'all out';
      } else if (legalBalls >= oversLimit * 6) {
        isComplete = true;
        completionReason = 'overs';
      }
    }

    final yetToBat = battingOrder
        .where((id) => !(batters[id]?.hasBatted ?? false))
        .toList();

    if (strikerId != null) batters[strikerId]?.atCrease = true;
    if (nonStrikerId != null) batters[nonStrikerId]?.atCrease = true;
    if (strikerId != null && strikerId == nonStrikerId) nonStrikerId = null;

    return InningsState(
      innings: innings,
      batters: batters,
      bowlers: bowlers,
      strikerId: strikerId,
      nonStrikerId: nonStrikerId,
      bowlerId: bowlerId,
      runs: runs,
      wickets: wickets,
      legalBalls: legalBalls,
      extrasWide: wides,
      extrasNoBall: noBalls,
      extrasBye: byes,
      extrasLegBye: legByes,
      extrasPenalty: penalty,
      fallOfWickets: fow,
      isComplete: isComplete,
      completionReason: completionReason,
      partnershipRuns: partnershipRuns,
      partnershipBalls: partnershipBalls,
      oversLimit: oversLimit,
      target: target,
      yetToBat: yetToBat,
      partnerships: partnerships,
    );
  }

  String _dismissalText(BallEvent e) {
    final type = e.wicketType?.label ?? 'Out';
    if (e.fielderId == null) return type;
    return '$type (${e.fielderId})';
  }

  static String oversOf(int legalBalls) =>
      '${legalBalls ~/ 6}.${legalBalls % 6}';
}

/// Result of both innings, plus the margin in words.
class MatchOutcome {
  const MatchOutcome({
    required this.resultText,
    required this.winnerTeamId,
    required this.isTie,
  });
  final String resultText;
  final String? winnerTeamId;
  final bool isTie;
}
