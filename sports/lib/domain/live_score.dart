import '../data/models.dart';
import '../data/repository.dart';
import 'scoring_engine.dart';

class LiveScore {
  const LiveScore({
    required this.runs,
    required this.wickets,
    required this.overs,
    required this.battingTeamId,
  });
  final int runs;
  final int wickets;
  final String overs;
  final String battingTeamId;

  String get text => '$runs/$wickets';
}

/// Reads the current state of a match for cards outside the scoring screen.
class LiveScoreReader {
  LiveScoreReader(this._repo);

  final CricketRepository _repo;
  static const _engine = ScoringEngine();

  Future<LiveScore?> of(Match match) async {
    final innings = await _repo.getInnings(match.id);
    if (innings.isEmpty) return null;
    return _score(match, innings.last);
  }

  /// Every innings of the match, oldest first, so a card can show both sides.
  Future<List<LiveScore>> all(Match match) async {
    final innings = await _repo.getInnings(match.id);
    final scores = <LiveScore>[];
    for (final current in innings) {
      scores.add(await _score(match, current));
    }
    return scores;
  }

  Future<LiveScore> _score(Match match, Innings current) async {
    final squad = await _repo.getMatchPlayers(
      match.id,
      teamId: current.battingTeamId,
    );
    final events = await _repo.getEvents(current.id);
    if (events.isEmpty) {
      return LiveScore(
        runs: 0,
        wickets: 0,
        overs: '0.0',
        battingTeamId: current.battingTeamId,
      );
    }
    final state = _engine.compute(
      innings: current,
      battingOrder: squad.map((e) => e.playerId).toList(),
      events: events,
      oversLimit: match.oversOf(current.number),
      lastBatter: match.lastBatterBats,
      target: current.target,
    );
    return LiveScore(
      runs: state.runs,
      wickets: state.wickets,
      overs: state.oversText,
      battingTeamId: current.battingTeamId,
    );
  }
}
