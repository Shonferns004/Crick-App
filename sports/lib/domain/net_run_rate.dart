/// Runs and balls of one team over all its league matches.
class RunRateTotals {
  const RunRateTotals({
    this.runsFor = 0,
    this.ballsFor = 0,
    this.runsAgainst = 0,
    this.ballsAgainst = 0,
  });

  final int runsFor;
  final int ballsFor;
  final int runsAgainst;
  final int ballsAgainst;

  /// Runs scored an over minus runs given an over, to three decimals as in
  /// the points table.
  double get netRunRate {
    if (ballsFor == 0 || ballsAgainst == 0) return 0;
    final rate = runsFor * 6 / ballsFor - runsAgainst * 6 / ballsAgainst;
    return (rate * 1000).roundToDouble() / 1000;
  }

  /// With one more match in it.
  RunRateTotals after({
    required int runsFor,
    required int ballsFor,
    required int runsAgainst,
    required int ballsAgainst,
  }) => RunRateTotals(
    runsFor: this.runsFor + runsFor,
    ballsFor: this.ballsFor + ballsFor,
    runsAgainst: this.runsAgainst + runsAgainst,
    ballsAgainst: this.ballsAgainst + ballsAgainst,
  );
}

/// [team] bats first and makes [runs]: the most runs the other side may make
/// for [team] to win and end above [rival]. Null when no win is big enough.
///
/// Both sides count [balls], as an all-out side is charged all its overs.
/// [rivalPlays] says that [rival] is the other side of this match.
int? mostRunsToAllow({
  required RunRateTotals team,
  required RunRateTotals rival,
  required bool rivalPlays,
  required int runs,
  required int balls,
}) {
  for (var allowed = runs - 1; allowed >= 0; allowed--) {
    final ours = team.after(
      runsFor: runs,
      ballsFor: balls,
      runsAgainst: allowed,
      ballsAgainst: balls,
    );
    final theirs = rivalPlays
        ? rival.after(
            runsFor: allowed,
            ballsFor: balls,
            runsAgainst: runs,
            ballsAgainst: balls,
          )
        : rival;
    if (ours.netRunRate > theirs.netRunRate) return allowed;
  }
  return null;
}

/// [team] chases [target]: the most balls it may take to win and end above
/// [rival]. Null when even the first ball is too late.
int? mostBallsToChase({
  required RunRateTotals team,
  required RunRateTotals rival,
  required bool rivalPlays,
  required int target,
  required int balls,
}) {
  for (var used = balls; used >= 1; used--) {
    final ours = team.after(
      runsFor: target,
      ballsFor: used,
      runsAgainst: target - 1,
      ballsAgainst: balls,
    );
    final theirs = rivalPlays
        ? rival.after(
            runsFor: target - 1,
            ballsFor: balls,
            runsAgainst: target,
            ballsAgainst: used,
          )
        : rival;
    if (ours.netRunRate > theirs.netRunRate) return used;
  }
  return null;
}

/// 57 balls are 9.3 overs.
String oversText(int balls) => '${balls ~/ 6}.${balls % 6}';
