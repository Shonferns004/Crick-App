import '../domain/scoring_engine.dart';
import 'models.dart';
import 'repository.dart';

/// One innings the signed-in player batted in, rebuilt from the ball log.
class CareerInnings {
  const CareerInnings({
    required this.matchId,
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
    required this.matchOvers,
    required this.resultText,
    required this.isWin,
    required this.isLoss,
  });

  final String matchId;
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
  final int matchOvers;
  final String resultText;
  final bool isWin;
  final bool isLoss;

  String get scoreText => isOut ? '$runs' : '$runs*';

  String get strikeRateText =>
      balls == 0 ? '—' : ((runs / balls) * 100).toStringAsFixed(0);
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
  );

  /// Replays every innings the linked player appears in.
  ///
  /// The repository already holds the full ball log, so this is the same data
  /// the scorecard screen reads. When the account has no linked player we fall
  /// back to an exact name match so existing scorers still see their numbers.
  static Future<CricketCareer> build({
    required CricketRepository repo,
    required String? playerId,
    String fallbackName = '',
  }) async {
    final matches = await repo.getMatches();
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

    const engine = ScoringEngine();
    final collected = <CareerInnings>[];
    final playedMatchIds = <String>{};
    final winners = <String, String?>{};
    var matchesPlayed = 0;
    var wins = 0;
    var losses = 0;

    for (final match in matches) {
      final squad = await repo.getMatchPlayers(match.id);
      final mine = squad.where((entry) => entry.playerId == resolvedId);
      if (mine.isEmpty) continue;
      final myTeamId = mine.first.teamId;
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
        final stat = state.batters[resolvedId];
        if (stat == null || !stat.hasBatted) continue;
        final opponentId = state.innings.bowlingTeamId;
        collected.add(
          CareerInnings(
            matchId: match.id,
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
    );
  }
}
