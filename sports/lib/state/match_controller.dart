import 'package:flutter/material.dart';

import 'dart:async';

import '../data/models.dart';
import '../data/match_api.dart';
import '../data/repository.dart';
import '../data/scoring_results.dart';
import '../domain/scoring_engine.dart';

/// Drives one live match. Replays events through the pure engine on every
/// change, so the score on screen can never drift from the ball log.
class MatchController extends ChangeNotifier {
  MatchController(this._repo, this.matchId);

  final CricketRepository _repo;
  final String matchId;

  late final MatchApi _api = MatchApi(_repo);
  Timer? _syncTimer;
  StreamSubscription<(String, SaveResult)>? _saves;

  /// Shown while balls wait on this phone; empty when everything is saved.
  String waiting = '';

  /// Set once this phone may not score the match any more.
  SaveResult? stopped;

  void _onSaved(SaveResult result) {
    waiting = result.state == SaveState.waiting ? result.message : '';
    if (result.isStopped) stopped = result;
    notifyListeners();
  }

  final ScoringEngine _engine = const ScoringEngine();

  Match? match;
  Team? teamA;
  Team? teamB;
  List<Innings> inningsList = [];
  Innings? currentInnings;
  List<BallEvent> events = [];

  /// When the last ball was entered here; null after an undo or a restart.
  DateTime? lastBallAt;
  InningsState? state;
  InningsState? firstInningsState;
  Map<String, Player> players = {};
  List<String> battingOrder = [];
  List<String> bowlingOptions = [];
  bool loading = true;

  Team? teamFor(String id) =>
      teamA?.id == id ? teamA : (teamB?.id == id ? teamB : null);
  String nameOf(String? playerId) =>
      playerId == null ? '' : (players[playerId]?.name ?? playerId);

  /// The very first ball needs a striker, non-striker and bowler chosen.
  bool get needsOpeningSelection =>
      events.isEmpty && !(state?.isComplete ?? false);

  /// A new over needs a bowler, but only when the innings is still alive.
  bool get needsNewBowler {
    final s = state;
    if (s == null || s.isComplete) return false;
    if (events.isEmpty) return false;
    return s.legalBalls > 0 && s.legalBalls % 6 == 0;
  }

  Future<void> load() async {
    _saves ??= MatchApi.results
        .where((result) => result.$1 == matchId)
        .listen((result) => _onSaved(result.$2));
    match = await _repo.getMatch(matchId);
    if (match == null) {
      loading = false;
      notifyListeners();
      return;
    }
    final teams = await _repo.getTeams();
    for (final t in teams) {
      if (t.id == match!.teamAId) teamA = t;
      if (t.id == match!.teamBId) teamB = t;
    }
    final allPlayers = await _repo.getPlayers();
    players = {for (final p in allPlayers) p.id: p};

    inningsList = await _repo.getInnings(matchId);
    if (inningsList.isEmpty) {
      await _createFirstInnings();
    } else {
      currentInnings = inningsList.last;
    }
    await _loadInnings();
    if (_repo.hasUnsaved(matchId)) _scheduleSync();
  }

  Future<void> _createFirstInnings() async {
    final m = match!;
    final tossWinnerBats = m.tossDecision == TossDecision.bat;
    final battingId = tossWinnerBats
        ? m.tossWinnerId
        : (m.tossWinnerId == m.teamAId ? m.teamBId : m.teamAId);
    final bowlingId = battingId == m.teamAId ? m.teamBId : m.teamAId;
    final innings = Innings(
      id: '${m.id}_i1',
      matchId: m.id,
      battingTeamId: battingId,
      bowlingTeamId: bowlingId,
      number: 1,
    );
    await _repo.upsertInnings(innings);
    inningsList = [innings];
    currentInnings = innings;
    await _repo.upsertMatch(m.copyWith(status: MatchStatus.live));
    match = m.copyWith(status: MatchStatus.live);
  }

  Future<void> _loadInnings() async {
    final innings = currentInnings;
    if (innings == null) {
      loading = false;
      notifyListeners();
      return;
    }
    events = await _repo.getEvents(innings.id);
    final squad = await _repo.getMatchPlayers(
      matchId,
      teamId: innings.battingTeamId,
    );
    battingOrder = squad.map((e) => e.playerId).toList();
    final bowlingSquad = await _repo.getMatchPlayers(
      matchId,
      teamId: innings.bowlingTeamId,
    );
    bowlingOptions = bowlingSquad.map((e) => e.playerId).toList();
    if (battingOrder.isEmpty || bowlingOptions.isEmpty) {
      // Fall back to whatever players exist for those teams.
      final batPlayers = await _repo.getPlayers(teamId: innings.battingTeamId);
      final bowlPlayers = await _repo.getPlayers(teamId: innings.bowlingTeamId);
      if (battingOrder.isEmpty)
        battingOrder = batPlayers.map((e) => e.id).toList();
      if (bowlingOptions.isEmpty)
        bowlingOptions = bowlPlayers.map((e) => e.id).toList();
    }
    state = _engine.compute(
      innings: innings,
      battingOrder: battingOrder,
      events: events,
      oversLimit: match!.overs,
      target: innings.target,
    );

    if (innings.number == 2 && inningsList.isNotEmpty) {
      final first = inningsList.first;
      final firstEvents = await _repo.getEvents(first.id);
      final firstSquad = await _repo.getMatchPlayers(
        matchId,
        teamId: first.battingTeamId,
      );
      firstInningsState = _engine.compute(
        innings: first,
        battingOrder: firstSquad.map((e) => e.playerId).toList(),
        events: firstEvents,
        oversLimit: match!.overs,
      );
    }
    loading = false;
    notifyListeners();
  }

  Future<void> recordBall({
    required String strikerId,
    required String nonStrikerId,
    required String bowlerId,
    int runsBat = 0,
    int extraRuns = 0,
    ExtraType extraType = ExtraType.none,
    WicketType? wicketType,
    String? dismissedPlayerId,
  }) async {
    final innings = currentInnings;
    if (innings == null || (state?.isComplete ?? false)) return;
    final seq = await _repo.nextSequence(innings.id);
    final event = BallEvent(
      id: '${innings.id}_$seq',
      inningsId: innings.id,
      seq: seq,
      batterId: strikerId,
      nonStrikerId: nonStrikerId,
      bowlerId: bowlerId,
      runsBat: runsBat,
      extraRuns: extraRuns,
      extraType: extraType,
      isWicket: wicketType != null,
      wicketType: wicketType,
      dismissedPlayerId: dismissedPlayerId,
    );
    await _repo.addEvent(event);
    lastBallAt = DateTime.now();
    await _loadInnings();
    _scheduleSync();
  }

  Future<void> undo() async {
    final innings = currentInnings;
    if (innings == null) return;
    lastBallAt = null;
    await _repo.deleteLastEvent(innings.id);
    await _loadInnings();
    _scheduleSync();
  }

  /// The scorer picked [chosenId] instead of the next batter in the stored
  /// order ([autoId]). Swap their batting positions, then replay the innings so
  /// the chosen player walks in — and every overlay follows.
  Future<void> chooseIncomingBatter(String chosenId, String autoId) async {
    if (chosenId.isEmpty || autoId.isEmpty || chosenId == autoId) return;
    final innings = currentInnings;
    if (innings == null) return;
    final all = await _repo.getMatchPlayers(matchId);
    var autoOrder = -1;
    var chosenOrder = -1;
    for (final player in all) {
      if (player.matchId != matchId || player.teamId != innings.battingTeamId) {
        continue;
      }
      if (player.playerId == autoId) autoOrder = player.battingOrder;
      if (player.playerId == chosenId) chosenOrder = player.battingOrder;
    }
    if (autoOrder < 0 || chosenOrder < 0) return;
    final updated = <MatchPlayer>[
      for (final player in all)
        if (player.matchId == matchId &&
            player.teamId == innings.battingTeamId &&
            player.playerId == autoId)
          MatchPlayer(
            matchId: player.matchId,
            teamId: player.teamId,
            playerId: player.playerId,
            battingOrder: chosenOrder,
          )
        else if (player.matchId == matchId &&
            player.teamId == innings.battingTeamId &&
            player.playerId == chosenId)
          MatchPlayer(
            matchId: player.matchId,
            teamId: player.teamId,
            playerId: player.playerId,
            battingOrder: autoOrder,
          )
        else
          player,
    ];
    await _repo.setMatchPlayers(matchId, updated);
    await _loadInnings();
    _scheduleSync();
  }

  /// After the first innings ends, the other side chases.
  Future<void> startSecondInnings() async {
    final m = match!;
    final first = inningsList.first;
    final battingId = first.bowlingTeamId;
    final bowlingId = first.battingTeamId;
    final target = (state?.runs ?? 0) + 1;
    final innings = Innings(
      id: '${m.id}_i2',
      matchId: m.id,
      battingTeamId: battingId,
      bowlingTeamId: bowlingId,
      number: 2,
      target: target,
    );
    await _repo.upsertInnings(innings);
    inningsList = [...inningsList, innings];
    currentInnings = innings;
    await _loadInnings();
    _scheduleSync();
  }

  /// Ends the match and reports whether the server has the result.
  Future<SaveResult> finishMatch() async {
    final m = match!;
    final result = buildResultText();
    await _repo.upsertMatch(
      m.copyWith(
        status: MatchStatus.completed,
        completedAt: DateTime.now(),
        resultText: result,
      ),
    );
    match = m.copyWith(
      status: MatchStatus.completed,
      completedAt: DateTime.now(),
      resultText: result,
    );
    notifyListeners();
    return _api
        .push(matchId)
        .timeout(const Duration(seconds: 20), onTimeout: () => SaveResult.offline);
  }

  /// Push the score to the backend immediately after each ball.
  void _scheduleSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer(Duration.zero, () {
      _api.push(matchId);
    });
  }

  @override
  void dispose() {
    // A ball entered just before leaving still has to go out.
    if (_syncTimer?.isActive ?? false) unawaited(_api.push(matchId));
    _syncTimer?.cancel();
    unawaited(_saves?.cancel() ?? Future.value());
    super.dispose();
  }

  String buildResultText() {
    if (inningsList.length < 2) return 'Match ended';
    final first = firstInningsState;
    final second = state;
    if (first == null || second == null) return 'Match ended';
    final firstTeam =
        teamFor(inningsList[0].battingTeamId)?.shortName ?? 'Team A';
    final secondTeam =
        teamFor(inningsList[1].battingTeamId)?.shortName ?? 'Team B';

    if (second.runs >= (second.target ?? 1)) {
      final wicketsLeft = (second.batters.length - 1) - second.wickets;
      return '$secondTeam won by $wicketsLeft wicket${wicketsLeft == 1 ? '' : 's'}';
    }
    if (second.runs == (second.target ?? 1) - 1) {
      return 'Match tied';
    }
    final margin = (second.target ?? 1) - 1 - second.runs;
    return '$firstTeam won by $margin run${margin == 1 ? '' : 's'}';
  }
}
