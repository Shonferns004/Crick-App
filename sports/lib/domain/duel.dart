import '../data/cricket_career.dart';
import '../data/models.dart';
import '../data/repository.dart';

/// The runs a ball counts for its batter.
int runsOffBat(BallEvent ball) =>
    ball.extraType == ExtraType.none || ball.extraType == ExtraType.noBall
    ? ball.runsBat
    : 0;

/// What one player did against the bowling of another, in all matches.
class Duel {
  const Duel({required this.runs, required this.balls, required this.outs});

  final int runs;
  final int balls;
  final int outs;

  String get text => '$runs ($balls)${outs == 0 ? '' : ' · out $outs×'}';

  static Future<Duel> between(
    CricketRepository repo, {
    required CricketCareer batter,
    required CricketCareer bowler,
  }) async {
    final batters = {batter.linkedPlayerId, ...batter.playerIds};
    final bowlers = {bowler.linkedPlayerId, ...bowler.playerIds};
    var runs = 0, balls = 0, outs = 0;
    for (final matchId in batter.matchIds.intersection(bowler.matchIds)) {
      for (final innings in await repo.getInnings(matchId)) {
        for (final ball in await repo.getEvents(innings.id)) {
          if (!batters.contains(ball.batterId) ||
              !bowlers.contains(ball.bowlerId)) {
            continue;
          }
          runs += runsOffBat(ball);
          if (ball.extraType != ExtraType.wide) balls++;
          if (ball.countsAsWicket &&
              (ball.wicketType?.creditedToBowler ?? false)) {
            outs++;
          }
        }
      }
    }
    return Duel(runs: runs, balls: balls, outs: outs);
  }
}
