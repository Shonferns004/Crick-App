import '../data/models.dart';
import '../data/repository.dart';
import 'scoring_engine.dart';

class LiveScore {
  const LiveScore({required this.runs, required this.wickets, required this.overs, required this.battingTeamId});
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
    final current = innings.last;
    final squad = await _repo.getMatchPlayers(match.id, teamId: current.battingTeamId);
    final events = await _repo.getEvents(current.id);
    if (events.isEmpty) {
      return LiveScore(runs: 0, wickets: 0, overs: '0.0', battingTeamId: current.battingTeamId);
    }
    final state = _engine.compute(
      innings: current,
      battingOrder: squad.map((e) => e.playerId).toList(),
      events: events,
      oversLimit: match.overs,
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
