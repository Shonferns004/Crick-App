import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/highlight_api.dart';
import '../data/match_details.dart';
import '../data/models.dart';
import '../data/phone_battery.dart';
import '../data/scoring_lock.dart';
import '../data/scoring_results.dart';
import '../data/shared_link.dart';
import '../data/squad_photos.dart';
import '../domain/ball_input.dart';
import '../domain/scoring_engine.dart';
import '../state/app_state.dart';
import '../state/match_controller.dart';
import 'add_players_screen.dart';
import 'change_scorer_sheet.dart';
import 'change_squad_screen.dart';
import 'delete_match.dart';
import 'edit_scorecard_screen.dart';
import 'extras_sheets.dart';
import 'flow_widgets.dart';
import 'help_screen.dart';
import 'highlight_widgets.dart';
import 'live_videos.dart';
import 'mark_highlight_sheet.dart';
import 'match_center_screen.dart';
import 'match_highlights_screen.dart';
import 'match_officials_screen.dart';
import 'match_rules_screen.dart';
import 'match_status_sheet.dart';
import 'out_sheet.dart';
import 'player_picker_screen.dart';
import 'powerplay_screen.dart';
import 'scorecard_screen.dart';
import 'scoring_drawer.dart';
import 'scoring_overlays.dart';
import 'scoring_pad.dart';
import 'scoring_shortcuts.dart';
import 'scoring_tools.dart';
import 'share_sheet.dart';
import 'shot_area_sheet.dart';
import 'skeletons.dart';
import 'start_innings_screen.dart';
import 'start_match_shared.dart';
import 'support_sheet.dart';
import 'toss_screen.dart';

/// Scores one match on this phone, from the toss to the result.
class ScoringScreen extends StatefulWidget {
  const ScoringScreen({
    super.key,
    required this.matchId,
    this.fresh = false,
    this.takeOver = false,
  });

  final String matchId;

  /// The match was just created on this phone, so nothing has to be loaded.
  final bool fresh;

  /// The other scorer handed the match over to this phone.
  final bool takeOver;

  @override
  State<ScoringScreen> createState() => _ScoringScreenState();
}

class _ScoringScreenState extends State<ScoringScreen> {
  MatchController? _controller;
  bool _started = false;

  /// A ball is being saved, or a question about it is open.
  bool _busy = false;

  /// Why scoring cannot start on this phone.
  LockResult? _gate;

  /// Shown in place of scoring, so Back returns to the page before it.
  Widget? _instead;
  bool _saving = false;
  bool _stopShown = false;

  String? _strikerId;
  String? _nonStrikerId;
  String? _bowlerId;

  /// The players of this innings were chosen.
  bool _opened = false;

  /// From where each bowler comes.
  final Map<String, BowlingSide> _sides = {};

  final _scaffold = GlobalKey<ScaffoldState>();
  late final _replay = ReplayDesk(widget.matchId);
  late final _overlays = OverlayCues(
    matchId: widget.matchId,
    slug: () => _controller?.match?.overlaySlug ?? '',
    onLoaded: () {
      if (mounted) setState(() {});
    },
  );

  int _savedSeen = 0;
  Timer? _syncedTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      unawaited(_begin(takeOver: widget.takeOver));
    }
  }

  @override
  void dispose() {
    _overlays.dispose();
    _replay.dispose();
    _syncedTimer?.cancel();
    _controller?.removeListener(_onController);
    _controller?.dispose();
    super.dispose();
  }

  /* ------------------------------------------------- the battery */

  /// Percent that are left, while that is little and nothing charges it.
  int? _battery;
  bool _batteryTold = false;

  Future<void> _lookAtBattery() async {
    final left = await batteryLeft();
    if (!mounted) return;
    final low = left != null && left <= 20 ? left : null;
    if (low != _battery) setState(() => _battery = low);
    if (low == null || _batteryTold) return;
    _batteryTold = true;
    await _tellBattery();
  }

  Future<void> _tellBattery() async {
    final change = await flowAsk(
      context,
      title: 'Phone battery is low',
      text:
          'Only **$_battery%** is left on this phone. Would you like to change '
          'the scorer? You can also connect a charger.',
      no: 'Not now',
      yes: 'Change scorer',
    );
    if (change && mounted) await _changeScorer();
  }

  /* ------------------------------------------------- may this phone score? */

  /// Asks the server for this match; only one phone scores at a time.
  Future<void> _begin({bool takeOver = false}) async {
    final id = widget.matchId;
    final repo = AppScope.of(context).repository;
    if (_gate != null) setState(() => _gate = null);
    final hadAll = ScoringLock.isCurrent(id);
    final lock = await ScoringLock.acquire(repo.client, id, takeOver: takeOver);
    if (!mounted) return;
    switch (lock.state) {
      case ScoringLockState.granted:
        final first = lock.epoch <= 1;
        if (!(widget.fresh && first) && !(lock.resumed && hadAll)) {
          // Somebody else may have scored since: use the server's copy.
          if (!lock.resumed && !first) repo.dropUnsaved(id);
          final loaded = await repo.refresh();
          if (!mounted) return;
          if (!loaded) {
            setState(() => _gate = const LockResult(ScoringLockState.offline));
            return;
          }
        }
        _startScoring();
      case ScoringLockState.offline when widget.fresh || hadAll:
        _startScoring(); // saved as soon as the connection is back
      case ScoringLockState.denied || ScoringLockState.finished:
        _leaveTo(MatchCenterScreen(matchId: id));
      case ScoringLockState.held || ScoringLockState.signIn || ScoringLockState.offline:
        setState(() => _gate = lock);
    }
  }

  void _startScoring() {
    ScoringLock.markCurrent(widget.matchId);
    final c = _controller = MatchController(
      AppScope.of(context).repository,
      widget.matchId,
    );
    c.addListener(_onController);
    c.load().then((_) => _afterLoad());
    unawaited(_overlays.warm());
    _replay.start();
  }

  void _afterLoad() {
    final c = _controller!;
    if (!mounted || c.match == null) return;
    for (final team in [c.match!.teamAId, c.match!.teamBId]) {
      unawaited(SquadPhotos.instance.load(team));
    }
    if (c.needsToss || c.needsOpeningSelection) return;
    setState(() {
      _opened = true;
      _followScore();
    });
    unawaited(_lookAtBattery());
  }

  void _leaveTo(Widget page) {
    _overlays.stopCard();
    _replay.stop();
    setState(() => _instead = page);
  }

  void _leave() {
    _overlays.stopCard();
    Navigator.of(context).pop();
  }

  void _onController() {
    if (!mounted) return;
    final c = _controller!;
    setState(() {});
    if (c.savedCount != _savedSeen) {
      _savedSeen = c.savedCount;
      _syncedTimer?.cancel();
      _syncedTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() {});
      });
    }
    final stopped = c.stopped;
    if (stopped != null && !_stopShown) {
      _stopShown = true;
      unawaited(_scoringStopped(stopped));
    }
  }

  /// Another phone scores now (or this person may not score any more).
  Future<void> _scoringStopped(SaveResult reason) async {
    _overlays.stopCard();
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    await flowTell(
      context,
      '${reason.message}\n\nThe scorecard shows the balls that were saved.',
      title: 'Scoring has stopped',
      ok: 'View scorecard',
      // Whoever taps the pad quickly should still read it.
      must: true,
    );
    if (!mounted) return;
    // Close anything that was open on top of scoring.
    if (route != null) navigator.popUntil((r) => r == route || r.isFirst);
    _leaveTo(MatchCenterScreen(matchId: widget.matchId));
  }

  Future<void> _takeOver() async {
    final sure = await flowAsk(
      context,
      title: 'Take over scoring?',
      text:
          'Scoring stops on the other phone and continues here. A ball that '
          'phone has not saved yet has to be entered again.',
      no: 'Cancel',
      yes: 'Take over',
    );
    if (sure && mounted) await _begin(takeOver: true);
  }

  Widget _gateView(LockResult lock) {
    final offline = lock.state == ScoringLockState.offline;
    return Scaffold(
      appBar: AppBar(title: const Text('Scoring')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                offline ? Icons.wifi_off_rounded : Icons.phonelink_lock_rounded,
                size: 44,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 14),
              Text(
                offline ? 'No connection' : lock.message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              if (offline || lock.state == ScoringLockState.held) ...[
                const SizedBox(height: 6),
                Text(
                  offline
                      ? 'Check your internet connection and try again.'
                      : 'Only one phone can score a match at a time.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (lock.canTakeOver)
                FilledButton(
                  onPressed: () => unawaited(_takeOver()),
                  child: const Text('Take over scoring'),
                )
              else
                FilledButton(
                  onPressed: () => unawaited(_begin(takeOver: widget.takeOver)),
                  child: const Text('Try again'),
                ),
              // Another phone of the same person usually only wants to watch.
              WatchLiveButton(
                matchId: widget.matchId,
                padding: const EdgeInsets.only(top: 8),
              ),
              if (lock.state == ScoringLockState.held) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () =>
                      _leaveTo(MatchCenterScreen(matchId: widget.matchId)),
                  child: const Text('View scorecard'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /* ------------------------------------------------------- at the crease */

  /// The batters and the bowler as the score has them. A bowler who was just
  /// chosen for the next over stays.
  void _followScore() {
    final c = _controller!;
    final s = c.state;
    if (s == null || c.notStarted) return;
    _strikerId = s.strikerId;
    _nonStrikerId = s.nonStrikerId;
    if (!c.needsNewBowler) {
      _bowlerId = s.bowlerId;
    } else if (_bowlerId == s.bowlerId) {
      _bowlerId = null;
    }
  }

  void _newInnings() {
    _strikerId = _nonStrikerId = _bowlerId = null;
    _opened = false;
    _sides.clear();
  }

  /// After something in the settings changed: what the scorer chose by hand
  /// stays as long as it still fits.
  Future<void> _afterChange({
    required String? innings,
    required bool wasOver,
    bool edited = false,
  }) async {
    final c = _controller!;
    if (!mounted || c.stopped != null) return;
    setState(() {
      if (c.currentInnings?.id != innings) {
        _newInnings();
      } else if (c.notStarted) {
        if (!c.battingOrder.contains(_strikerId)) _strikerId = null;
        if (!c.battingOrder.contains(_nonStrikerId)) _nonStrikerId = null;
        if (!c.bowlingOptions.contains(_bowlerId)) _bowlerId = null;
        _opened = _opened && _strikerId != null && _nonStrikerId != null;
      } else {
        final s = c.state!;
        final same =
            {_strikerId, _nonStrikerId}.containsAll([
              s.strikerId,
              s.nonStrikerId,
            ]);
        if (edited || !same) {
          _followScore();
        } else if (!c.bowlingOptions.contains(_bowlerId)) {
          _bowlerId = null;
        }
      }
    });
    final s = c.state;
    if (s != null && s.isComplete && !wasOver) await _inningsOver(s);
  }

  /// Runs something from the settings and looks at what it changed.
  Future<void> _tool(
    Future<void> Function() change, {
    bool edited = false,
  }) async {
    final c = _controller!;
    final innings = c.currentInnings?.id;
    final wasOver = c.state?.isComplete ?? false;
    await change();
    await _afterChange(innings: innings, wasOver: wasOver, edited: edited);
  }

  void _swapEnds() {
    if (_nonStrikerId == null) return;
    final striker = _strikerId;
    setState(() {
      _strikerId = _nonStrikerId;
      _nonStrikerId = striker;
    });
  }

  BowlingSide? get _side {
    final bowler = _bowlerId;
    if (bowler == null) return null;
    return _sides[bowler] ??
        _controller!.events
            .where((ball) => ball.bowlerId == bowler && ball.details.side != null)
            .lastOrNull
            ?.details
            .side;
  }

  Future<void> _addPlayers(Team team) async {
    final c = _controller!;
    final before = {for (final p in await c.teamPlayers(team.id)) p.id};
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => AddPlayersScreen(team: team)),
    );
    final fresh = {
      for (final p in await c.teamPlayers(team.id))
        if (!before.contains(p.id)) p.id,
    };
    if (fresh.isNotEmpty) {
      await c.setSquad(team.id, {...await c.squadOf(team.id), ...fresh});
    }
  }

  /// The bowler of the next over, or of the next ball.
  Future<String?> _chooseBowler(String title, {String? instead}) async {
    final c = _controller!;
    final last = instead ?? c.state?.bowlerId;
    final limit = c.match?.oversPerBowler;
    // Overs a bowler has started this innings; a part over counts as one.
    int oversOf(String id) => ((c.state?.bowlers[id]?.balls ?? 0) + 5) ~/ 6;
    bool atLimit(String id) =>
        limit != null && limit > 0 && oversOf(id) >= limit;
    String overs(int n) => n == 1 ? '$n over' : '$n overs';
    PickablePlayer row(String id) {
      // If every other bowler has used their overs (a small squad), the scorer
      // can still carry on rather than being stuck.
      final anyoneFree = c.bowlingOptions.any(
        (id) => id != last && !atLimit(id),
      );
      final note = id == last
          ? instead == null
                ? 'Bowled the last over'
                : 'Bowls now'
          : atLimit(id)
          ? 'Has bowled all ${overs(limit!)}${anyoneFree ? '' : ' · nobody else is left'}'
          : limit != null && limit > 0
          ? '${oversOf(id)} of ${overs(limit)}'
          : overs(oversOf(id));
      return PickablePlayer(
        id,
        c.nameOf(id),
        note: note,
        blocked: id == last || (anyoneFree && atLimit(id)),
      );
    }

    final s = c.state;
    return Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: title,
          selected: _bowlerId == last ? null : _bowlerId,
          load: () => [for (final id in c.bowlingOptions) row(id)],
          onAdd: () => _addPlayers(c.bowlingTeam!),
          foot: s == null
              ? null
              : '${c.battingTeam?.name ?? ''}: ${s.runs}/${s.wickets} at ${s.oversText}',
        ),
      ),
    );
  }

  Future<void> _nextBowler() async {
    final id = await _chooseBowler('Select next bowler');
    if (id != null && mounted) setState(() => _bowlerId = id);
    unawaited(_lookAtBattery());
  }

  /// A tap on the bowler: the next over, or the wrong one was chosen.
  Future<void> _changeBowler() async {
    final c = _controller!;
    final now = _bowlerId;
    final balls = now == null ? const <BallEvent>[] : c.thisOverBy(now);
    if (now == null || balls.isEmpty) return _nextBowler();
    final id = await _chooseBowler(
      'Replace ${c.nameOf(now)} with',
      instead: now,
    );
    if (id == null || !mounted) return;
    final whole = await showFlowSheet<bool>(
      context,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FlowSheetTitle('${c.nameOf(id)} bowls'),
              FlowRowCard(
                key: const Key('bowler-whole'),
                onTap: () => Navigator.pop(context, true),
                child: const Text('The whole over: the wrong bowler was chosen'),
              ),
              FlowRowCard(
                key: const Key('bowler-next'),
                onTap: () => Navigator.pop(context, false),
                child: const Text('From the next ball: the bowler cannot go on'),
              ),
            ],
          ),
        ),
      ),
    );
    if (whole == null) return;
    if (whole) await c.replaceBowler(now, id);
    if (mounted) setState(() => _bowlerId = id);
  }

  /// The link under a batter, or the option in the settings.
  Future<void> _replaceBatter([String? tapped]) async {
    final c = _controller!;
    final oldId = await askWhichBatter(
      context,
      c,
      striker: _strikerId!,
      nonStriker: _nonStrikerId,
      chosen: tapped,
    );
    if (oldId == null || !mounted) return;
    final id = await pickReplacement(
      context,
      c,
      oldId,
      atCrease: {?_strikerId, ?_nonStrikerId},
      onAdd: () => _addPlayers(c.battingTeam!),
    );
    if (id == null || !mounted) return;
    setState(() {
      if (_strikerId == oldId) _strikerId = id;
      if (_nonStrikerId == oldId) _nonStrikerId = id;
    });
    if (!c.notStarted) await c.replaceBatter(oldId, id);
  }

  Future<String?> _changeKeeper() async {
    final c = _controller!;
    final team = c.bowlingTeam!;
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPickerScreen(
          title: 'Change keeper for ${team.name}',
          selected: c.keeperId,
          load: () => [
            for (final id in c.bowlingOptions) PickablePlayer(id, c.nameOf(id)),
          ],
        ),
      ),
    );
    if (id != null && id != c.keeperId) {
      await c.changeDetails({
        'keepers': {...c.details.keepers, team.id: id},
      });
    }
    return id;
  }

  /// The match rules; answers the ones for the next ball, or null.
  Future<MatchRules?> _openRules([MatchRule? lit]) async {
    final c = _controller!;
    final rules = await Navigator.of(context).push<MatchRules>(
      MaterialPageRoute(
        builder: (_) => MatchRulesScreen(
          rules: c.details.rules,
          overs: c.match!.overs,
          lit: lit,
        ),
      ),
    );
    if (rules == null) return null;
    await c.changeDetails({'rules': rules.toJson()});
    return c.rules;
  }

  /* ------------------------------------------------------------- one ball */

  Future<void> _press(PadKey key) async {
    final c = _controller!;
    if (_busy || c.stopped != null) return;
    setState(() => _busy = true);
    try {
      if (key == PadKey.undo) {
        if (!c.canUndo) return;
        final sure = await flowAsk(
          context,
          title: 'Undo?',
          text: c.events.isEmpty
              ? 'Go back to the first innings'
              : 'Undo last ball',
        );
        return sure && mounted ? await _undo() : null;
      }
      if (_strikerId == null) return;
      if (_bowlerId == null) await _nextBowler();
      if (_bowlerId == null || !mounted) return;
      final ball = key == PadKey.out ? await _askOut() : await _askBall(key);
      if (ball != null && mounted) await _record(ball);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// What the key means; null when its question was closed.
  Future<BallInput?> _askBall(PadKey key) async {
    final c = _controller!;
    final rules = c.rules;
    switch (key) {
      case PadKey.dot:
        return _withShot(BallInput.runs(0), ask: rules.wheelDots);
      case PadKey.one || PadKey.two || PadKey.three:
        return _withShot(BallInput.runs(key.index), ask: rules.wheelRuns);
      case PadKey.four:
        return _withShot(BallInput.runs(4), ask: true);
      case PadKey.six:
        return _withShot(BallInput.runs(6), ask: true);
      case PadKey.more:
        final runs = await askRuns(
          context,
          title: 'Runs scored by running',
          note: '*4 and 6 will not be considered boundaries.',
          check: (runs) => runs > mostRunsOfABall
              ? 'That is more than $mostRunsOfABall runs'
              : null,
        );
        return runs == null ? null : BallInput.runs(runs, ran: true);
      case PadKey.wide || PadKey.noBall:
        final noBall = key == PadKey.noBall;
        return chooseWideOrNoBall(
          context,
          noBall: noBall,
          rules: rules,
          onRules: () =>
              _openRules(noBall ? MatchRule.noBallRuns : MatchRule.wideRuns),
        );
      case PadKey.bye || PadKey.legBye:
        final leg = key == PadKey.legBye;
        final runs = await chooseByes(
          context,
          leg: leg,
          keeperName: c.nameOf(c.keeperId),
          onKeeper: () async {
            final id = await _changeKeeper();
            return id == null ? null : c.nameOf(id);
          },
        );
        return runs == null ? null : BallInput.byes(runs, leg: leg);
      case PadKey.undo || PadKey.out:
        return null;
    }
  }

  /// Adds the place on the field when [ask] says so.
  Future<BallInput?> _withShot(BallInput ball, {required bool ask}) async {
    if (!ask) return ball;
    final c = _controller!;
    final rules = c.details.rules;
    final shot = await chooseShotArea(
      context,
      wheelRuns: rules.wheelRuns,
      runs: ball.wicketType == null ? ball.runsBat : null,
      askStroke: rules.wheelStroke,
      leftHanded:
          c.players[_strikerId]?.battingStyle == BattingStyle.leftHanded,
    );
    if (shot == null) return null;
    if (shot.wheelRuns != rules.wheelRuns) {
      await c.changeDetails({
        'rules': rules.copyWith(wheelRuns: shot.wheelRuns).toJson(),
      });
    }
    return ball.withDetails(
      ball.details.copyWith(shot: shot.area, stroke: shot.stroke),
    );
  }

  Future<BallInput?> _askOut([OutKind? known]) async {
    final c = _controller!;
    final kind = known ?? await chooseOutKind(context);
    if (kind == null || !mounted) return null;
    final s = c.state!;
    CreaseBatter batter(String id) {
      final stat = s.batters[id];
      return (
        id: id,
        name: c.nameOf(id),
        score: '${stat?.runs ?? 0}(${stat?.balls ?? 0})',
        faced: (stat?.balls ?? 0) > 0,
      );
    }

    final side = c.bowlingTeam!.id;
    final field = c.bowlingOptions.toSet();
    final bench = kind.isPlain
        ? const <Player>[]
        : [
            for (final player in await c.teamPlayers(side))
              if (!field.contains(player.id)) player,
          ];
    if (!mounted) return null;
    final substitute = c.details.twelfthMen[side];
    final keeper = c.keeperId;
    PickablePlayer fielder(String id) => PickablePlayer(
      id,
      c.nameOf(id),
      badges: [if (id == keeper) 'WK', if (!field.contains(id)) 'Sub'],
    );
    final ball = await askOutDetails(
      context,
      kind: kind,
      rules: c.rules,
      people: OutPeople(
        striker: batter(_strikerId!),
        nonStriker: _nonStrikerId == null ? null : batter(_nonStrikerId!),
        bowlerId: _bowlerId!,
        // The twelfth man is the first of the substitutes.
        fielders: [
          for (final id in {
            ...c.bowlingOptions,
            ?substitute,
            for (final player in bench) player.id,
          })
            fielder(id),
        ],
        toCome: [
          for (final id in s.yetToBat)
            if (id != _strikerId && id != _nonStrikerId) id,
        ],
        nameOf: c.nameOf,
        keeperId: () => c.keeperId,
        onKeeper: _changeKeeper,
      ),
    );
    if (ball == null || !mounted || kind != OutKind.caught) return ball;
    return _withShot(ball, ask: true);
  }

  ScoreAround _around(String batter, String bowler) {
    final c = _controller!;
    return (
      batter: c.state?.batters[batter]?.runs ?? 0,
      team: c.state?.runs ?? 0,
      bowlerWickets: wicketsOfBowler(c.events, bowler),
    );
  }

  Future<void> _record(BallInput input) async {
    final c = _controller!;
    final (striker, bowler) = (_strikerId!, _bowlerId!);
    final side = _side;
    _overlays.stopCard();
    final before = c.state;
    final scoreBefore = _around(striker, bowler);
    await c.record(
      side == null || input.extraType == ExtraType.penalty
          ? input
          : input.withDetails(input.details.copyWith(side: side)),
      strikerId: striker,
      nonStrikerId: _nonStrikerId ?? '',
      bowlerId: bowler,
    );
    if (!mounted) return;
    setState(_followScore);

    final ball = c.events.last;
    final after = _around(striker, bowler);
    if (ball.countsAsWicket) _overlays.wicketFell();
    unawaited(
      _overlays.fire(
        overlayEventsOf(
          ball,
          events: c.events,
          before: scoreBefore,
          after: after,
        ),
      ),
    );
    final milestone = const [200, 150, 100, 50, 30].any(
      (runs) => scoreBefore.batter < runs && after.batter >= runs,
    );
    if (milestone && !ball.isWicket && c.state?.strikerId == striker) {
      _overlays.batterCardSoon();
    }

    final s = c.state!;
    if (s.isComplete) return _inningsOver(s);
    if (ball.isWicket) {
      if (!await _newBatter(before!, s, ball) || !mounted) return;
    }
    _tellPowerPlay(before?.legalBalls ?? 0, s.legalBalls);
    if (c.needsNewBowler) await _nextBowler();
  }

  /// The batters can have run past each other before this wicket.
  static bool _mayHaveCrossed(BallEvent ball) => switch (ball.wicketType) {
    WicketType.caught =>
      ball.fielderId != ball.bowlerId && ball.details.how != 'behind',
    WicketType.runOut => ball.details.how != 'mankad',
    WicketType.obstructing => true,
    _ => false,
  };

  /// After a wicket the scorer chooses who comes in, and that player's card
  /// follows on the overlay. False when the wicket was taken back instead.
  Future<bool> _newBatter(
    InningsState before,
    InningsState now,
    BallEvent wicket,
  ) async {
    final c = _controller!;
    final dismissedId = wicket.dismissedPlayerId ?? wicket.batterId;
    final crease = {before.strikerId, before.nonStrikerId};
    final autoId = [now.strikerId, now.nonStrikerId]
        .where((id) => id != null && !crease.contains(id))
        .firstOrNull;
    // Nobody left the middle (an absent batter), or nobody is left to come.
    if (autoId == null) return true;
    // Someone who retired hurt earlier bats again only when nobody else is left.
    final returning = now.batters[autoId]?.retiredHurt ?? false;
    String? choice;
    while (choice == null) {
      choice = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => PlayerPickerScreen(
            title: 'Select next batter',
            heading: 'Yet to bat',
            done: 'Continue Scoring',
            confirm: true,
            actions: [
              FlowCircleButton(
                icon: Icons.settings_outlined,
                tooltip: 'Match rules',
                onTap: _openRules,
              ),
            ],
            load: () => [
              for (final id in c.battingOrder)
                if (c.state?.batters[id] case final batter?
                    when !crease.contains(id) &&
                        id != dismissedId &&
                        !batter.isOut &&
                        (returning || !batter.retiredHurt))
                  PickablePlayer(
                    id,
                    c.nameOf(id),
                    note: batter.retiredHurt
                        ? 'Retired hurt'
                        : id == autoId
                        ? 'Next in batting order'
                        : null,
                  ),
            ],
            onAdd: () => _addPlayers(c.battingTeam!),
            foot:
                '${c.battingTeam?.name ?? ''}: ${now.runs}/${now.wickets} at ${now.oversText}',
          ),
        ),
      );
      if (!mounted) return false;
      if (choice != null) break;
      // Back: the wicket was a mistake, or somebody has to come in.
      final undo = await flowAsk(
        context,
        title: 'Undo?',
        text: 'Undo last ball',
      );
      if (!mounted) return false;
      if (undo) {
        await _undo();
        return false;
      }
    }
    if (choice != autoId) await c.chooseIncomingBatter(choice, autoId);
    if (!mounted) return false;
    setState(_followScore);
    final (striker, other) = (_strikerId, _nonStrikerId);
    if (striker != null && other != null && _mayHaveCrossed(wicket)) {
      final id = await askWhoIsOnStrike(
        context,
        c,
        striker: striker,
        nonStriker: other,
      );
      if (!mounted) return false;
      if (id == other) _swapEnds();
    }
    if (_strikerId == choice) _overlays.batterCardSoon();
    return true;
  }

  void _tellPowerPlay(int before, int now) {
    if (now == before || now % 6 != 0) return;
    final match = _controller!.match!;
    final over = now ~/ 6;
    final (was, next) = (match.powerPlayOf(over), match.powerPlayOf(over + 1));
    if (was == next) return;
    final text = next > 0
        ? 'Power Play $next begins now.'
        : was > 1
        ? 'Power Play $was is over.'
        : 'Power Play is over after $over ${over == 1 ? 'over' : 'overs'}.';
    flowToast(context, text);
  }

  Future<void> _undo() async {
    final c = _controller!;
    _overlays.stopCard();
    final ball = c.events.lastOrNull;
    // The next ball gets the same id, so its highlight has to go.
    for (final id in _marked.remove(ball?.id) ?? const <String>[]) {
      unawaited(const HighlightApi().remove(id).catchError((_) {}));
    }
    final innings = c.currentInnings?.id;
    await c.undo();
    if (!mounted) return;
    setState(() {
      if (c.currentInnings?.id != innings) {
        _opened = true;
        _followScore();
      } else if (ball != null && (ball.isDelivery || ball.isWicket)) {
        // Exactly as it was before that ball.
        _strikerId = ball.batterId;
        _nonStrikerId = ball.nonStrikerId.isEmpty ? null : ball.nonStrikerId;
        _bowlerId = ball.bowlerId;
      }
    });
  }

  /* -------------------------------------------------------------- the end */

  Future<void> _inningsOver(InningsState s) async {
    final c = _controller!;
    if (c.inningsList.length == 1) {
      final start = await flowAsk(
        context,
        title: 'Innings complete',
        text:
            '${c.battingTeam?.name ?? 'Batting side'} finished on '
            '${s.runs}/${s.wickets} in ${s.oversText} overs.',
        no: 'Review',
        yes: 'Start 2nd innings',
      );
      if (!start || !mounted) return;
      await c.startSecondInnings();
      if (mounted) setState(_newInnings);
    } else {
      final finish = await flowAsk(
        context,
        title: 'Match complete',
        text: c.buildResultText(),
        no: 'Review',
        yes: 'Save result',
      );
      if (finish && mounted) await _finishMatch();
    }
  }

  /// Saves the result first, so the page behind shows it on return.
  Future<void> _finishMatch([MatchEnding? ending]) async {
    setState(() => _saving = true);
    final result = await _controller!.finishMatch(ending);
    if (!mounted || result.isStopped) return;
    if (!result.isSaved) {
      flowWarn(context, result.message);
    }
    _leaveTo(ScorecardScreen(matchId: widget.matchId));
  }

  Future<void> _endInnings() async {
    final c = _controller!;
    final why = await askEndInnings(context, c);
    if (why == null || !mounted) return;
    final chase = c.currentInnings?.number == 2;
    await c.endInnings(why);
    if (!mounted) return;
    if (chase) return _finishMatch();
    setState(_newInnings);
  }

  Future<void> _endMatch() async {
    final ending = await askEndMatch(context, _controller!);
    if (ending != null && mounted) await _finishMatch(ending);
  }

  Future<void> _deleteMatch() => confirmDeleteMatch(
    context,
    matchId: widget.matchId,
    title:
        '${_controller?.teamA?.name ?? 'Team A'} vs ${_controller?.teamB?.name ?? 'Team B'}',
  );

  /* ------------------------------------------- back, settings, shortcuts */

  /// The back arrow: why does scoring stop?
  Future<void> _back() async {
    if (_scaffold.currentState?.isEndDrawerOpen ?? false) {
      _scaffold.currentState!.closeEndDrawer();
      return;
    }
    if (_busy) return;
    await _matchStatus(leaving: true);
  }

  Future<void> _matchStatus({required bool leaving}) async {
    final c = _controller!;
    final choice = await chooseMatchStatus(
      context,
      current: c.details.breakStatus,
      leaving: leaving,
    );
    if (choice == null || !mounted) return;
    switch (choice.pause) {
      case null:
        _leave();
      case MatchPause.mistake:
        await _tool(_editScorecard, edited: true);
      case MatchPause.changeScorer:
        await _changeScorer();
      case MatchPause.problem:
        await showSupportContact(context);
      case MatchPause.testing:
        await _deleteMatch();
      case _:
        await c.changeDetails({'break': choice.text});
        if (leaving && mounted) _leave();
    }
  }

  Future<void> _editScorecard() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => EditScorecardScreen(
        controller: _controller!,
        onOfficials: _officials,
      ),
    ),
  );

  Future<void> _changeScorer() async {
    final c = _controller!;
    final change = await showChangeScorer(
      context,
      controller: c,
      client: AppScope.of(context).repository.client,
      scorer: AppScope.of(context).userName,
    );
    if (!mounted) return;
    switch (change) {
      case ScorerChange.moved:
        // The server says so as well, and scoring stops here.
        await c.checkScorer();
      case ScorerChange.officials:
        await _officials();
      case null:
        break;
    }
  }

  Future<void> _officials() async {
    final client = AppScope.of(context).repository.client;
    final overlay = Navigator.of(context, rootNavigator: true).overlay!;
    var there = const <({String role, String name})>[];
    try {
      final items = (await client.v1(
        'GET',
        '/matches/${widget.matchId}/officials',
      ))['items'];
      there = [
        if (items is List)
          for (final item in items)
            if (item is Map) (role: '${item['role']}', name: '${item['name']}'),
      ];
    } on ApiException {
      // The page works without them.
    }
    if (!mounted) return;
    final chosen = await Navigator.of(context).push<ChosenOfficials>(
      MaterialPageRoute(builder: (_) => MatchOfficialsScreen(there: there)),
    );
    if (chosen == null || chosen.isEmpty) return;
    final saved = await client.assignMatchOfficials(
      matchId: widget.matchId,
      officials: officialsToSend(chosen),
    );
    flowToastOn(
      overlay,
      saved
          ? 'Match officials saved.'
          : 'The officials could not be saved. Please try again.',
      good: saved,
    );
  }

  Future<void> _powerPlays() async {
    final c = _controller!;
    final match = c.match!;
    final chosen = c.details.powerPlays;
    final plays = await Navigator.of(context).push<List<List<int>>>(
      MaterialPageRoute(
        builder: (_) => PowerPlayScreen(
          overs: match.overs,
          chosen: chosen.isNotEmpty
              ? chosen
              : [
                  [for (var i = 1; i <= (match.powerPlay ?? 0); i++) i],
                ],
        ),
      ),
    );
    if (plays == null) return;
    await c.changeDetails(
      {'powerPlays': plays},
      powerPlay: plays.first.length,
    );
  }

  Future<void> _option(ScoringOption option) async {
    final c = _controller!;
    if (_busy || c.stopped != null) return;
    setState(() => _busy = true);
    try {
      switch (option) {
        case ScoringOption.editScorecard:
          await _tool(_editScorecard, edited: true);
        case ScoringOption.changeOvers:
          await _tool(() => changeMatchOvers(context, c));
        case ScoringOption.rules:
          await _tool(_openRules);
        case ScoringOption.reviseTarget:
          await _tool(
            () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => ReviseTargetScreen(controller: c),
              ),
            ),
          );
        case ScoringOption.bonusRuns || ScoringOption.penaltyRuns:
          await _tool(
            () => giveTeamRuns(
              context,
              c,
              penalty: option == ScoringOption.penaltyRuns,
            ),
          );
        case ScoringOption.endInnings:
          await _endInnings();
        case ScoringOption.endMatch:
          await _endMatch();
        case ScoringOption.changeSquad:
          await _tool(
            () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => ChangeSquadScreen(
                  controller: c,
                  inTheMiddle: {?_strikerId, ?_nonStrikerId, ?_bowlerId},
                ),
              ),
            ),
          );
        case ScoringOption.changeBowler:
          await _changeBowler();
        case ScoringOption.replaceBatters:
          if (_strikerId == null) return;
          await _replaceBatter();
        case ScoringOption.retiredHurt:
          if (_strikerId == null) return;
          if (_bowlerId == null) await _nextBowler();
          if (_bowlerId == null || !mounted) return;
          final ball = await _askOut(OutKind.retiredHurt);
          if (ball != null && mounted) await _record(ball);
        case ScoringOption.changeScorer:
          await _changeScorer();
        case ScoringOption.officials:
          await _officials();
        case ScoringOption.powerPlay:
          await _tool(_powerPlays);
        case ScoringOption.breaks:
          await _matchStatus(leaving: false);
        case ScoringOption.notes:
          await _tool(() => addScorerNote(context, c));
        case ScoringOption.help:
          await Navigator.of(
            context,
          ).push<void>(MaterialPageRoute(builder: (_) => const HelpScreen()));
        case ScoringOption.shareApp:
          await shareWithPhone(
            'Score your cricket matches live with ActiScore: ${publicLink('/')}',
          );
        case ScoringOption.deleteMatch:
          await _deleteMatch();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shortcuts() async {
    final c = _controller!;
    final over = c.state?.isComplete ?? false;
    final choice = await showScoringShortcuts(
      context,
      replay: _replay,
      graphics: _overlays.templates,
      onGraphic: (graphic) => unawaited(_overlays.show(graphic)),
      off: {
        if (c.notStarted) ScoringShortcut.highlight,
        if (_nonStrikerId == null || over) ScoringShortcut.swap,
        if (over) ScoringShortcut.bowler,
      },
    );
    if (!mounted) return;
    switch (choice) {
      case ScoringShortcut.highlight:
        await _markHighlight();
      case ScoringShortcut.swap:
        _swapEnds();
      case ScoringShortcut.bowler:
        await _changeBowler();
      case ScoringShortcut.scorecard:
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ScorecardScreen(matchId: widget.matchId),
          ),
        );
      case ScoringShortcut.highlights:
        _openHighlights();
      case null:
        break;
    }
  }

  Future<void> _share() {
    final c = _controller!;
    final s = c.state!;
    return showShareSheet(
      context,
      title: '${c.teamA?.name ?? 'Team A'} vs ${c.teamB?.name ?? 'Team B'}',
      lines: [
        '${c.battingTeam?.name ?? ''} ${s.runs}/${s.wickets} (${s.oversText})',
        if (s.target != null) _chaseLine(s),
      ],
      link: publicLink('/m/${widget.matchId}'),
    );
  }

  Future<void> _copyId() async {
    await Clipboard.setData(ClipboardData(text: widget.matchId));
    if (!mounted) return;
    flowToast(context, 'Match ID copied');
  }

  /* ----------------------------------------------------------- highlights */

  /// Highlights marked on this phone, by ball: an undone ball loses them.
  final Map<String, List<String>> _marked = {};

  /// Marks the last ball as a highlight. It has its own request that nothing
  /// waits for, so the next ball can be entered straight away.
  Future<void> _markHighlight() async {
    final c = _controller!;
    final ball = c.events.where((e) => e.isDelivery || e.isWicket).lastOrNull;
    if (ball == null) return;
    final at = c.lastBallAt;
    final guess = suggestHighlight(
      ball,
      batterRuns: c.state?.batters[ball.batterId]?.runs ?? 0,
    );
    final team = c.battingTeam?.name ?? '';
    final chosen = await showModalBottomSheet<MarkedMoment>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => MarkHighlightSheet(
        event: guess?.event,
        player: (
          id: guess?.playerId ?? ball.batterId,
          name: c.nameOf(guess?.playerId ?? ball.batterId),
        ),
        where: [
          if (c.state case final state?) ...[
            'After ${state.oversText} overs',
            '$team ${state.runs}/${state.wickets}'.trim(),
          ],
        ].join(' · '),
        scoredAt: at,
        loadPlayers: () =>
            matchPlayers(AppScope.of(context).repository, widget.matchId),
        loadMatch: () => const HighlightApi().ofMatch(widget.matchId),
      ),
    );
    if (chosen != null) unawaited(_sendHighlight(ball.id, at, chosen));
  }

  Future<void> _sendHighlight(
    String ballId,
    DateTime? at,
    MarkedMoment chosen,
  ) async {
    try {
      final saved = await const HighlightApi().mark(
        widget.matchId,
        event: chosen.event,
        playerId: chosen.player.id,
        ballRef: ballId,
        ago: at == null ? null : DateTime.now().difference(at),
        leadSeconds: chosen.leadSeconds,
        clipSeconds: chosen.clipSeconds,
      );
      _marked.putIfAbsent(ballId, () => []).add(saved.id);
      if (!mounted) return;
      _say(
        saved.video == null
            ? 'Marked. Add the YouTube link to show it.'
            : 'Highlight marked',
        'View',
        _openHighlights,
      );
    } catch (err) {
      if (!mounted) return;
      _say(
        friendlyError(err),
        'Try again',
        () => unawaited(_sendHighlight(ballId, at, chosen)),
      );
    }
  }

  void _say(String text, String action, VoidCallback onAction) =>
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
            persist: false,
            action: SnackBarAction(label: action, onPressed: onAction),
          ),
        );

  void _openHighlights() {
    final c = _controller;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MatchHighlightsScreen(
          matchId: widget.matchId,
          title: '${c?.teamA?.name ?? 'Team A'} vs ${c?.teamB?.name ?? 'Team B'}',
        ),
      ),
    );
  }

  /* ----------------------------------------------------------------- look */

  String _chaseLine(InningsState s) {
    final c = _controller!;
    final need = s.runsNeeded ?? 0;
    final team = c.battingTeam?.name ?? 'They';
    if (need <= 0) return '$team reached the target of ${s.target}';
    final how = c.details.isRevised && c.details.revisedBy.isNotEmpty
        ? ' (${c.details.revisedBy})'
        : '';
    final balls = s.ballsRemaining;
    return '$team need ${runsInWords(need)} in $balls ${balls == 1 ? 'ball' : 'balls'}$how';
  }

  List<Widget> _chips(InningsState s) {
    final c = _controller!;
    final match = c.match!;
    final next = s.legalBalls ~/ 6 + 1;
    final play = next > s.oversLimit ? 0 : match.powerPlayOf(next);
    var left = 0;
    if (play > 0) {
      left = 6 - s.legalBalls % 6;
      for (var over = next + 1; over <= s.oversLimit; over++) {
        if (match.powerPlayOf(over) == play) left += 6;
      }
    }
    Widget chip(String text, {Key? key, bool lit = false}) => Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: lit ? const Color(0xFFFFB020) : const Color(0x33FFFFFF),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: lit ? const Color(0xFF15181C) : Colors.white,
        ),
      ),
    );
    return [
      if (play > 0)
        chip(
          'POWER PLAY${play > 1 ? ' $play' : ''} · $left ${left == 1 ? 'ball' : 'balls'} left',
          key: const Key('power-play-chip'),
          lit: true,
        ),
      chip('CRR ${s.runRate.toStringAsFixed(2)}'),
      if (s.requiredRate case final rate? when (s.runsNeeded ?? 0) > 0)
        chip('RRR ${rate.toStringAsFixed(2)}'),
    ];
  }

  Widget? _notice() {
    final c = _controller!;
    final pause = c.details.breakStatus;
    final waiting = c.waiting;
    if (pause.isEmpty && waiting.isEmpty) return null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: const Color(0xD926292C),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            waiting.isNotEmpty
                ? Icons.cloud_off_rounded
                : Icons.pause_circle_outline_rounded,
            color: const Color(0xFFFFB020),
            size: 21,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              waiting.isNotEmpty ? waiting : 'Break: $pause',
              style: const TextStyle(fontSize: 12.5, color: Colors.white),
            ),
          ),
          if (waiting.isEmpty)
            TextButton(
              onPressed: () => unawaited(c.changeDetails({'break': null})),
              child: const Text('Resume'),
            ),
        ],
      ),
    );
  }

  Widget _waitingPage(Widget body) => Scaffold(
    appBar: AppBar(title: const Text('Scoring')),
    body: body,
  );

  @override
  Widget build(BuildContext context) {
    final instead = _instead;
    if (instead != null) return instead;
    final gate = _gate;
    if (gate != null) return _gateView(gate);
    if (_saving) {
      return _waitingPage(
        const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Saving the result…'),
            ],
          ),
        ),
      );
    }
    final c = _controller;
    if (c == null || c.loading) return _waitingPage(const ScoringSkeleton());
    final (teamA, teamB) = (c.teamA, c.teamB);
    if (c.match == null || teamA == null || teamB == null) {
      return _waitingPage(const Center(child: Text('Match not found')));
    }
    if (c.needsToss) {
      return TossScreen(
        teamA: teamA,
        teamB: teamB,
        onPlay: c.setToss,
        onLeave: _leave,
      );
    }
    final s = c.state!;
    if (!_opened) {
      return StartInningsScreen(
        key: ValueKey(c.currentInnings!.id),
        batting: c.battingTeam!,
        bowling: c.bowlingTeam!,
        battingOrder: () => c.battingOrder,
        bowlingOptions: () => c.bowlingOptions,
        nameOf: c.nameOf,
        target: s.target,
        striker: _strikerId,
        nonStriker: _nonStrikerId,
        bowler: _bowlerId,
        onRules: () => unawaited(_openRules()),
        onLeave: _leave,
        onAddPlayers: _addPlayers,
        onStart: (striker, nonStriker, bowler) {
          setState(() {
            _strikerId = striker;
            _nonStrikerId = nonStriker;
            _bowlerId = bowler;
            _opened = true;
          });
          unawaited(_lookAtBattery());
        },
      );
    }
    return _scoringPage(c, s);
  }

  Widget _scoringPage(MatchController c, InningsState s) {
    HeadPlayer batter(String? id) {
      final stat = s.batters[id];
      return (
        id: id,
        name: c.nameOf(id),
        figures: '${stat?.runs ?? 0}(${stat?.balls ?? 0})',
        // Somebody who has not faced a ball can still be another one.
        canReplace: !s.isComplete && (stat?.balls ?? 0) == 0,
      );
    }

    final bowling = s.bowlers[_bowlerId];
    final betweenOvers = c.notStarted || c.needsNewBowler;
    final height = (MediaQuery.sizeOf(context).height * 0.33).clamp(184, 290);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_back());
      },
      child: FlowTheme(
        child: Scaffold(
          key: _scaffold,
          endDrawer: ScoringDrawer(onChosen: _option),
          endDrawerEnableOpenDragGesture: false,
          body: Column(
            children: [
              Expanded(
                child: ScoringHead(
                  state: s,
                  teamName: c.battingTeam?.name ?? '',
                  overs: s.oversLimit,
                  line: s.target != null
                      ? _chaseLine(s)
                      : '${c.teamFor(c.match!.tossWinnerId)?.name ?? 'Team'} won the toss and '
                            'elected to ${c.match!.tossDecision.name}',
                  matchId: widget.matchId,
                  striker: batter(_strikerId),
                  nonStriker: _nonStrikerId == null
                      ? null
                      : batter(_nonStrikerId),
                  bowler: (
                    id: _bowlerId,
                    name: c.nameOf(_bowlerId),
                    figures: bowling == null
                        ? '0.0-0-0-0'
                        : '${bowling.oversText}-${bowling.maidens}-${bowling.runs}-${bowling.wickets}',
                    canReplace: false,
                  ),
                  balls: [
                    for (final ball in ballsOfThisOver(c.events))
                      if (ball.display.isNotEmpty) ball,
                  ],
                  side: _side,
                  onSide: _bowlerId != null && !s.isComplete
                      ? (side) => setState(() => _sides[_bowlerId!] = side)
                      : null,
                  askSide: betweenOvers && _side == null,
                  onLowBattery: _battery == null ? null : _tellBattery,
                  chips: _chips(s),
                  notice: _notice(),
                  onBack: _back,
                  onShare: _share,
                  onSettings: () => _scaffold.currentState?.openEndDrawer(),
                  onReplace: (id) {
                    if (!_busy) unawaited(_replaceBatter(id));
                  },
                  onSwap: _swapEnds,
                  onBowler: () {
                    if (!_busy && !s.isComplete) unawaited(_changeBowler());
                  },
                  onCopy: _copyId,
                  onBall: (_) {
                    if (!_busy) {
                      unawaited(_option(ScoringOption.editScorecard));
                    }
                  },
                ),
              ),
              if (s.isComplete)
                _OverPanel(
                  title: c.inningsList.length == 1
                      ? 'Innings complete'
                      : c.buildResultText(),
                  score: '${s.runs}/${s.wickets} (${s.oversText})',
                  next: c.inningsList.length == 1
                      ? 'Start 2nd innings'
                      : 'Save result',
                  height: height.toDouble(),
                  onUndo: () => unawaited(_press(PadKey.undo)),
                  onNext: () => unawaited(_inningsOver(s)),
                )
              else
                ScoringPad(
                  height: height.toDouble(),
                  canScore: !_busy,
                  canUndo: !_busy && c.canUndo,
                  onKey: (key) => unawaited(_press(key)),
                ),
              ShortcutsBar(
                synced: _syncedTimer?.isActive ?? false,
                onTap: () {
                  if (!_busy) unawaited(_shortcuts());
                },
              ),
              ColoredBox(
                color: const Color(0xFF6E7378),
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).bottom,
                  width: double.infinity,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// In place of the keys once an innings is over.
class _OverPanel extends StatelessWidget {
  const _OverPanel({
    required this.title,
    required this.score,
    required this.next,
    required this.height,
    required this.onUndo,
    required this.onNext,
  });

  final String title;
  final String score;
  final String next;
  final double height;
  final VoidCallback onUndo;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.flag_rounded, size: 34, color: flowTeal),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(score, style: TextStyle(fontSize: 14, color: flowMuted)),
                ],
              ),
            ),
          ),
        ),
        FlowSplitBar(
          safe: false,
          quiet: 'Undo last ball',
          onQuiet: onUndo,
          label: next,
          onPressed: onNext,
        ),
      ],
    ),
  );
}
