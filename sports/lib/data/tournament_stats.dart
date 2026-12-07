import '../domain/scoring_engine.dart';
import 'models.dart';
import 'repository.dart';

class TeamStanding {
  const TeamStanding({
    required this.teamId,
    required this.teamName,
    required this.played,
    required this.won,
    required this.lost,
    required this.tied,
    required this.points,
    required this.runsFor,
    required this.ballsFaced,
    required this.runsAgainst,
    required this.ballsBowled,
  });

  final String teamId;
  final String teamName;
  final int played;
  final int won;
  final int lost;
  final int tied;
  final int points;
  final int runsFor;
  final int ballsFaced;
  final int runsAgainst;
  final int ballsBowled;

  double get netRunRate {
    final forRate = ballsFaced == 0 ? 0.0 : runsFor / (ballsFaced / 6);
    final againstRate = ballsBowled == 0
        ? 0.0
        : runsAgainst / (ballsBowled / 6);
    return forRate - againstRate;
  }

  String get nrrText {
    final value = netRunRate;
    final sign = value >= 0 ? '+' : '';
    return '$sign${value.toStringAsFixed(3)}';
  }
}

class TournamentPlayerLine {
  const TournamentPlayerLine({
    required this.playerId,
    required this.name,
    required this.innings,
    required this.runs,
    required this.balls,
    required this.fours,
    required this.sixes,
    required this.notOuts,
    required this.fifties,
    required this.hundreds,
    required this.wickets,
    required this.runsConceded,
    required this.ballsBowled,
    required this.catches,
  });

  final String playerId;
  final String name;
  final int innings;
  final int runs;
  final int balls;
  final int fours;
  final int sixes;
  final int notOuts;
  final int fifties;
  final int hundreds;
  final int wickets;
  final int runsConceded;
  final int ballsBowled;
  final int catches;

  String get strikeRateText =>
      balls == 0 ? 'â€”' : ((runs / balls) * 100).toStringAsFixed(1);

  String get economyText => ballsBowled == 0
      ? 'â€”'
      : (runsConceded / (ballsBowled / 6)).toStringAsFixed(2);
}

class TournamentStats {
  const TournamentStats({
    required this.standings,
    required this.players,
    required this.matchesPlayed,
    required this.innings,
    required this.runs,
    required this.wickets,
    required this.balls,
    required this.extras,
    required this.fours,
    required this.sixes,
    required this.fifties,
    required this.hundreds,
    required this.catches,
  });

  final List<TeamStanding> standings;
  final List<TournamentPlayerLine> players;
  final int matchesPlayed;
  final int innings;
  final int runs;
  final int wickets;
  final int balls;
  final int extras;
  final int fours;
  final int sixes;
  final int fifties;
  final int hundreds;
  final int catches;

  List<TournamentPlayerLine> get topBatting => [...players]
    ..sort((a, b) {
      final byRuns = b.runs.compareTo(a.runs);
      return byRuns != 0 ? byRuns : a.balls.compareTo(b.balls);
    });

  List<TournamentPlayerLine> get topBowling => [...players]
    ..sort((a, b) {
      final byWickets = b.wickets.compareTo(a.wickets);
      return byWickets != 0
          ? byWickets
          : a.runsConceded.compareTo(b.runsConceded);
    });

  static const empty = TournamentStats(
    standings: [],
    players: [],
    matchesPlayed: 0,
    innings: 0,
    runs: 0,
    wickets: 0,
    balls: 0,
    extras: 0,
    fours: 0,
    sixes: 0,
    fifties: 0,
    hundreds: 0,
    catches: 0,
  );

  /// Replays every match of the tournament once and derives standings,
  /// leaderboards and aggregate stats from the same ball log.
  static Future<TournamentStats> build(
    CricketRepository repo,
    List<Match> matches,
  ) async {
    final teams = {for (final t in await repo.getTeams()) t.id: t};
    final players = {for (final p in await repo.getPlayers()) p.id: p};
    const engine = ScoringEngine();

    final standings = <String, _StandingDraft>{};
    final lines = <String, _PlayerDraft>{};

    _StandingDraft standing(String id) => standings.putIfAbsent(
      id,
      () => _StandingDraft(teamId: id, name: teams[id]?.name ?? 'Team'),
    );

    _PlayerDraft line(String id) => lines.putIfAbsent(
      id,
      () => _PlayerDraft(playerId: id, name: players[id]?.name ?? id),
    );

    var totalRuns = 0;
    var totalWickets = 0;
    var totalBalls = 0;
    var totalExtras = 0;
    var totalFours = 0;
    var totalSixes = 0;
    var totalFifties = 0;
    var totalHundreds = 0;
    var totalCatches = 0;
    var inningsCount = 0;
    var matchesPlayed = 0;

    for (final match in matches) {
      final inningsList = await repo.getInnings(match.id);
      if (inningsList.isEmpty) continue;
      matchesPlayed++;

      final squad = await repo.getMatchPlayers(match.id);
      final states = <InningsState>[];
      for (final innings in inningsList) {
        inningsCount++;
        final order = squad
            .where((entry) => entry.teamId == innings.battingTeamId)
            .map((entry) => entry.playerId)
            .toList();
        final events = await repo.getEvents(innings.id);
        final state = engine.compute(
          innings: innings,
          battingOrder: order,
          events: events,
          oversLimit: match.overs,
          target: innings.target,
        );
        states.add(state);

        totalRuns += state.runs;
        totalWickets += state.wickets;
        totalBalls += state.legalBalls;
        totalExtras +=
            state.extrasWide +
            state.extrasNoBall +
            state.extrasBye +
            state.extrasLegBye +
            state.extrasPenalty;

        for (final stat in state.batters.values) {
          if (!stat.hasBatted) continue;
          final draft = line(stat.playerId);
          draft.innings++;
          draft.runs += stat.runs;
          draft.balls += stat.balls;
          draft.fours += stat.fours;
          draft.sixes += stat.sixes;
          totalFours += stat.fours;
          totalSixes += stat.sixes;
          if (stat.isOut) {
            draft.outs++;
          } else {
            draft.notOuts++;
          }
          if (stat.runs >= 100) {
            draft.hundreds++;
            totalHundreds++;
          } else if (stat.runs >= 50) {
            draft.fifties++;
            totalFifties++;
          }
          if (stat.runs > draft.highest) draft.highest = stat.runs;
        }

        for (final event in events) {
          final bowler = line(event.bowlerId);
          final isWide = event.extraType == ExtraType.wide;
          final isNoBall = event.extraType == ExtraType.noBall;
          final batRuns = (event.extraType == ExtraType.none || isNoBall)
              ? event.runsBat
              : 0;
          final conceded = batRuns + (isWide || isNoBall ? event.extraRuns : 0);
          bowler.runsConceded += conceded;
          if (!isWide && !isNoBall) bowler.ballsBowled++;
          if (event.isWicket && event.wicketType?.creditedToBowler == true) {
            bowler.wickets++;
          }
          if (event.isWicket && event.wicketType == WicketType.caught) {
            final fielder = event.fielderId;
            if (fielder != null && fielder.isNotEmpty) {
              line(fielder).catches++;
              totalCatches++;
            }
          }
        }
      }

      if (match.status != MatchStatus.completed || states.length < 2) {
        continue;
      }
      final first = states.first;
      final last = states.last;
      final firstTeam = first.innings.battingTeamId;
      final lastTeam = last.innings.battingTeamId;

      final firstDraft = standing(firstTeam)..played += 1;
      final lastDraft = standing(lastTeam)..played += 1;

      firstDraft.runsFor += first.runs;
      firstDraft.ballsFaced += first.legalBalls;
      firstDraft.runsAgainst += last.runs;
      firstDraft.ballsBowled += last.legalBalls;
      lastDraft.runsFor += last.runs;
      lastDraft.ballsFaced += last.legalBalls;
      lastDraft.runsAgainst += first.runs;
      lastDraft.ballsBowled += first.legalBalls;

      if (last.runs > first.runs) {
        lastDraft.won += 1;
        lastDraft.points += 2;
        firstDraft.lost += 1;
      } else if (first.runs > last.runs) {
        firstDraft.won += 1;
        firstDraft.points += 2;
        lastDraft.lost += 1;
      } else {
        firstDraft.tied += 1;
        lastDraft.tied += 1;
        firstDraft.points += 1;
        lastDraft.points += 1;
      }
    }

    final table = standings.values.map((draft) => draft.build()).toList()
      ..sort((a, b) {
        final byPoints = b.points.compareTo(a.points);
        if (byPoints != 0) return byPoints;
        return b.netRunRate.compareTo(a.netRunRate);
      });

    return TournamentStats(
      standings: table,
      players: lines.values.map((draft) => draft.build()).toList(),
      matchesPlayed: matchesPlayed,
      innings: inningsCount,
      runs: totalRuns,
      wickets: totalWickets,
      balls: totalBalls,
      extras: totalExtras,
      fours: totalFours,
      sixes: totalSixes,
      fifties: totalFifties,
      hundreds: totalHundreds,
      catches: totalCatches,
    );
  }
}

class _StandingDraft {
  _StandingDraft({required this.teamId, required this.name});

  final String teamId;
  final String name;
  int played = 0, won = 0, lost = 0, tied = 0, points = 0;
  int runsFor = 0, ballsFaced = 0, runsAgainst = 0, ballsBowled = 0;

  TeamStanding build() => TeamStanding(
    teamId: teamId,
    teamName: name,
    played: played,
    won: won,
    lost: lost,
    tied: tied,
    points: points,
    runsFor: runsFor,
    ballsFaced: ballsFaced,
    runsAgainst: runsAgainst,
    ballsBowled: ballsBowled,
  );
}

class _PlayerDraft {
  _PlayerDraft({required this.playerId, required this.name});

  final String playerId;
  final String name;
  int innings = 0, runs = 0, balls = 0, fours = 0, sixes = 0;
  int notOuts = 0, outs = 0, fifties = 0, hundreds = 0, highest = 0;
  int wickets = 0, runsConceded = 0, ballsBowled = 0, catches = 0;

  TournamentPlayerLine build() => TournamentPlayerLine(
    playerId: playerId,
    name: name,
    innings: innings,
    runs: runs,
    balls: balls,
    fours: fours,
    sixes: sixes,
    notOuts: notOuts,
    fifties: fifties,
    hundreds: hundreds,
    wickets: wickets,
    runsConceded: runsConceded,
    ballsBowled: ballsBowled,
    catches: catches,
  );
}
