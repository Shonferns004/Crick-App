import '../domain/scoring_engine.dart';
import 'models.dart';
import 'repository.dart';

/// One innings the signed-in player batted in, rebuilt from the ball log.
class CareerInnings {
  const CareerInnings({
    required this.matchId,
    required this.inningsId,
    required this.matchLabel,
    required this.date,
    required this.tournament,
    required this.venue,
    required this.teamId,
    required this.teamName,
    required this.opponentId,
    required this.opponentName,
    required this.runs,
    required this.balls,
    required this.fours,
    required this.sixes,
    required this.isOut,
    required this.dismissal,
    required this.matchOvers,
    required this.resultText,
    required this.isWin,
    required this.isLoss,
  });

  final String matchId;
  final String inningsId;
  final String matchLabel;
  final DateTime? date;
  final String tournament;
  final String venue;
  final String teamId;
  final String teamName;
  final String opponentId;
  final String opponentName;
  final int runs;
  final int balls;
  final int fours;
  final int sixes;
  final bool isOut;
  final String dismissal;
  final int matchOvers;
  final String resultText;
  final bool isWin;
  final bool isLoss;

  String get scoreText => isOut ? '$runs' : '$runs*';

  String get strikeRateText =>
      balls == 0 ? '—' : ((runs / balls) * 100).toStringAsFixed(0);

  /// Short dismissal label, e.g. "Caught", "Bowled", "Run out".
  String get outLabel {
    if (!isOut) return 'Not out';
    final lower = dismissal.toLowerCase();
    if (lower.startsWith('caught')) return 'Caught';
    if (lower.startsWith('bowled')) return 'Bowled';
    if (lower.startsWith('lbw')) return 'LBW';
    if (lower.startsWith('run out')) return 'Run out';
    if (lower.startsWith('stumped')) return 'Stumped';
    if (lower.startsWith('hit wicket')) return 'Hit wicket';
    return dismissal.isEmpty ? 'Out' : dismissal.split(' (').first;
  }
}

/// One innings of bowling by the player.
class BowlingInnings {
  const BowlingInnings({
    required this.matchId,
    required this.matchLabel,
    required this.date,
    required this.teamName,
    required this.opponentName,
    required this.balls,
    required this.runs,
    required this.wickets,
    required this.maidens,
    required this.fours,
    required this.sixes,
    required this.dotBalls,
    required this.resultText,
  });

  final String matchId;
  final String matchLabel;
  final DateTime? date;
  final String teamName;
  final String opponentName;
  final int balls;
  final int runs;
  final int wickets;
  final int maidens;
  final int fours;
  final int sixes;
  final int dotBalls;
  final String resultText;

  String get oversText => '${balls ~/ 6}.${balls % 6}';

  /// Cricket convention: overs-maidens-runs-wickets.
  String get figures => '$oversText-$maidens-$runs-$wickets';

  String get economyText =>
      balls == 0 ? '—' : (runs / (balls / 6)).toStringAsFixed(2);
}

class BowlingCareer {
  const BowlingCareer({
    required this.innings,
    required this.balls,
    required this.runs,
    required this.wickets,
    required this.maidens,
    required this.dotBalls,
    required this.fours,
    required this.sixes,
    required this.caught,
    required this.bowled,
    required this.lbw,
    required this.stumped,
    required this.bestWickets,
    required this.bestRuns,
    required this.recent,
  });

  final int innings;
  final int balls;
  final int runs;
  final int wickets;
  final int maidens;
  final int dotBalls;
  final int fours;
  final int sixes;
  final int caught;
  final int bowled;
  final int lbw;
  final int stumped;
  final int bestWickets;
  final int bestRuns;
  final List<BowlingInnings> recent;

  bool get hasBowled => innings > 0;

  double get overs => balls / 6;

  String get oversText => '${balls ~/ 6}.${balls % 6}';

  String get economyText =>
      balls == 0 ? '—' : (runs / (balls / 6)).toStringAsFixed(2);

  String get averageText =>
      wickets == 0 ? '—' : (runs / wickets).toStringAsFixed(2);

  String get strikeRateText =>
      wickets == 0 ? '—' : (balls / wickets).toStringAsFixed(1);

  String get bestText => innings == 0 ? '—' : '$bestWickets/$bestRuns';

  static const empty = BowlingCareer(
    innings: 0,
    balls: 0,
    runs: 0,
    wickets: 0,
    maidens: 0,
    dotBalls: 0,
    fours: 0,
    sixes: 0,
    caught: 0,
    bowled: 0,
    lbw: 0,
    stumped: 0,
    bestWickets: 0,
    bestRuns: 0,
    recent: [],
  );
}

/// Career batting totals for the player linked to the account.
class CricketCareer {
  const CricketCareer({
    required this.linkedPlayerId,
    required this.linkedPlayerName,
    required this.matches,
    required this.innings,
    required this.runs,
    required this.balls,
    required this.fours,
    required this.sixes,
    required this.notOuts,
    required this.dismissals,
    required this.highestScore,
    required this.highestNotOut,
    required this.thirties,
    required this.fifties,
    required this.hundreds,
    required this.twoHundreds,
    required this.ducks,
    required this.wins,
    required this.losses,
    required this.recent,
    required this.matchIds,
    required this.winners,
    required this.bowling,
    this.playerIds = const {},
    this.teamOf = const {},
  });

  final String linkedPlayerId;
  final String linkedPlayerName;
  final int matches;
  final int innings;
  final int runs;
  final int balls;
  final int fours;
  final int sixes;
  final int notOuts;
  final int dismissals;
  final int highestScore;
  final bool highestNotOut;
  final int thirties;
  final int fifties;
  final int hundreds;
  final int twoHundreds;
  final int ducks;
  final int wins;
  final int losses;
  final List<CareerInnings> recent;
  final Set<String> matchIds;
  final Map<String, String?> winners;
  final BowlingCareer bowling;

  /// Every player this career counts: one person has one in each team.
  final Set<String> playerIds;

  /// Match id to the team the player was in.
  final Map<String, String> teamOf;

  bool get isLinked => linkedPlayerId.isNotEmpty;

  double get strikeRate => balls == 0 ? 0 : (runs / balls) * 100;

  double? get average => dismissals == 0 ? null : runs / dismissals;

  String get highestText => highestScore == 0 && innings == 0
      ? '—'
      : '$highestScore${highestNotOut ? '*' : ''}';

  String get averageText => average == null ? '—' : average!.toStringAsFixed(2);

  String get strikeRateText => balls == 0 ? '—' : strikeRate.toStringAsFixed(2);

  static const empty = CricketCareer(
    linkedPlayerId: '',
    linkedPlayerName: '',
    matches: 0,
    innings: 0,
    runs: 0,
    balls: 0,
    fours: 0,
    sixes: 0,
    notOuts: 0,
    dismissals: 0,
    highestScore: 0,
    highestNotOut: false,
    thirties: 0,
    fifties: 0,
    hundreds: 0,
    twoHundreds: 0,
    ducks: 0,
    wins: 0,
    losses: 0,
    recent: [],
    matchIds: {},
    winners: {},
    bowling: BowlingCareer.empty,
  );

  /// The career behind a cricket profile as the server gives it: of the linked
  /// player, and of the one the same person has in each other team.
  static Future<CricketCareer> ofProfile({
    required CricketRepository repo,
    required Map<String, dynamic> profile,
    String userName = '',
  }) {
    final linked = profile['playerId']?.toString() ?? '';
    final all = {
      if (profile['playerIds'] case final List<dynamic> ids)
        for (final id in ids) id.toString(),
    };
    return build(
      repo: repo,
      playerId: linked.isEmpty ? all.firstOrNull : linked,
      samePerson: all,
      fallbackName: profile['name']?.toString() ?? userName,
    );
  }

  /// Replays every innings the linked player appears in.
  ///
  /// The repository already holds the full ball log, so this is the same data
  /// the scorecard screen reads. When the account has no linked player we fall
  /// back to an exact name match so existing scorers still see their numbers.
  static Future<CricketCareer> build({
    required CricketRepository repo,
    required String? playerId,
    Set<String> samePerson = const {},
    String fallbackName = '',
  }) async {
    final matches = await repo.getMatches(limit: 1 << 30);
    final teams = {for (final t in await repo.getTeams()) t.id: t};
    final players = {for (final p in await repo.getPlayers()) p.id: p};

    var resolvedId = playerId?.trim() ?? '';
    if (resolvedId.isEmpty && fallbackName.trim().isNotEmpty) {
      final key = fallbackName.trim().toLowerCase();
      for (final player in players.values) {
        if (player.name.trim().toLowerCase() == key) {
          resolvedId = player.id;
          break;
        }
      }
    }
    if (resolvedId.isEmpty) return empty;

    final ids = {resolvedId, ...samePerson};
    final teamOf = <String, String>{};
    const engine = ScoringEngine();
    final collected = <CareerInnings>[];
    final bowlingInnings = <BowlingInnings>[];
    final playedMatchIds = <String>{};
    final winners = <String, String?>{};
    var matchesPlayed = 0;
    var wins = 0;
    var losses = 0;
    var bowlingBalls = 0, bowlingRuns = 0, bowlingWickets = 0;
    var bowlingMaidens = 0, bowlingDots = 0, bowlingFours = 0, bowlingSixes = 0;
    var bowlingCaught = 0,
        bowlingBowled = 0,
        bowlingLbw = 0,
        bowlingStumped = 0;
    var bestBowlerWickets = 0, bestBowlerRuns = 0;

    for (final match in matches) {
      final squad = await repo.getMatchPlayers(match.id);
      final mine = squad.where((entry) => ids.contains(entry.playerId));
      if (mine.isEmpty) continue;
      final myTeamId = mine.first.teamId;
      final myId = mine.first.playerId;
      teamOf[match.id] = myTeamId;
      matchesPlayed++;
      playedMatchIds.add(match.id);

      final inningsList = await repo.getInnings(match.id);
      if (inningsList.isEmpty) continue;

      final states = <InningsState>[];
      for (final innings in inningsList) {
        final battingSquad = squad
            .where((entry) => entry.teamId == innings.battingTeamId)
            .map((entry) => entry.playerId)
            .toList();
        final events = await repo.getEvents(innings.id);
        states.add(
          engine.compute(
            innings: innings,
            battingOrder: battingSquad,
            events: events,
            oversLimit: match.overs,
            target: innings.target,
          ),
        );

        // Bowling: same ball log, filtered to this player as the bowler.
        final delivered = events.where((e) => e.bowlerId == myId);
        if (delivered.isEmpty) continue;
        var bBalls = 0, bRuns = 0, bWkts = 0, bMaidens = 0;
        var bFours = 0, bSixes = 0, bDots = 0;
        var overBalls = 0, overRuns = 0;
        for (final e in delivered) {
          final isWide = e.extraType == ExtraType.wide;
          final isNoBall = e.extraType == ExtraType.noBall;
          final batRuns = (e.extraType == ExtraType.none || isNoBall)
              ? e.runsBat
              : 0;
          final conceded = batRuns + (isWide || isNoBall ? e.extraRuns : 0);
          bRuns += conceded;
          overRuns += conceded;
          if (batRuns == 4) bFours++;
          if (batRuns == 6) bSixes++;
          if (conceded == 0 && !isWide) bDots++;
          if (!isWide && !isNoBall) {
            bBalls++;
            overBalls++;
            if (overBalls == 6) {
              if (overRuns == 0) bMaidens++;
              overBalls = 0;
              overRuns = 0;
            }
          }
          if (e.isWicket) {
            if (e.wicketType?.creditedToBowler == true) bWkts++;
            switch (e.wicketType) {
              case WicketType.caught:
                bowlingCaught++;
              case WicketType.bowled:
                bowlingBowled++;
              case WicketType.lbw:
                bowlingLbw++;
              case WicketType.stumped:
                bowlingStumped++;
              default:
                break;
            }
          }
        }
        bowlingInnings.add(
          BowlingInnings(
            matchId: match.id,
            matchLabel: match.tournament.isEmpty
                ? 'Individual Match'
                : match.tournament,
            date: match.createdAt,
            teamName: teams[innings.bowlingTeamId]?.name ?? 'My team',
            opponentName: teams[innings.battingTeamId]?.name ?? 'Opponent',
            balls: bBalls,
            runs: bRuns,
            wickets: bWkts,
            maidens: bMaidens,
            fours: bFours,
            sixes: bSixes,
            dotBalls: bDots,
            resultText: match.resultText,
          ),
        );
        bowlingBalls += bBalls;
        bowlingRuns += bRuns;
        bowlingWickets += bWkts;
        bowlingMaidens += bMaidens;
        bowlingDots += bDots;
        bowlingFours += bFours;
        bowlingSixes += bSixes;
        if (bWkts > bestBowlerWickets ||
            (bWkts == bestBowlerWickets && bRuns < bestBowlerRuns)) {
          bestBowlerWickets = bWkts;
          bestBowlerRuns = bRuns;
        }
      }

      String? winnerId;
      if (match.status == MatchStatus.completed && states.length >= 2) {
        final first = states.first;
        final last = states.last;
        if (last.runs > first.runs) {
          winnerId = last.innings.battingTeamId;
        } else if (first.runs > last.runs) {
          winnerId = first.innings.battingTeamId;
        }
      }
      final isWin = winnerId != null && winnerId == myTeamId;
      final isLoss = winnerId != null && winnerId != myTeamId;
      if (match.status == MatchStatus.completed && states.length >= 2) {
        winners[match.id] = winnerId;
      }
      if (isWin) wins++;
      if (isLoss) losses++;

      for (final state in states) {
        if (state.innings.battingTeamId != myTeamId) continue;
        final stat = state.batters[myId];
        if (stat == null || !stat.hasBatted) continue;
        final opponentId = state.innings.bowlingTeamId;
        collected.add(
          CareerInnings(
            matchId: match.id,
            inningsId: state.innings.id,
            matchLabel: match.tournament.isEmpty
                ? 'Individual Match'
                : match.tournament,
            date: match.createdAt,
            tournament: match.tournament,
            venue: match.venue,
            teamId: myTeamId,
            teamName: teams[myTeamId]?.name ?? 'My team',
            opponentId: opponentId,
            opponentName: teams[opponentId]?.name ?? 'Opponent',
            runs: stat.runs,
            balls: stat.balls,
            fours: stat.fours,
            sixes: stat.sixes,
            isOut: stat.isOut,
            dismissal: stat.dismissal,
            matchOvers: match.overs,
            resultText: match.resultText,
            isWin: isWin,
            isLoss: isLoss,
          ),
        );
      }
    }

    collected.sort((a, b) {
      final ad = a.date ?? DateTime(0);
      final bd = b.date ?? DateTime(0);
      return bd.compareTo(ad);
    });

    var runs = 0, balls = 0, fours = 0, sixes = 0, notOuts = 0, dismissals = 0;
    var thirties = 0, fifties = 0, hundreds = 0, twoHundreds = 0, ducks = 0;
    var highest = 0;
    var highestNotOut = false;

    for (final item in collected) {
      runs += item.runs;
      balls += item.balls;
      fours += item.fours;
      sixes += item.sixes;
      if (item.isOut) {
        dismissals++;
        if (item.runs == 0) ducks++;
      } else {
        notOuts++;
      }
      if (item.runs >= 200) {
        twoHundreds++;
      } else if (item.runs >= 100) {
        hundreds++;
      } else if (item.runs >= 50) {
        fifties++;
      } else if (item.runs >= 30) {
        thirties++;
      }
      if (item.runs > highest) {
        highest = item.runs;
        highestNotOut = !item.isOut;
      }
    }

    return CricketCareer(
      linkedPlayerId: resolvedId,
      linkedPlayerName: players[resolvedId]?.name ?? fallbackName,
      matches: matchesPlayed,
      innings: collected.length,
      runs: runs,
      balls: balls,
      fours: fours,
      sixes: sixes,
      notOuts: notOuts,
      dismissals: dismissals,
      highestScore: highest,
      highestNotOut: highestNotOut,
      thirties: thirties,
      fifties: fifties,
      hundreds: hundreds,
      twoHundreds: twoHundreds,
      ducks: ducks,
      wins: wins,
      losses: losses,
      recent: collected,
      matchIds: playedMatchIds,
      winners: winners,
      playerIds: ids,
      teamOf: teamOf,
      bowling: BowlingCareer(
        innings: bowlingInnings.length,
        balls: bowlingBalls,
        runs: bowlingRuns,
        wickets: bowlingWickets,
        maidens: bowlingMaidens,
        dotBalls: bowlingDots,
        fours: bowlingFours,
        sixes: bowlingSixes,
        caught: bowlingCaught,
        bowled: bowlingBowled,
        lbw: bowlingLbw,
        stumped: bowlingStumped,
        bestWickets: bestBowlerWickets,
        bestRuns: bestBowlerRuns,
        recent: bowlingInnings,
      ),
    );
  }
}
