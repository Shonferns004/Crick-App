import 'package:actiscore/domain/net_run_rate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const level = RunRateTotals(
    runsFor: 300,
    ballsFor: 240,
    runsAgainst: 300,
    ballsAgainst: 240,
  );
  const ahead = RunRateTotals(
    runsFor: 340,
    ballsFor: 240,
    runsAgainst: 300,
    ballsAgainst: 240,
  );

  test('net run rate as in the table', () {
    expect(level.netRunRate, 0);
    expect(ahead.netRunRate, 1);
    expect(const RunRateTotals().netRunRate, 0);
    expect(oversText(57), '9.3');
  });

  test('batting first: one run more would not be enough', () {
    for (final rivalPlays in [false, true]) {
      final allowed = mostRunsToAllow(
        team: level,
        rival: ahead,
        rivalPlays: rivalPlays,
        runs: 160,
        balls: 120,
      )!;
      (double, double) after(int given) => (
        level
            .after(
              runsFor: 160,
              ballsFor: 120,
              runsAgainst: given,
              ballsAgainst: 120,
            )
            .netRunRate,
        rivalPlays
            ? ahead
                  .after(
                    runsFor: given,
                    ballsFor: 120,
                    runsAgainst: 160,
                    ballsAgainst: 120,
                  )
                  .netRunRate
            : ahead.netRunRate,
      );
      final (ours, theirs) = after(allowed);
      expect(ours, greaterThan(theirs));
      final (less, still) = after(allowed + 1);
      expect(less, lessThanOrEqualTo(still));
    }
    // 60 runs over 60 overs lift the rate by exactly 1.0, which is level only.
    expect(
      mostRunsToAllow(
        team: level,
        rival: ahead,
        rivalPlays: false,
        runs: 160,
        balls: 120,
      ),
      99,
    );
  });

  test('any win, or no win at all', () {
    expect(
      mostRunsToAllow(
        team: ahead,
        rival: level,
        rivalPlays: false,
        runs: 160,
        balls: 120,
      ),
      159,
    );
    expect(
      mostRunsToAllow(
        team: level,
        rival: ahead,
        rivalPlays: false,
        runs: 40,
        balls: 120,
      ),
      isNull,
    );
  });

  test('chasing: one ball later would be too late', () {
    final used = mostBallsToChase(
      team: level,
      rival: ahead,
      rivalPlays: false,
      target: 160,
      balls: 120,
    )!;
    double after(int balls) => level
        .after(
          runsFor: 160,
          ballsFor: balls,
          runsAgainst: 159,
          ballsAgainst: 120,
        )
        .netRunRate;
    expect(used, inInclusiveRange(1, 119));
    expect(after(used), greaterThan(1));
    expect(after(used + 1), lessThanOrEqualTo(1));
    expect(
      mostBallsToChase(
        team: ahead,
        rival: level,
        rivalPlays: true,
        target: 160,
        balls: 120,
      ),
      120,
    );
  });
}
