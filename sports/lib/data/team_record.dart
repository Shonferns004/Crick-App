import '../domain/scoring_engine.dart';
import 'models.dart';
import 'repository.dart';

/// What a team has done, counted from every scored ball.
class TeamRecord {
  const TeamRecord({
    this.matches = const [],
    this.played = 0,
    this.won = 0,
    this.lost = 0,
    this.tied = 0,
    this.highest,
    this.lowest,
    this.topBatter,
    this.topBowler,
  });

  /// Every match of the team, newest first.
  final List<Match> matches;
  final int played;
  final int won;
  final int lost;
  final int tied;
  final int? highest;
  final int? lowest;

  /// Most runs and most wickets for this team.
  final ({String name, int count})? topBatter;
  final ({String name, int count})? topBowler;

  static Future<TeamRecord> build(CricketRepository repo, String teamId) async {
    const engine = ScoringEngine();
    final names = {
      for (final player in await repo.getPlayers()) player.id: player.name,
    };
    final matches = [
      for (final match in await repo.getMatches(limit: 1 << 30))
        if (match.teamAId == teamId || match.teamBId == teamId) match,
    ];
    final runs = <String, int>{};
    final wickets = <String, int>{};
    final totals = <int>[];
    var played = 0, won = 0, lost = 0, tied = 0;
    for (final match in matches) {
      final squad = await repo.getMatchPlayers(match.id);
      final states = <InningsState>[];
      for (final innings in await repo.getInnings(match.id)) {
        final state = engine.compute(
          innings: innings,
          battingOrder: [
            for (final entry in squad)
              if (entry.teamId == innings.battingTeamId) entry.playerId,
          ],
          events: await repo.getEvents(innings.id),
          oversLimit: match.oversOf(innings.number),
          lastBatter: match.lastBatterBats,
          target: innings.target,
        );
        states.add(state);
        if (innings.battingTeamId == teamId) {
          for (final MapEntry(:key, :value) in state.batters.entries) {
            runs[key] = (runs[key] ?? 0) + value.runs;
          }
          if (match.status == MatchStatus.completed) totals.add(state.runs);
        } else {
          for (final MapEntry(:key, :value) in state.bowlers.entries) {
            wickets[key] = (wickets[key] ?? 0) + value.wickets;
          }
        }
      }
      if (match.status != MatchStatus.completed) continue;
      played++;
      final outcome = MatchOutcome.of(match, states);
      if (outcome == null) continue;
      if (outcome.winnerTeamId == teamId) {
        won++;
      } else if (outcome.winnerTeamId != null) {
        lost++;
      } else {
        tied++;
      }
    }
    ({String name, int count})? best(Map<String, int> of) {
      final top = of.entries.fold<MapEntry<String, int>?>(
        null,
        (best, entry) =>
            best == null || entry.value > best.value ? entry : best,
      );
      return top == null || top.value == 0
          ? null
          : (name: names[top.key] ?? 'Player', count: top.value);
    }

    totals.sort();
    return TeamRecord(
      matches: matches,
      played: played,
      won: won,
      lost: lost,
      tied: tied,
      highest: totals.lastOrNull,
      lowest: totals.firstOrNull,
      topBatter: best(runs),
      topBowler: best(wickets),
    );
  }
}
