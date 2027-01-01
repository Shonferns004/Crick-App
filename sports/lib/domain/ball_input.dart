import '../data/match_details.dart';
import '../data/models.dart';

/// One ball the way the scorer enters it: what happened, without who was there.
class BallInput {
  const BallInput({
    this.runsBat = 0,
    this.extraRuns = 0,
    this.extraType = ExtraType.none,
    this.wicketType,
    this.dismissedId,
    this.fielderId,
    this.details = BallDetails.none,
  });

  /// Runs off the bat. With [ran] a four or six is no boundary.
  factory BallInput.runs(int runs, {bool ran = false}) => BallInput(
    runsBat: runs,
    details: ran && (runs == 4 || runs == 6)
        ? const BallDetails(ran: true)
        : BallDetails.none,
  );

  /// A wide, and the runs taken besides what the wide itself gives.
  factory BallInput.wide(int more, MatchRules rules) => BallInput(
    extraType: ExtraType.wide,
    extraRuns: rules.wideRuns + more,
    details: BallDetails(counts: rules.wideCounts, given: rules.wideRuns),
  );

  /// A no-ball. The other runs came off the bat, or were byes or leg byes when
  /// [via] says so.
  factory BallInput.noBall(
    int more,
    MatchRules rules, {
    bool boundary = false,
    String? via,
  }) => BallInput(
    extraType: ExtraType.noBall,
    runsBat: via == null ? more : 0,
    extraRuns: rules.noBallRuns + (via == null ? 0 : more),
    details: BallDetails(
      counts: rules.noBallCounts,
      given: rules.noBallRuns,
      via: via,
      ran: via == null && !boundary && (more == 4 || more == 6),
    ),
  );

  factory BallInput.byes(int runs, {bool leg = false}) => BallInput(
    extraType: leg ? ExtraType.legBye : ExtraType.bye,
    extraRuns: runs,
  );

  /// A batter leaves between two balls: no ball was bowled.
  static const noDelivery = BallInput(extraType: ExtraType.penalty);

  final int runsBat;
  final int extraRuns;
  final ExtraType extraType;
  final WicketType? wicketType;
  final String? dismissedId;
  final String? fielderId;
  final BallDetails details;

  /// The same ball, and a batter is out on it.
  BallInput out(
    WicketType type,
    String dismissedId, {
    String? fielderId,
    String? how,
    bool brilliant = false,
  }) => BallInput(
    runsBat: runsBat,
    extraRuns: extraRuns,
    extraType: extraType,
    wicketType: type,
    dismissedId: dismissedId,
    fielderId: fielderId,
    details: BallDetails(
      shot: details.shot,
      stroke: details.stroke,
      ran: details.ran,
      counts: details.counts,
      given: details.given,
      via: details.via,
      side: details.side,
      how: how ?? details.how,
      brilliant: brilliant,
    ),
  );

  BallInput withDetails(BallDetails details) => BallInput(
    runsBat: runsBat,
    extraRuns: extraRuns,
    extraType: extraType,
    wicketType: wicketType,
    dismissedId: dismissedId,
    fielderId: fielderId,
    details: details,
  );
}
