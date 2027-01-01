import 'package:flutter/material.dart';

import 'dart:async';

import '../data/match_details.dart';
import '../data/models.dart';
import '../data/match_api.dart';
import '../data/repository.dart';
import '../data/scoring_results.dart';
import '../domain/ball_input.dart';
import '../domain/dls.dart';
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

  /// Goes up each time the server has the newest score.
  int savedCount = 0;

  void _onSaved(SaveResult result) {
    waiting = result.state == SaveState.waiting ? result.message : '';
    if (result.isStopped) stopped = result;
    if (result.isSaved) savedCount++;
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

  Team? get battingTeam => teamFor(currentInnings?.battingTeamId ?? '');
  Team? get bowlingTeam => teamFor(currentInnings?.bowlingTeamId ?? '');

  MatchDetails get details => match?.details ?? const MatchDetails();

  /// The rules for the next ball; the last overs may have the normal ones.
  MatchRules get rules => details.rules.at(
    state?.legalBalls ?? 0,
    match?.oversOf(currentInnings?.number ?? 1) ?? 20,
  );

  /// The wicket keeper of the side in the field.
  String? get keeperId => details.keepers[currentInnings?.bowlingTeamId];

  /// The coin is still to be tossed, so nobody knows who bats.
  bool get needsToss => inningsList.isEmpty && details.tossOpen;

  /// Nobody has faced or bowled a ball in this innings yet.
  bool get notStarted => events.every((e) => !e.isDelivery && !e.isWicket);

  /// The very first ball needs a striker, non-striker and bowler chosen.
  bool get needsOpeningSelection =>
      notStarted && !(state?.isComplete ?? false);

  /// A new over needs a bowler, but only when the innings is still alive.
  bool get needsNewBowler {
    final s = state;
    if (s == null || s.isComplete) return false;
    // A wide or no-ball at the start of an over does not end the one before.
    final last = events.lastWhere(
      (e) => e.isDelivery,
      orElse: () => const BallEvent(
        id: '',
        inningsId: '',
        seq: 0,
        batterId: '',
        nonStrikerId: '',
        bowlerId: '',
        extraType: ExtraType.penalty,
      ),
    );
    return last.isLegalDelivery && s.legalBalls % 6 == 0;
  }

  /// There is a ball to take back, or an innings that has just been opened.
  bool get canUndo => events.any(_isOwn) || inningsList.length > 1;
  static bool _isOwn(BallEvent e) => e.details.how != 'carried';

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
    await _loadPlayers();

    inningsList = await _repo.getInnings(matchId);
    if (inningsList.isNotEmpty) {
      currentInnings = inningsList.last;
    } else if (!details.tossOpen) {
      await _createFirstInnings();
    }
    await _loadInnings();
    if (_repo.hasUnsaved(matchId)) _scheduleSync();
  }

  /// Who won the toss and what they do; the first innings begins.
  Future<void> setToss(String winnerId, TossDecision decision) async {
    if (!needsToss) return;
    match = match!.copyWith(
      tossWinnerId: winnerId,
      tossDecision: decision,
      details: details.change({'tossOpen': null}),
    );
    await _createFirstInnings();
    await _reload();
  }

  Future<void> _loadPlayers() async {
    final allPlayers = await _repo.getPlayers();
    players = {for (final p in allPlayers) p.id: p};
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

  Future<InningsState> _compute(Innings innings, List<String> order) async =>
      _engine.compute(
        innings: innings,
        battingOrder: order,
        events: await _repo.getEvents(innings.id),
        oversLimit: match!.oversOf(innings.number),
        lastBatter: match!.lastBatterBats,
        target: innings.target,
      );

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
      if (battingOrder.isEmpty) {
        battingOrder = batPlayers.map((e) => e.id).toList();
      }
      if (bowlingOptions.isEmpty) {
        bowlingOptions = bowlPlayers.map((e) => e.id).toList();
      }
    }
    state = await _compute(innings, battingOrder);
    firstInningsState = innings.number == 2 && inningsList.length > 1
        ? await _compute(inningsList.first, bowlingOptions)
        : null;
    loading = false;
    notifyListeners();
  }

  Future<void> _reload() async {
    await _loadInnings();
    _scheduleSync();
  }

  /* -------------------------------------------------------------- balls */

  Future<void> recordBall({
    required String strikerId,
    required String nonStrikerId,
    required String bowlerId,
    int runsBat = 0,
    int extraRuns = 0,
    ExtraType extraType = ExtraType.none,
    WicketType? wicketType,
    String? dismissedPlayerId,
  }) => record(
    BallInput(
      runsBat: runsBat,
      extraRuns: extraRuns,
      extraType: extraType,
      wicketType: wicketType,
      dismissedId: dismissedPlayerId,
    ),
    strikerId: strikerId,
    nonStrikerId: nonStrikerId,
    bowlerId: bowlerId,
  );

  Future<void> record(
    BallInput ball, {
    required String strikerId,
    required String nonStrikerId,
    required String bowlerId,
  }) async {
    final innings = currentInnings;
    if (innings == null || (state?.isComplete ?? false)) return;
    await _add(
      innings,
      ball,
      strikerId: strikerId,
      nonStrikerId: nonStrikerId,
      bowlerId: bowlerId,
    );
    // Play goes on, so the break is over.
    if (details.breakStatus.isNotEmpty && ball.extraType != ExtraType.penalty) {
      await _keepMatch(details: details.change({'break': null}));
    }
    lastBallAt = DateTime.now();
    await _reload();
  }

  Future<void> _add(
    Innings innings,
    BallInput ball, {
    required String strikerId,
    required String nonStrikerId,
    required String bowlerId,
  }) async {
    final seq = await _repo.nextSequence(innings.id);
    await _repo.addEvent(
      BallEvent(
        id: '${innings.id}_$seq',
        inningsId: innings.id,
        seq: seq,
        batterId: strikerId,
        nonStrikerId: nonStrikerId,
        bowlerId: bowlerId,
        runsBat: ball.runsBat,
        extraRuns: ball.extraRuns,
        extraType: ball.extraType,
        isWicket: ball.wicketType != null,
        wicketType: ball.wicketType,
        dismissedPlayerId: ball.dismissedId,
        fielderId: ball.fielderId,
        details: ball.details,
      ),
    );
  }

  /// Takes back the last ball. Before the first ball of the chase it goes back
  /// to the end of the first innings.
  Future<void> undo() async {
    final innings = currentInnings;
    if (innings == null) return;
    lastBallAt = null;
    if (!events.any(_isOwn)) {
      if (inningsList.length < 2) return;
      await _repo.removeInnings(innings.id);
      inningsList = inningsList.sublist(0, inningsList.length - 1);
      currentInnings = inningsList.last;
      final before = details.firstOvers;
      final first = details.firstResources;
      await _keepMatch(
        overs: before,
        details: details.change({
          'firstOvers': null,
          'ended': null,
          // Overs lost in the first innings still count.
          'revised': first == null || details.revisedBy != 'DLS'
              ? null
              : {'method': 'DLS', 'first': first, 'was': details.oversBefore},
        }),
      );
    } else {
      await _repo.deleteLastEvent(innings.id);
    }
    await _reload();
  }

  /// Saves balls that were corrected on the scorecard, with [note] in words.
  Future<void> correct(List<BallEvent> balls, String note) async {
    await _repo.updateEvents(balls);
    if (currentInnings?.number == 2) await _followFirstInnings();
    await _keepMatch(
      details: details.change({
        'edits': [
          ...details.edits.map((edit) => edit.toJson()),
          ScorerNote(text: note, at: DateTime.now(), score: _score).toJson(),
        ],
      }),
    );
    await _reload();
  }

  /// The chase needs one more than the first innings made, also after that was
  /// corrected. A target entered by hand stays.
  Future<void> _followFirstInnings() async {
    final runs = (await stateOf(inningsList.first)).runs;
    final (first, second) = (details.firstResources, details.secondResources);
    if (details.isRevised && (first == null || second == null)) return;
    await _setTarget(
      first == null || second == null
          ? runs + 1
          : revisedTarget(runs: runs, first: first, second: second),
    );
  }

  /// The balls of [oldId] in [innings] belong to [newId], who has not batted
  /// in it.
  Future<void> correctBatter(
    Innings innings,
    String oldId,
    String newId,
    String note,
  ) async {
    String? swap(String? id) => id == oldId ? newId : id;
    final changed = [
      for (final ball in await _repo.getEvents(innings.id))
        if (ball.batterId == oldId ||
            ball.nonStrikerId == oldId ||
            ball.dismissedPlayerId == oldId)
          ball.copyWith(
            batterId: swap(ball.batterId),
            nonStrikerId: swap(ball.nonStrikerId),
            dismissedPlayerId: swap(ball.dismissedPlayerId),
          ),
    ];
    await _swapInOrder(newId, oldId, teamId: innings.battingTeamId);
    await correct(changed, note);
  }

  Future<List<BallEvent>> ballsOf(Innings innings) =>
      _repo.getEvents(innings.id);

  Future<InningsState> stateOf(Innings innings) async => _compute(innings, [
    for (final p in await _repo.getMatchPlayers(
      matchId,
      teamId: innings.battingTeamId,
    ))
      p.playerId,
  ]);

  String get _score {
    final s = state;
    return s == null
        ? ''
        : '${battingTeam?.name ?? ''} ${s.runs}/${s.wickets} (${s.oversText})';
  }

  /* ------------------------------------------------------------ players */

  /// The scorer picked [chosenId] instead of the next batter in the stored
  /// order ([autoId]). Swap their batting positions, then replay the innings so
  /// the chosen player walks in — and every overlay follows.
  Future<void> chooseIncomingBatter(String chosenId, String autoId) async {
    if (await _swapInOrder(chosenId, autoId)) await _reload();
  }

  Future<bool> _swapInOrder(
    String chosenId,
    String autoId, {
    String? teamId,
  }) async {
    if (chosenId.isEmpty || autoId.isEmpty || chosenId == autoId) return false;
    final team = teamId ?? currentInnings?.battingTeamId;
    if (team == null) return false;
    final all = await _repo.getMatchPlayers(matchId);
    int orderOf(String id) => all
        .firstWhere(
          (p) => p.teamId == team && p.playerId == id,
          orElse: () => MatchPlayer(
            matchId: matchId,
            teamId: team,
            playerId: id,
            battingOrder: -1,
          ),
        )
        .battingOrder;
    final chosen = orderOf(chosenId);
    final auto = orderOf(autoId);
    if (chosen < 0 || auto < 0) return false;
    await _repo.setMatchPlayers(matchId, [
      for (final p in all)
        p.teamId != team ||
                (p.playerId != chosenId && p.playerId != autoId)
            ? p
            : MatchPlayer(
                matchId: p.matchId,
                teamId: p.teamId,
                playerId: p.playerId,
                battingOrder: p.playerId == chosenId ? auto : chosen,
              ),
    ]);
    return true;
  }

  /// [newId] bats instead of [oldId], who was chosen by mistake: the balls of
  /// this stay at the crease go over as well.
  Future<void> replaceBatter(String oldId, String newId) async {
    final changed = <BallEvent>[];
    for (final ball in events.reversed) {
      if (ball.batterId != oldId && ball.nonStrikerId != oldId) break;
      String? swap(String? id) => id == oldId ? newId : id;
      changed.add(
        ball.copyWith(
          batterId: swap(ball.batterId),
          nonStrikerId: swap(ball.nonStrikerId),
          dismissedPlayerId: swap(ball.dismissedPlayerId),
        ),
      );
    }
    if (changed.isNotEmpty) await _repo.updateEvents(changed);
    await _swapInOrder(newId, oldId);
    await _reload();
  }

  /// The balls of the running over that [bowlerId] bowled.
  List<BallEvent> thisOverBy(String bowlerId) => needsNewBowler
      ? const []
      : [
          for (final ball in ballsOfThisOver(events))
            if (ball.bowlerId == bowlerId) ball,
        ];

  /// The whole running over belongs to [newId]: the wrong bowler was chosen.
  Future<void> replaceBowler(String oldId, String newId) async {
    final balls = thisOverBy(oldId);
    if (balls.isEmpty) return;
    await _repo.updateEvents([
      for (final ball in balls) ball.copyWith(bowlerId: newId),
    ]);
    await _reload();
  }

  Future<List<String>> squadOf(String teamId) async => [
    for (final p in await _repo.getMatchPlayers(matchId, teamId: teamId))
      p.playerId,
  ];

  /// Everybody of the team, also those who do not play in this match.
  Future<List<Player>> teamPlayers(String teamId) async {
    await _loadPlayers();
    return [
      for (final p in await _repo.getPlayers(teamId: teamId)) p,
    ];
  }

  /// Who has batted, bowled or fielded; they cannot leave the squad.
  Future<Set<String>> involvedPlayers() async => {
    for (final innings in inningsList)
      for (final ball in await _repo.getEvents(innings.id)) ...[
        ball.batterId,
        ball.nonStrikerId,
        ball.bowlerId,
        ?ball.fielderId,
      ],
  };

  /// The players of [teamId] in this match; new ones bat last.
  Future<void> setSquad(String teamId, Set<String> ids) async {
    final all = await _repo.getMatchPlayers(matchId);
    final order = [
      for (final p in all)
        if (p.teamId == teamId && ids.contains(p.playerId)) p.playerId,
    ];
    order.addAll(ids.where((id) => !order.contains(id)).toList());
    for (final role in const ['captains', 'keepers']) {
      final people = {
        for (final entry in (details.raw[role] as Map? ?? const {}).entries)
          '${entry.key}': entry.value,
      };
      if (ids.contains(people[teamId]) || people.remove(teamId) == null) continue;
      await _keepMatch(details: details.change({role: people}));
    }
    await _repo.setMatchPlayers(matchId, [
      for (final p in all)
        if (p.teamId != teamId) p,
      for (var i = 0; i < order.length; i++)
        MatchPlayer(
          matchId: matchId,
          teamId: teamId,
          playerId: order[i],
          battingOrder: i,
        ),
    ]);
    await _loadPlayers();
    await _reload();
  }

  /* ------------------------------------------------------------- match */

  Future<void> _keepMatch({
    int? overs,
    int? oversPerBowler,
    int? powerPlay,
    String? venue,
    MatchDetails? details,
  }) async {
    final next = match!.copyWith(
      overs: overs,
      oversPerBowler: oversPerBowler,
      powerPlay: powerPlay,
      venue: venue,
      details: details,
    );
    await _repo.upsertMatch(next);
    match = next;
  }

  /// Changes keys of the match details: rules, captains, break, notes ...
  Future<void> changeDetails(
    Map<String, Object?> changes, {
    String? venue,
    int? powerPlay,
  }) async {
    await _keepMatch(
      details: details.change(changes),
      venue: venue,
      powerPlay: powerPlay,
    );
    await _reload();
  }

  Future<void> addNote(String text) => changeDetails({
    'notes': [
      ...details.notes.map((note) => note.toJson()),
      ScorerNote(text: text, at: DateTime.now(), score: _score).toJson(),
    ],
  });

  /// Everything that hangs on the number of overs, for [overs] an innings.
  Future<void> _useOvers(int overs, MatchDetails next) async {
    final old = match!;
    final usual = old.oversPerBowler == oversPerBowlerFor(old.overs);
    final plays = next.powerPlays;
    await _keepMatch(
      overs: overs,
      oversPerBowler: usual
          ? oversPerBowlerFor(overs)
          : old.oversPerBowler?.clamp(1, overs),
      powerPlay: old.powerPlay?.clamp(0, overs),
      details: plays.isEmpty
          ? next
          : next.change({
              'powerPlays': [
                for (final play in plays)
                  [for (final over in play) if (over <= overs) over],
              ],
            }),
    );
  }

  /// A longer or shorter match; only before the chase.
  Future<void> changeOvers(int overs) async {
    if (currentInnings?.number != 1) return;
    await _useOvers(overs, details);
    await _reload();
  }

  /// Overs that are not finished yet in this innings.
  int get oversToCome {
    final s = state;
    return s == null ? 0 : s.oversLimit - (s.legalBalls + 5) ~/ 6;
  }

  /// What the chase needs when [lost] overs of it are gone now; in the first
  /// innings the chase has not begun, so there is no target yet.
  ({int overs, int? target, double first, double? second}) dlsAfter(int lost) {
    final s = state!;
    final number = currentInnings!.number;
    final left = s.ballsRemaining;
    final gone =
        resourcesLeft(left, s.wickets) -
        resourcesLeft(left - lost * 6, s.wickets);
    final overs = s.oversLimit - lost;
    if (number == 1) {
      final had = details.firstResources ?? resourcesLeft(s.oversLimit * 6, 0);
      return (overs: overs, target: null, first: had - gone, second: null);
    }
    final firstOvers = match!.oversOf(1);
    final first =
        details.firstResources ?? resourcesLeft(firstOvers * 6, 0);
    final second =
        (details.secondResources ?? resourcesLeft(s.oversLimit * 6, 0)) - gone;
    return (
      overs: overs,
      target: revisedTarget(
        runs: firstInningsState?.runs ?? 0,
        first: first,
        second: second,
      ),
      first: first,
      second: second,
    );
  }

  /// [lost] overs of this innings are gone, and Duckworth-Lewis says what that
  /// means for the chase.
  Future<void> reviseByDls(int lost) async {
    final next = dlsAfter(lost);
    final was = details.oversBefore ?? state!.oversLimit;
    final first = currentInnings!.number == 1;
    await _useOvers(
      next.overs,
      details.change({
        if (!first) 'firstOvers': match!.oversOf(1),
        'revised': {
          'method': 'DLS',
          'first': next.first,
          'second': ?next.second,
          'was': was,
        },
      }),
    );
    if (next.target != null) await _setTarget(next.target);
    await _reload();
  }

  /// A target worked out somewhere else (VJD or the rules of the league).
  Future<void> reviseByHand({required int overs, required int target}) async {
    await _useOvers(
      overs,
      details.change({
        'firstOvers': match!.oversOf(1),
        'revised': {'method': 'VJD', 'was': details.oversBefore ?? match!.overs},
      }),
    );
    await _setTarget(target);
    await _reload();
  }

  /// Back to the overs and the target from before the rain.
  Future<void> dropRevision() async {
    final was = details.oversBefore;
    final chase = currentInnings!.number == 2;
    await _useOvers(
      was ?? match!.overs,
      details.change({'revised': null, 'firstOvers': null}),
    );
    if (chase) await _setTarget((firstInningsState?.runs ?? 0) + 1);
    await _reload();
  }

  Future<void> _setTarget(int? target) async {
    final innings = currentInnings!.withTarget(target);
    await _repo.upsertInnings(innings);
    inningsList = [...inningsList.take(inningsList.length - 1), innings];
    currentInnings = innings;
  }

  /// Runs that belong to no ball. The batting side gets them now. The bowling
  /// side starts its innings with them, or has them on top of what it made.
  Future<void> addRuns(
    int runs, {
    required bool toBattingSide,
    bool bonus = false,
  }) async {
    final innings = currentInnings!;
    final extra = BallInput(
      extraType: ExtraType.penalty,
      extraRuns: runs,
      details: bonus ? const BallDetails(how: 'bonus') : BallDetails.none,
    );
    if (toBattingSide) {
      await _addBetweenBalls(innings, extra);
    } else if (innings.number == 1) {
      await _keepMatch(
        details: details.change({
          'carried': [...details.carried, runs],
        }),
      );
    } else {
      await _addBetweenBalls(inningsList.first, extra);
      await _setTarget((innings.target ?? 1) + runs);
    }
    await _reload();
  }

  Future<void> _addBetweenBalls(Innings innings, BallInput extra) async {
    final balls = await _repo.getEvents(innings.id);
    final last = balls.lastOrNull;
    final same = innings.id == currentInnings!.id;
    final batting = same ? battingOrder : bowlingOptions;
    final bowling = same ? bowlingOptions : battingOrder;
    await _add(
      innings,
      extra,
      strikerId: last?.batterId ?? batting.first,
      nonStrikerId: last?.nonStrikerId ?? batting.elementAtOrNull(1) ?? '',
      bowlerId: last?.bowlerId ?? bowling.first,
    );
  }

  /* ---------------------------------------------------------- the end */

  /// The scorer ends the innings by hand; [why] says how. After the chase the
  /// match still has to be finished.
  Future<void> endInnings(String why) async {
    if (currentInnings?.number == 1) return startSecondInnings(endedBy: why);
    await changeDetails({
      'ended': {...?details.raw['ended'] as Map?, '2': why},
    });
  }

  /// After the first innings ends, the other side chases. [endedBy] says how
  /// the scorer ended it by hand.
  Future<void> startSecondInnings({String endedBy = ''}) async {
    final m = match!;
    final first = inningsList.first;
    final made = state?.runs ?? 0;
    var next = details;
    if (endedBy.isNotEmpty) {
      next = next.change({
        'ended': {'1': endedBy},
      });
    }
    var target = made + 1;
    final had = next.firstResources;
    if (next.revisedBy == 'DLS' && had != null) {
      final second = resourcesLeft(m.overs * 6, 0);
      target = revisedTarget(runs: made, first: had, second: second);
      next = next.change({
        'revised': {...next.raw['revised'] as Map, 'second': second},
      });
    }
    if (!identical(next, details)) await _keepMatch(details: next);
    final innings = Innings(
      id: '${m.id}_i2',
      matchId: m.id,
      battingTeamId: first.bowlingTeamId,
      bowlingTeamId: first.battingTeamId,
      number: 2,
      target: target,
    );
    await _repo.upsertInnings(innings);
    final batting = bowlingOptions;
    final bowling = battingOrder;
    inningsList = [...inningsList, innings];
    currentInnings = innings;
    for (final runs in details.carried) {
      await _add(
        innings,
        BallInput(
          extraType: ExtraType.penalty,
          extraRuns: runs,
          details: const BallDetails(how: 'carried'),
        ),
        strikerId: batting.first,
        nonStrikerId: batting.elementAtOrNull(1) ?? '',
        bowlerId: bowling.first,
      );
    }
    await _reload();
  }

  /// Ends the match and reports whether the server has the result. With
  /// [ending] the scorer says how it ended; without it the score does.
  Future<SaveResult> finishMatch([MatchEnding? ending]) async {
    final m = match!;
    final next = m.copyWith(
      status: ending?.kind == 'abandoned'
          ? MatchStatus.abandoned
          : MatchStatus.completed,
      completedAt: DateTime.now,
      resultText: ending == null
          ? buildResultText()
          : ending.inWords(teamFor(ending.winnerId ?? '')?.shortName ?? 'Team'),
      details: m.details.change({
        'break': null,
        if (ending != null) 'result': ending.toJson(),
      }),
    );
    await _repo.upsertMatch(next);
    match = next;
    notifyListeners();
    return _api
        .push(matchId)
        .timeout(const Duration(seconds: 20), onTimeout: () => SaveResult.offline);
  }

  /// Asks the server whether this phone still scores; [stopped] has the answer.
  Future<void> checkScorer() => _api.push(matchId);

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
    final how = details.isRevised && details.revisedBy.isNotEmpty
        ? ' (${details.revisedBy})'
        : '';

    if (second.runs >= (second.target ?? 1)) {
      // The last batter may bat on alone: then everybody has to be out.
      final wicketsLeft =
          second.batters.length -
          (match!.lastBatterBats ? 0 : 1) -
          second.wickets;
      return '$secondTeam won by $wicketsLeft wicket${wicketsLeft == 1 ? '' : 's'}$how';
    }
    if (second.runs == (second.target ?? 1) - 1) {
      return 'Match tied$how';
    }
    final margin = (second.target ?? 1) - 1 - second.runs;
    return '$firstTeam won by $margin run${margin == 1 ? '' : 's'}$how';
  }
}
