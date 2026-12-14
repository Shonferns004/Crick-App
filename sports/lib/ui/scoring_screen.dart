import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/models.dart';
import '../data/replay_api.dart';
import '../domain/scoring_engine.dart';
import '../state/app_state.dart';
import '../state/match_controller.dart';
import 'overlay_event_map.dart';
import 'scorecard_screen.dart';
import 'skeletons.dart';
import 'theme.dart';
import 'widgets.dart';

class ScoringScreen extends StatefulWidget {
  const ScoringScreen({super.key, required this.matchId});

  final String matchId;

  @override
  State<ScoringScreen> createState() => _ScoringScreenState();
}

class _ScoringScreenState extends State<ScoringScreen> {
  MatchController? _controller;
  bool _started = false;
  bool _busy = false;

  String? _strikerId;
  String? _nonStrikerId;
  String? _bowlerId;
  bool _askedOpeners = false;

  static const int _eventOverlayDuration = 5000;
  static const Duration _batterCardDelay = Duration(milliseconds: 5200);

  Timer? _batterCardTimer;
  DateTime? _wicketAt;

  List<RemoteOverlayPackage> _overlayPackages = const [];
  Future<List<RemoteOverlayPackage>>? _overlayPackagesFuture;

  ReplayStatus? _replay;
  Timer? _replayPoll;
  bool _replayBusy = false;
  double _replaySpeed = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _controller = MatchController(
        AppScope.of(context).repository,
        widget.matchId,
      );
      _controller!.addListener(_onController);
      _controller!.load().then((_) => _afterLoad());
      unawaited(_warmOverlayPackages());
      unawaited(_pollReplay());
      _replayPoll = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_pollReplay()),
      );
    }
  }

  @override
  void dispose() {
    _batterCardTimer?.cancel();
    _replayPoll?.cancel();
    _controller?.removeListener(_onController);
    _controller?.dispose();
    super.dispose();
  }

  void _onController() {
    if (mounted) setState(() {});
  }

  void _afterLoad() {
    if (!mounted) return;
    final c = _controller!;
    if (!c.needsOpeningSelection && !_askedOpeners) {
      _askedOpeners = true;
      _syncFromState();
    }
  }

  void _syncFromState() {
    final s = _controller?.state;
    if (s == null) return;
    _strikerId = s.strikerId ?? _strikerId;
    _nonStrikerId = s.nonStrikerId ?? _nonStrikerId;
    _bowlerId = s.bowlerId ?? _bowlerId;
  }

  // --------------------------------------------------------------- overlays
  Future<void> _warmOverlayPackages() async {
    _overlayPackagesFuture ??= ApiClient().overlayPackages();
    final packages = await _overlayPackagesFuture!;
    if (!mounted) return;
    if (!identical(packages, _overlayPackages)) {
      setState(() => _overlayPackages = packages);
    }
  }

  Future<void> _pollReplay() async {
    try {
      final status = await ReplayApi().status(widget.matchId);
      if (mounted) setState(() => _replay = status);
    } catch (_) {
      if (mounted) setState(() => _replay = ReplayStatus.disconnected(widget.matchId));
    }
  }

  Future<void> _startReplay({String eventType = ''}) async {
    if (_replayBusy) return;
    setState(() => _replayBusy = true);
    try {
      final status = await ReplayApi().start(
        matchId: widget.matchId,
        eventType: eventType,
        speed: _replaySpeed,
        camera: _replay?.camera ?? 'auto',
        bufferSeconds: _replay?.bufferSeconds ?? 30,
      );
      if (mounted) setState(() => _replay = status);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Replay: $err')),
        );
      }
    } finally {
      if (mounted) setState(() => _replayBusy = false);
    }
  }

  Future<void> _cancelReplay() async {
    if (_replayBusy) return;
    setState(() => _replayBusy = true);
    try {
      final status = await ReplayApi().cancel(
        widget.matchId,
        requestId: _replay?.requestId,
      );
      if (mounted) setState(() => _replay = status);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Replay: $err')),
        );
      }
    } finally {
      if (mounted) setState(() => _replayBusy = false);
    }
  }

  /// The overlay package chosen for this match, if it is published.
  RemoteOverlayPackage? get _activeOverlayPackage {
    final slug = _controller?.match?.overlaySlug.trim() ?? '';
    if (slug.isEmpty || slug == 'builtin') return null;
    for (final package in _overlayPackages) {
      if (package.slug == slug) return package;
    }
    return null;
  }

  /// Every template the selected theme ships, so the scorer can cue any of
  /// them — scoreboard, ticker, intros, event cards and custom graphics.
  List<RemoteOverlayGraphic> get _overlayTemplateGraphics {
    final package = _activeOverlayPackage;
    if (package == null) return const [];
    final seen = <String>{};
    return [
      for (final graphic in package.graphics)
        if (seen.add(graphic.key)) graphic,
    ];
  }

  /// Persistent graphics (scoreboard, ticker, summaries) stay on screen; event
  /// cards and intros play once and return to the base graphic.
  Future<void> _showOverlayTemplate(RemoteOverlayGraphic graphic) async {
    _batterCardTimer?.cancel();
    await ApiClient().showOverlayGraphic(
      matchId: widget.matchId,
      graphic: graphic.key,
      transient: isTransientOverlayGraphic(graphic),
      duration: _eventOverlayDuration,
    );
  }

  /// The batter who is still in after the wicket, i.e. the one who did not get
  /// out. The incoming batter takes the other end.
  String? _survivingBatterId(InningsState? before, String dismissedId) {
    final candidates = <String>[
      if (before?.strikerId != null) before!.strikerId!,
      if (before?.nonStrikerId != null) before!.nonStrikerId!,
    ];
    for (final id in candidates) {
      if (id != dismissedId) return id;
    }
    return null;
  }

  Duration _batterCardRemaining() {
    final started = _wicketAt;
    if (started == null) return _batterCardDelay;
    final remaining = _batterCardDelay - DateTime.now().difference(started);
    return remaining < const Duration(milliseconds: 800)
        ? const Duration(milliseconds: 800)
        : remaining;
  }

  /// Let the wicket graphic finish before the new batter's card comes up.
  void _scheduleBatterCard({Duration delay = _batterCardDelay}) {
    _batterCardTimer?.cancel();
    _batterCardTimer = Timer(delay, () {
      _batterCardTimer = null;
      unawaited(_fireBatterCard());
    });
  }

  /// Shows the incoming batter's card — but only when the selected theme
  /// actually has a batter/player template.
  Future<void> _fireBatterCard() async {
    final slug = _controller?.match?.overlaySlug.trim() ?? '';
    if (slug.isEmpty || slug == 'builtin') return;
    if (_overlayPackages.isEmpty) await _warmOverlayPackages();
    final package = _activeOverlayPackage;
    if (package == null) return;
    final key =
        overlayKeyForEvent(package, 'batterStats') ??
        overlayKeyForEvent(package, 'playerIntro');
    if (key == null) return;
    await ApiClient().showOverlayGraphic(
      matchId: widget.matchId,
      graphic: key,
      transient: true,
      duration: 6000,
    );
  }

  Future<void> _undo() async {
    _batterCardTimer?.cancel();
    _wicketAt = null;
    await _controller?.undo();
    _syncFromState();
  }

  /// After a wicket the scorer gets a "next batter" sheet. Choosing a batter
  /// swaps their batting position, then the card follows that player.
  Future<void> _handleNewBatter({
    required InningsState state,
    required InningsState? before,
    required String dismissedId,
  }) async {
    final c = _controller!;
    final survivingId = _survivingBatterId(before, dismissedId);
    final available = <String>[
      for (final id in c.battingOrder)
        if (id != survivingId && !(state.batters[id]?.isOut ?? true)) id,
    ];
    if (available.isEmpty) return;
    final autoId = <String>[
      if (state.strikerId != null) state.strikerId!,
      if (state.nonStrikerId != null) state.nonStrikerId!,
    ].firstWhere((id) => id != survivingId, orElse: () => available.first);
    final choice = await _pickNextBatter(available, autoId);
    if (choice != autoId) {
      await c.chooseIncomingBatter(choice, autoId);
      if (!mounted) return;
      _syncFromState();
      setState(() {});
    }
    final current = c.state;
    if (current != null && current.strikerId == choice) {
      _scheduleBatterCard(delay: _batterCardRemaining());
    }
  }

  Future<String> _pickNextBatter(List<String> available, String autoId) async {
    final c = _controller!;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Icon(Icons.person_add_alt_1, size: 18),
                    SizedBox(width: 8),
                    Text(
                      'Next batter',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final id in available)
                      ListTile(
                        title: Text(c.nameOf(id)),
                        subtitle: id == autoId
                            ? const Text('Next in batting order')
                            : null,
                        trailing: id == autoId
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () => Navigator.pop(sheetContext, id),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    return chosen ?? autoId;
  }

  /// Fires the first event template the theme actually has, then stops.
  /// Missing templates are skipped silently.
  Future<void> _fireOverlayEvents(List<String> eventIds) async {
    if (eventIds.isEmpty) return;
    final slug = _controller?.match?.overlaySlug.trim() ?? '';
    if (slug.isEmpty || slug == 'builtin') return;
    if (_overlayPackages.isEmpty) {
      await _warmOverlayPackages();
    }
    final package = _activeOverlayPackage;
    if (package == null) return;
    for (final eventId in eventIds) {
      final key = overlayKeyForEvent(package, eventId);
      if (key == null) continue;
      await ApiClient().showOverlayGraphic(
        matchId: widget.matchId,
        graphic: key,
        transient: true,
        duration: _eventOverlayDuration,
      );
      return;
    }
  }

  /// Ordered by priority: one ball shows one overlay.
  List<String> _overlayEventsForBall({
    required String bowlerId,
    required int runsBat,
    required ExtraType extraType,
    required bool isWicket,
    required int beforeBatterRuns,
    required int afterBatterRuns,
    required int beforeBowlerWickets,
    required int afterBowlerWickets,
    required int beforeTeamRuns,
    required int afterTeamRuns,
    required List<BallEvent> events,
  }) {
    final ids = <String>[];

    final bowlerBalls = events
        .where((event) => event.bowlerId == bowlerId)
        .toList();
    if (bowlerBalls.length >= 3) {
      final lastThree = bowlerBalls.sublist(bowlerBalls.length - 3);
      if (lastThree.every(
        (event) => event.isWicket && event.wicketType?.creditedToBowler == true,
      )) {
        ids.add('hatTrick');
      }
    }

    if (beforeBowlerWickets < 5 && afterBowlerWickets >= 5) {
      ids.add('fiveWicket');
    }
    if (beforeBowlerWickets < 3 && afterBowlerWickets >= 3) {
      ids.add('threeWicket');
    }
    if (isWicket) ids.add('wicket');

    if (extraType == ExtraType.wide) {
      ids.add('wide');
    } else if (extraType == ExtraType.noBall) {
      ids.add('noBall');
    } else if (extraType == ExtraType.bye) {
      ids.add('bye');
    } else if (extraType == ExtraType.legBye) {
      ids.add('legBye');
    } else if (extraType == ExtraType.penalty) {
      ids.add('penalty');
    }

    for (final runs in const [200, 150, 100, 50, 30]) {
      if (beforeBatterRuns < runs && afterBatterRuns >= runs) {
        ids.add('batter$runs');
      }
    }
    for (final runs in const [200, 150, 100, 50]) {
      if (beforeTeamRuns < runs && afterTeamRuns >= runs) {
        ids.add('team$runs');
      }
    }

    if (extraType == ExtraType.none) {
      if (runsBat == 6) ids.add('six');
      if (runsBat == 4) ids.add('four');
    }
    return ids;
  }

  int _bowlerWicketCount(List<BallEvent> events, String bowlerId) => events
      .where(
        (event) =>
            event.bowlerId == bowlerId &&
            event.isWicket &&
            event.wicketType?.creditedToBowler == true,
      )
      .length;

  // --------------------------------------------------------------- openers
  Future<void> _pickOpeners() async {
    final c = _controller!;
    final result = await showModalBottomSheet<(String, String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SelectionSheet(
        title: 'Opening line-up',
        battingOrder: c.battingOrder,
        bowlingOptions: c.bowlingOptions,
        players: c.players,
      ),
    );
    if (result != null) {
      setState(() {
        _strikerId = result.$1;
        _nonStrikerId = result.$2;
        _bowlerId = result.$3;
        _askedOpeners = true;
      });
    }
  }

  Future<void> _pickBowler() async {
    final c = _controller!;
    final lastBowler = c.state?.bowlerId;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Next over — choose bowler',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            ...c.bowlingOptions.map(
              (id) => ListTile(
                enabled: id != lastBowler,
                title: Text(c.nameOf(id)),
                subtitle: id == lastBowler
                    ? const Text('Bowled the last over')
                    : null,
                onTap: id == lastBowler
                    ? null
                    : () => Navigator.pop(context, id),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice != null) setState(() => _bowlerId = choice);
  }

  // ---------------------------------------------------------------- record
  Future<void> _record({
    int runsBat = 0,
    int extraRuns = 0,
    ExtraType extraType = ExtraType.none,
    WicketType? wicketType,
    String? dismissedPlayerId,
  }) async {
    final c = _controller!;
    if (_busy) return;
    _batterCardTimer?.cancel();
    _wicketAt = null;
    if (_strikerId == null ||
        _nonStrikerId == null ||
        c.needsOpeningSelection) {
      await _pickOpeners();
      if (_strikerId == null) return;
    }
    if (_bowlerId == null) {
      await _pickBowler();
      if (_bowlerId == null) return;
    }
    final striker = _strikerId!;
    final nonStriker = _nonStrikerId!;
    final bowler = _bowlerId!;

    final before = c.state;
    final beforeEvents = List<BallEvent>.of(c.events);
    final beforeBatterRuns = before?.batters[striker]?.runs ?? 0;
    final beforeBowlerWickets = _bowlerWicketCount(beforeEvents, bowler);
    final beforeTeamRuns = before?.runs ?? 0;

    setState(() => _busy = true);
    await c.recordBall(
      strikerId: striker,
      nonStrikerId: nonStriker,
      bowlerId: bowler,
      runsBat: runsBat,
      extraRuns: extraRuns,
      extraType: extraType,
      wicketType: wicketType,
      dismissedPlayerId: dismissedPlayerId,
    );
    if (!mounted) return;
    _syncFromState();
    setState(() => _busy = false);
    if (wicketType != null) _wicketAt = DateTime.now();

    final after = c.state;
    final afterBatterRuns = after?.batters[striker]?.runs ?? 0;
    unawaited(
      _fireOverlayEvents(
        _overlayEventsForBall(
          bowlerId: bowler,
          runsBat: runsBat,
          extraType: extraType,
          isWicket: wicketType != null,
          beforeBatterRuns: beforeBatterRuns,
          afterBatterRuns: afterBatterRuns,
          beforeBowlerWickets: beforeBowlerWickets,
          afterBowlerWickets: _bowlerWicketCount(c.events, bowler),
          beforeTeamRuns: beforeTeamRuns,
          afterTeamRuns: after?.runs ?? 0,
          events: c.events,
        ),
      ),
    );

    final crossedMilestone = const [
      200,
      150,
      100,
      50,
      30,
    ].any((runs) => beforeBatterRuns < runs && afterBatterRuns >= runs);
    if (crossedMilestone && wicketType == null && after?.strikerId == striker) {
      _scheduleBatterCard();
    }

    final s = c.state;
    if (s != null && s.isComplete) {
      await _handleInningsComplete(s);
    } else {
      if (wicketType != null && s != null) {
        await _handleNewBatter(
          state: s,
          before: before,
          dismissedId: dismissedPlayerId ?? striker,
        );
      }
      if (c.needsNewBowler) {
        setState(() => _bowlerId = null);
        await _pickBowler();
      }
    }
  }

  Future<void> _handleInningsComplete(InningsState s) async {
    final c = _controller!;
    if (c.inningsList.length == 1) {
      final start = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Innings complete'),
          content: Text(
            '${c.teamFor(s.innings.battingTeamId)?.name ?? 'Batting side'} finished on '
            '${s.runs}/${s.wickets} in ${s.oversText} overs.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Review'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Start 2nd innings'),
            ),
          ],
        ),
      );
      if (start == true) {
        await c.startSecondInnings();
        if (!mounted) return;
        setState(() {
          _strikerId = null;
          _nonStrikerId = null;
          _bowlerId = null;
          _askedOpeners = false;
        });
        await _pickOpeners();
      }
    } else {
      final finish = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Match complete'),
          content: Text(c.buildResultText()),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Review'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save result'),
            ),
          ],
        ),
      );
      if (finish == true) {
        await c.finishMatch();
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => ScorecardScreen(matchId: widget.matchId),
          ),
        );
      }
    }
  }

  Future<void> _wicket() async {
    final c = _controller!;
    final s = c.state;
    final striker = _strikerId ?? s?.strikerId;
    final nonStriker = _nonStrikerId ?? s?.nonStrikerId;
    if (striker == null || nonStriker == null) {
      await _pickOpeners();
      return;
    }
    WicketType type = WicketType.bowled;
    var dismissedId = striker;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Wicket'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<WicketType>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'How out?'),
                  items: WicketType.values
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      )
                      .toList(),
                  onChanged: (v) => setDialogState(() {
                    type = v ?? type;
                    if (type != WicketType.runOut) dismissedId = striker;
                  }),
                ),
                const SizedBox(height: 16),
                if (type == WicketType.runOut)
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: striker,
                        label: Text('${c.nameOf(striker)} (striker)'),
                      ),
                      ButtonSegment(
                        value: nonStriker,
                        label: Text('${c.nameOf(nonStriker)} (non-striker)'),
                      ),
                    ],
                    selected: {dismissedId},
                    onSelectionChanged: (v) =>
                        setDialogState(() => dismissedId = v.first),
                  )
                else
                  Text(
                    'Batter out: ${c.nameOf(striker)}',
                    style: const TextStyle(fontSize: 13),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _record(wicketType: type, dismissedPlayerId: dismissedId);
    }
  }

  Future<void> _extra(ExtraType type) async {
    var batRuns = 0;
    var extraRuns = switch (type) {
      ExtraType.wide => 1,
      ExtraType.noBall => 1,
      _ => 1,
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          Widget stepper(
            String label,
            int value,
            ValueChanged<int> onChanged, {
            int min = 0,
            int max = 6,
          }) {
            return Row(
              children: [
                Expanded(child: Text(label)),
                IconButton(
                  onPressed: value > min ? () => onChanged(value - 1) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text(
                  '$value',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                IconButton(
                  onPressed: value < max ? () => onChanged(value + 1) : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            );
          }

          return AlertDialog(
            title: Text(switch (type) {
              ExtraType.wide => 'Wide',
              ExtraType.noBall => 'No ball',
              ExtraType.bye => 'Byes',
              ExtraType.legBye => 'Leg byes',
              _ => 'Extra',
            }),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (type == ExtraType.noBall)
                  stepper(
                    'Runs off the bat',
                    batRuns,
                    (v) => setDialogState(() => batRuns = v),
                    max: 6,
                  ),
                stepper(
                  type == ExtraType.wide ? 'Total wide runs' : 'Extra runs',
                  extraRuns,
                  (v) => setDialogState(() => extraRuns = v),
                  min: 1,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      await _record(runsBat: batRuns, extraRuns: extraRuns, extraType: type);
    }
  }

  Future<void> _endInningsManually() async {
    _batterCardTimer?.cancel();
    final c = _controller!;
    final s = c.state;
    if (s == null) return;
    if (c.inningsList.length == 1) {
      await c.startSecondInnings();
      if (!mounted) return;
      setState(() {
        _strikerId = null;
        _nonStrikerId = null;
        _bowlerId = null;
      });
      await _pickOpeners();
    } else {
      await c.finishMatch();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ScorecardScreen(matchId: widget.matchId),
        ),
      );
    }
  }

  // ------------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final scheme = Theme.of(context).colorScheme;
    if (c == null || c.loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scoring')),
        body: const ScoringSkeleton(),
      );
    }
    final s = c.state;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Match not found')),
      );
    }
    final battingTeam = c.teamFor(s.innings.battingTeamId);
    final bowlingTeam = c.teamFor(s.innings.bowlingTeamId);
    final striker = s.strikerId == null ? null : s.batters[s.strikerId];
    final nonStriker = s.nonStrikerId == null
        ? null
        : s.batters[s.nonStrikerId];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${battingTeam?.shortName ?? ''} v ${bowlingTeam?.shortName ?? ''}',
        ),
        actions: [
          IconButton(
            tooltip: 'Undo last ball',
            onPressed: c.events.isEmpty || _busy ? null : _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Scorecard',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ScorecardScreen(matchId: widget.matchId),
              ),
            ),
            icon: const Icon(Icons.table_chart_outlined),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'end') _endInningsManually();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'end', child: Text('End innings')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _ScoreHeader(
            state: s,
            battingTeam: battingTeam,
            bowlingTeam: bowlingTeam,
            matchOvers: c.match?.overs ?? 20,
          ),
          const SizedBox(height: 12),
          _CreaseCard(
            striker: striker,
            nonStriker: nonStriker,
            strikerName: c.nameOf(s.strikerId),
            nonStrikerName: c.nameOf(s.nonStrikerId),
          ),
          const SizedBox(height: 10),
          _BowlerCard(bowler: s.currentBowler, name: c.nameOf(s.bowlerId)),
          const SizedBox(height: 14),
          _ThisOver(events: c.events, state: s),
          const SizedBox(height: 12),
          _ReplayCard(
            status: _replay,
            speed: _replaySpeed,
            busy: _replayBusy,
            onSpeed: (value) => setState(() => _replaySpeed = value),
            onReplay: () => unawaited(_startReplay()),
            onBoundary: () => unawaited(_startReplay(eventType: 'four')),
            onWicket: () => unawaited(_startReplay(eventType: 'wicket')),
            onCancel: () => unawaited(_cancelReplay()),
          ),
          const SizedBox(height: 18),
          if (s.isComplete)
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.flag, color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Innings complete — ${s.runs}/${s.wickets}',
                        style: TextStyle(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _handleInningsComplete(s),
                      child: const Text('Next'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            const SectionHeader(title: 'Add ball'),
            _Pad(
              onRun: (r) => _record(runsBat: r),
              onWicket: _wicket,
              onExtra: _extra,
              onUndo: _undo,
              disabled: _busy,
            ),
            if (c.needsNewBowler)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton.icon(
                  onPressed: _pickBowler,
                  icon: const Icon(Icons.sports_baseball),
                  label: Text(
                    _bowlerId == null
                        ? 'Choose next bowler'
                        : 'Next bowler: ${c.nameOf(_bowlerId)}',
                  ),
                ),
              ),
            if (_overlayTemplateGraphics.isNotEmpty) ...[
              const SizedBox(height: 18),
              const SectionHeader(title: 'Overlay templates'),
              const SizedBox(height: 8),
              _OverlayTemplateStrip(
                graphics: _overlayTemplateGraphics,
                onTap: (graphic) => unawaited(_showOverlayTemplate(graphic)),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ScoreHeader extends StatelessWidget {
  const _ScoreHeader({
    required this.state,
    required this.battingTeam,
    required this.bowlingTeam,
    required this.matchOvers,
  });

  final InningsState state;
  final Team? battingTeam;
  final Team? bowlingTeam;
  final int matchOvers;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                battingTeam?.name ?? 'Batting',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const Spacer(),
              if (state.target != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Target ${state.target}',
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AnimatedScore(
                value: state.runs,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 46,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              Text(
                '/${state.wickets}',
                style: TextStyle(
                  color: scheme.onSurface.withValues(alpha: 0.75),
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              const Spacer(),
              Text(
                '${state.oversText} / $matchOvers ov',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _mini('CRR ${state.runRate.toStringAsFixed(2)}', scheme),
              if (state.requiredRate != null) ...[
                const SizedBox(width: 8),
                _mini('RRR ${state.requiredRate!.toStringAsFixed(2)}', scheme),
              ],
              if (state.runsNeeded != null) ...[
                const SizedBox(width: 8),
                _mini(
                  'Need ${state.runsNeeded} off ${state.ballsRemaining}',
                  scheme,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _mini(String text, ColorScheme scheme) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: scheme.primary,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _CreaseCard extends StatelessWidget {
  const _CreaseCard({
    required this.striker,
    required this.nonStriker,
    required this.strikerName,
    required this.nonStrikerName,
  });

  final BatterStat? striker;
  final BatterStat? nonStriker;
  final String strikerName;
  final String nonStrikerName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget row(String name, BatterStat? stat, {bool star = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            star ? Icons.sports_cricket : Icons.circle,
            size: star ? 16 : 6,
            color: star ? scheme.primary : scheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name.isEmpty ? '—' : name,
              style: TextStyle(
                fontWeight: star ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            stat == null ? '—' : '${stat.runs} (${stat.balls})',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            stat == null ? '' : 'SR ${stat.strikeRate.toStringAsFixed(0)}',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            row(strikerName, striker, star: true),
            const Divider(),
            row(nonStrikerName, nonStriker),
          ],
        ),
      ),
    );
  }
}

class _BowlerCard extends StatelessWidget {
  const _BowlerCard({required this.bowler, required this.name});

  final BowlerStat? bowler;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.sports_baseball, size: 16, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name.isEmpty ? 'Bowler' : name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (bowler != null)
              Text(
                '${bowler!.oversText}-${bowler!.maidens}-${bowler!.runs}-${bowler!.wickets}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            const SizedBox(width: 10),
            if (bowler != null)
              Text(
                'Econ ${bowler!.economy.toStringAsFixed(1)}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}

class _ThisOver extends StatelessWidget {
  const _ThisOver({required this.events, required this.state});

  final List<BallEvent> events;
  final InningsState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // deliveries are read straight off the event log
    final inOver = <BallEvent>[];
    var count = 0;
    for (final e in events.reversed) {
      inOver.insert(0, e);
      if (e.isLegalDelivery) count++;
      if (count >= 6) break;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'This over',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
              letterSpacing: 0.3,
            ),
          ),
        ),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: inOver.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, i) {
              final e = inOver[i];
              final isBoundary =
                  !e.isWicket &&
                  e.extraType == ExtraType.none &&
                  (e.runsBat == 4 || e.runsBat == 6);
              return Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: e.isWicket
                      ? scheme.error
                      : isBoundary
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  e.display,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: e.isWicket || isBoundary
                        ? scheme.onPrimary
                        : scheme.onSurface,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Pad extends StatelessWidget {
  const _Pad({
    required this.onRun,
    required this.onWicket,
    required this.onExtra,
    required this.onUndo,
    required this.disabled,
  });

  final ValueChanged<int> onRun;
  final VoidCallback onWicket;
  final ValueChanged<ExtraType> onExtra;
  final VoidCallback onUndo;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget key(
      String label, {
      VoidCallback? onTap,
      Color? color,
      Color? textColor,
      IconData? icon,
    }) {
      return Expanded(
        child: AspectRatio(
          aspectRatio: 1.35,
          child: Material(
            color: color ?? scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: disabled ? null : onTap,
              child: Center(
                child: icon != null
                    ? Icon(icon, color: textColor, size: 24)
                    : Text(
                        label,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            key('0', onTap: () => onRun(0)),
            const SizedBox(width: 8),
            key('1', onTap: () => onRun(1)),
            const SizedBox(width: 8),
            key('2', onTap: () => onRun(2)),
            const SizedBox(width: 8),
            key('3', onTap: () => onRun(3)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            key(
              '4',
              onTap: () => onRun(4),
              color: AppColors.tealSoft,
              textColor: AppColors.teal,
            ),
            const SizedBox(width: 8),
            key(
              '6',
              onTap: () => onRun(6),
              color: AppColors.teal,
              textColor: Colors.white,
            ),
            const SizedBox(width: 8),
            key(
              'W',
              onTap: onWicket,
              color: AppColors.red,
              textColor: Colors.white,
            ),
            const SizedBox(width: 8),
            key(
              'Undo',
              icon: Icons.undo,
              onTap: onUndo,
              color: scheme.surfaceContainerLow,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            key(
              'Wd',
              onTap: () => onExtra(ExtraType.wide),
              color: const Color(0xFFFFF4DE),
              textColor: const Color(0xFF9A6A00),
            ),
            const SizedBox(width: 8),
            key(
              'Nb',
              onTap: () => onExtra(ExtraType.noBall),
              color: const Color(0xFFFFF4DE),
              textColor: const Color(0xFF9A6A00),
            ),
            const SizedBox(width: 8),
            key(
              'B',
              onTap: () => onExtra(ExtraType.bye),
              color: scheme.surfaceContainerLow,
            ),
            const SizedBox(width: 8),
            key(
              'LB',
              onTap: () => onExtra(ExtraType.legBye),
              color: scheme.surfaceContainerLow,
            ),
          ],
        ),
      ],
    );
  }
}

class _OverlayTemplateStrip extends StatelessWidget {
  const _OverlayTemplateStrip({required this.graphics, required this.onTap});

  final List<RemoteOverlayGraphic> graphics;
  final ValueChanged<RemoteOverlayGraphic> onTap;

  IconData _iconFor(RemoteOverlayGraphic graphic) {
    final name = normalizeOverlayName('${graphic.name} ${graphic.key}');
    bool has(String phrase) => ' $name '.contains(' $phrase ');
    if (has('scoreboard') || has('compact')) {
      return Icons.scoreboard_outlined;
    }
    if (has('ticker')) return Icons.swap_horiz_rounded;
    if (has('intro')) return Icons.person_outline_rounded;
    if (has('hat trick') || has('wicket') || has('out')) {
      return Icons.sports_cricket;
    }
    if (has('six') || has('four') || has('boundary')) {
      return Icons.flash_on_rounded;
    }
    if (has('wide') || has('no ball') || has('bye')) {
      return Icons.error_outline_rounded;
    }
    if (has('milestone') || has('fifty') || has('hundred')) {
      return Icons.military_tech_rounded;
    }
    if (has('team')) return Icons.groups_rounded;
    return Icons.layers_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: graphics.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final graphic = graphics[index];
          return Material(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(graphic),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_iconFor(graphic), size: 16, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      graphic.name,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SelectionSheet extends StatefulWidget {
  const _SelectionSheet({
    required this.title,
    required this.battingOrder,
    required this.bowlingOptions,
    required this.players,
  });

  final String title;
  final List<String> battingOrder;
  final List<String> bowlingOptions;
  final Map<String, Player> players;

  @override
  State<_SelectionSheet> createState() => _SelectionSheetState();
}

class _SelectionSheetState extends State<_SelectionSheet> {
  String? _striker;
  String? _nonStriker;
  String? _bowler;

  @override
  void initState() {
    super.initState();
    if (widget.battingOrder.length >= 2) {
      _striker = widget.battingOrder[0];
      _nonStriker = widget.battingOrder[1];
    }
    if (widget.bowlingOptions.isNotEmpty) _bowler = widget.bowlingOptions.first;
  }

  String _name(String id) => widget.players[id]?.name ?? id;

  @override
  Widget build(BuildContext context) {
    final valid =
        _striker != null &&
        _nonStriker != null &&
        _bowler != null &&
        _striker != _nonStriker;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _striker,
            decoration: const InputDecoration(labelText: 'Striker'),
            items: widget.battingOrder
                .map(
                  (id) => DropdownMenuItem(
                    value: id,
                    enabled: id != _nonStriker,
                    child: Text(_name(id)),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _striker = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _nonStriker,
            decoration: const InputDecoration(labelText: 'Non-striker'),
            items: widget.battingOrder
                .map(
                  (id) => DropdownMenuItem(
                    value: id,
                    enabled: id != _striker,
                    child: Text(_name(id)),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _nonStriker = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _bowler,
            decoration: const InputDecoration(labelText: 'Opening bowler'),
            items: widget.bowlingOptions
                .map(
                  (id) => DropdownMenuItem(value: id, child: Text(_name(id))),
                )
                .toList(),
            onChanged: (v) => setState(() => _bowler = v),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: valid
                ? () => Navigator.pop(context, (
                    _striker!,
                    _nonStriker!,
                    _bowler!,
                  ))
                : null,
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }
}

class _ReplayCard extends StatelessWidget {
  const _ReplayCard({
    required this.status,
    required this.speed,
    required this.busy,
    required this.onSpeed,
    required this.onReplay,
    required this.onBoundary,
    required this.onWicket,
    required this.onCancel,
  });

  final ReplayStatus? status;
  final double speed;
  final bool busy;
  final ValueChanged<double> onSpeed;
  final VoidCallback onReplay;
  final VoidCallback onBoundary;
  final VoidCallback onWicket;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final connected = s?.connected ?? false;
    final phase = s?.phase ?? 'idle';
    final scheme = Theme.of(context).colorScheme;
    final statusColor = !connected
        ? scheme.outline
        : (s?.playing == true ? scheme.error : scheme.primary);
    final clipSeconds = ((s?.clipDurationMs ?? 0) / 1000).toStringAsFixed(1);
    final active = s?.busy ?? false;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.replay_circle_filled, size: 20, color: statusColor),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Automatic replay',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    connected ? phase : 'disconnected',
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              connected
                  ? '${s?.engineLabel ?? s?.engine ?? 'Video engine'} · ${s?.message ?? ''}'
                  : 'No video engine. Start the local bridge on the OBS/vMix PC.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            if (s?.error != null) ...[
              const SizedBox(height: 4),
              Text(
                s!.error!,
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: connected && !busy && !active ? onReplay : null,
                  icon: const Icon(Icons.replay, size: 18),
                  label: const Text('Replay last ball'),
                ),
                OutlinedButton(
                  onPressed: connected && !busy && !active ? onBoundary : null,
                  child: const Text('Boundary'),
                ),
                OutlinedButton(
                  onPressed: connected && !busy && !active ? onWicket : null,
                  child: const Text('Wicket'),
                ),
                ChoiceChip(
                  label: const Text('Normal'),
                  selected: speed >= 0.99,
                  onSelected: (_) => onSpeed(1),
                ),
                ChoiceChip(
                  label: const Text('Slow motion'),
                  selected: speed < 0.99,
                  onSelected: (_) => onSpeed(0.5),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : onCancel,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('Cancel'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Buffer ${s?.bufferSeconds ?? 30}s · clip ${clipSeconds}s · auto ${s?.autoHighlight ?? 'broadcast'}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
