import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/match_api.dart';
import '../data/match_details.dart';
import '../data/match_ids.dart';
import '../data/models.dart';
import '../data/scoring_lock.dart';
import '../data/scoring_results.dart';
import '../data/squad_photos.dart';
import '../data/tournament_api.dart';
import '../state/app_state.dart';
import 'coin_picture.dart';
import 'flow_widgets.dart';
import 'match_details_form.dart';
import 'match_officials_screen.dart';
import 'match_rules_screen.dart';
import 'scoring_screen.dart';
import 'select_squad_screen.dart';
import 'start_match_shared.dart';
import 'team_picker_screen.dart';
import 'theme.dart';
import 'toss_screen.dart' show shareMatchPhoto;

/// Both teams of a match, and under them everything else that has to be known
/// before the toss. The teams slide side by side once both are chosen.
class MatchTeamsScreen extends StatefulWidget {
  const MatchTeamsScreen({super.key, required this.draft, this.tournaments});

  final StartMatchDraft draft;
  final TournamentApi? tournaments;

  @override
  State<MatchTeamsScreen> createState() => _MatchTeamsScreenState();
}

class _MatchTeamsScreenState extends State<MatchTeamsScreen>
    with TickerProviderStateMixin {
  StartMatchDraft get _draft => widget.draft;

  /// A match of the tournament schedule: its teams are decided.
  bool get _fixed => _draft.linkMatch != null;

  /// The circle that is to be tapped next grows and shrinks.
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  /// First the teams go side by side, then the details appear.
  late final _join = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1750),
  );
  static const _moved = 0.7;
  late final _move = CurvedAnimation(
    parent: _join,
    curve: const Interval(0, _moved, curve: Curves.easeInOutSine),
  );
  late final _appear = CurvedAnimation(
    parent: _join,
    curve: const Interval(_moved, 1, curve: Curves.easeOut),
  );

  final _oversFocus = FocusNode();
  final _perBowlerFocus = FocusNode();
  bool _details = false;
  bool _creating = false;

  /// The place the tournament gave this match, in case saving it failed and
  /// is tried again.
  ({String of, String id})? _reserved;

  @override
  void initState() {
    super.initState();
    _join.addListener(() {
      if (!_details && _join.value >= _moved) setState(() => _details = true);
    });
    if (_draft.bothTeams) {
      for (final team in [_draft.teamA!, _draft.teamB!]) {
        unawaited(SquadPhotos.instance.load(team.id));
      }
      _cityOfTeams();
      _join.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The toss comes next.
    unawaited(CoinPicture.warm(context));
    _beat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    _move.dispose();
    _appear.dispose();
    _join.dispose();
    _oversFocus.dispose();
    _perBowlerFocus.dispose();
    super.dispose();
  }

  /// Some people switch moving things off on their phone.
  void _beat() {
    if (_draft.bothTeams || MediaQuery.disableAnimationsOf(context)) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  void _cityOfTeams() {
    if (_draft.city.isNotEmpty) return;
    _draft.city = _draft.teamA!.city.isNotEmpty
        ? _draft.teamA!.city
        : _draft.teamB!.city;
  }

  Future<void> _pick(TeamSlot slot) async {
    // A team counts only once its squad is confirmed. Going back from the
    // squad (button or swipe) returns to the team list, and leaving the list
    // keeps the teams as they were.
    while (true) {
      final team = await Navigator.of(context).push<Team>(
        MaterialPageRoute(
          builder: (_) => TeamPickerScreen(
            draft: _draft,
            slot: slot,
            tournaments: widget.tournaments,
          ),
        ),
      );
      if (team == null || !mounted) return;
      if (!await _squad(team)) continue;
      if (!mounted) return;
      setState(() {
        if (slot == TeamSlot.a) {
          _draft.teamA = team;
        } else {
          _draft.teamB = team;
        }
      });
      break;
    }
    _beat();
    if (!_draft.bothTeams || _join.isCompleted) return;
    _cityOfTeams();
    // The page comes back first, so that the slide can be seen.
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (mounted) unawaited(_join.forward());
  }

  Future<bool> _squad(Team team) async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SelectSquadScreen(draft: _draft, team: team),
      ),
    );
    if (mounted) setState(() {});
    return done ?? false;
  }

  /* ------------------------------------------------------------ the gear */

  Future<void> _gear() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await showFlowMenu<Future<void> Function()>(context, [
      (
        value: () => shareMatchPhoto(
          context,
          '${_draft.teamA!.name} vs ${_draft.teamB!.name}. '
          'Scored live with ActiScore.',
        ),
        icon: const Icon(Icons.photo_camera_outlined),
        label: 'Open camera',
      ),
      // The tournament page keeps the time of its matches.
      if (!_fixed)
        (
          value: _delay,
          icon: const Icon(Icons.more_time_rounded),
          label: 'Match delayed',
        ),
      (
        value: _walkover,
        icon: const Icon(Icons.directions_walk_rounded),
        label: 'Walkover',
      ),
      (
        value: _abandon,
        icon: const Icon(Icons.block_rounded),
        label: 'Match abandoned',
      ),
      (
        value: _rules,
        icon: const Icon(Icons.menu_book_outlined),
        label: 'Match rules',
      ),
    ]);
    if (chosen != null && mounted) await chosen();
  }

  Future<void> _delay() async {
    final time = await pickMatchTime(context, _draft.scheduledAt);
    if (time == null || !mounted) return;
    setState(() => _draft.scheduledAt = time);
    flowToast(context, 'Match delayed to ${flowDateLabel(time)}');
  }

  /// One team did not come: the other one wins without a ball.
  Future<void> _walkover() async {
    if (!_complete(squads: false)) return;
    final winner = await showFlowForm<Team>(
      context,
      builder: (_) => _WalkoverForm([_draft.teamA!, _draft.teamB!]),
    );
    if (winner == null || !mounted) return;
    await _create(
      startNow: true,
      ending: MatchEnding(
        kind: 'won',
        winnerId: winner.id,
        reason: 'Walkover',
      ),
    );
  }

  Future<void> _abandon() async {
    if (!_complete(squads: false)) return;
    final sure = await flowAsk(
      context,
      title: 'Match abandoned',
      text:
          '**${_draft.teamA!.name}** vs **${_draft.teamB!.name}** is saved '
          'without a result. Do you want to continue?',
    );
    if (!sure || !mounted) return;
    await _create(
      startNow: true,
      ending: const MatchEnding(kind: 'abandoned'),
    );
  }

  Future<void> _rules() async {
    final rules = await Navigator.of(context).push<MatchRules>(
      MaterialPageRoute(
        builder: (_) =>
            MatchRulesScreen(rules: _draft.rules, overs: _draft.overs),
      ),
    );
    if (rules != null && mounted) setState(() => _draft.rules = rules);
  }

  /* -------------------------------------------------------- the new match */

  /// Says what is missing; true when nothing is. A match that is not played
  /// needs no [squads].
  bool _complete({bool squads = true}) {
    FocusManager.instance.primaryFocus?.unfocus();
    for (final team in [if (squads) ...[_draft.teamA!, _draft.teamB!]]) {
      if (_draft.selectedCount(team) < 2) {
        flowWarn(context, 'Choose at least two players for ${team.name}');
        return false;
      }
    }
    if (_draft.overs < 1) {
      flowWarn(context, 'Enter number of overs');
      _oversFocus.requestFocus();
      return false;
    }
    if (_draft.overs > mostUsualOvers && _draft.oversPerBowler < 1) {
      flowWarn(context, 'Enter overs per bowler');
      _perBowlerFocus.requestFocus();
      return false;
    }
    if (_draft.city.isEmpty) {
      flowWarn(context, 'Select city / town');
      return false;
    }
    return true;
  }

  Future<void> _toss() async {
    if (!_complete()) return;
    final (a, b) = (_draft.teamA!, _draft.teamB!);
    if (_draft.selectedCount(a) != _draft.selectedCount(b)) {
      final goOn = await flowAsk(
        context,
        title: 'Playing XI',
        text:
            'Squad size differs for ${a.name} and ${b.name}. Want to continue?',
      );
      if (!goOn || !mounted) return;
    }
    await _create(startNow: true);
  }

  Future<void> _schedule() async {
    if (_complete()) await _create(startNow: false);
  }

  void _failed(String message) {
    setState(() => _creating = false);
    flowWarn(context, message);
  }

  /// With [ending] the match is over before it began.
  Future<void> _create({required bool startNow, MatchEnding? ending}) async {
    if (_creating) return;
    setState(() => _creating = true);
    final app = AppScope.of(context);
    final repo = app.repository;
    final navigator = Navigator.of(context);
    final (a, b) = (_draft.teamA!, _draft.teamB!);
    final overs = _draft.overs;
    final ground = _draft.ground.trim();
    // The place of a scheduled match can have the city already.
    final venue = ground.toLowerCase().contains(_draft.city.toLowerCase())
        ? ground
        : [ground, _draft.city].where((part) => part.isNotEmpty).join(', ');

    try {
      var notCounted = false;
      String? id;
      if (_draft.linkMatch case final link?) {
        id = await link(overs);
      } else if (_draft.tournamentMatch case final inTournament?) {
        final of = '${a.id} ${b.id} $overs $venue';
        id = _reserved?.of == of ? _reserved!.id : null;
        id ??= await inTournament(overs, venue);
        notCounted = id == null;
        if (id != null) _reserved = (of: of, id: id);
      }
      id ??= newMatchId(
        taken: {for (final match in await repo.getMatches()) match.id},
      );
      final match = Match(
        id: id,
        teamAId: a.id,
        teamBId: b.id,
        overs: overs,
        // Nobody has tossed yet; the details say so.
        tossWinnerId: a.id,
        tossDecision: TossDecision.bat,
        venue: venue,
        tournament: _draft.tournament?.name ?? 'Individual Matches',
        createdAt: startNow ? DateTime.now() : _draft.scheduledAt,
        oversPerBowler: _draft.oversPerBowler.clamp(1, overs),
        powerPlay: _draft.powerPlays.firstOrNull?.length ?? 0,
        status: switch (ending?.kind) {
          null => MatchStatus.setup,
          'abandoned' => MatchStatus.abandoned,
          _ => MatchStatus.completed,
        },
        completedAt: ending == null ? null : DateTime.now(),
        resultText:
            ending?.inWords(
              (ending.winnerId == a.id ? a : b).shortName,
            ) ??
            '',
        details: _draft.details.change({'result': ?ending?.toJson()}),
      );
      await repo.upsertMatch(match);
      await repo.setMatchPlayers(id, [
        for (final team in [a, b])
          for (final (i, playerId) in _draft.selectedIds(team).indexed)
            MatchPlayer(
              matchId: id,
              teamId: team.id,
              playerId: playerId,
              battingOrder: i,
            ),
      ]);

      final saved = await MatchApi(repo).push(id);
      if (!mounted) return;
      if (!saved.isSaved) {
        repo.forgetMatch(id);
        return _failed(
          identical(saved, SaveResult.offline)
              ? 'Cannot save the match online. Check your connection.'
              : saved.message,
        );
      }
      ScoringLock.addMine(id);
      if (notCounted) {
        flowToast(
          context,
          'Match saved. Only the tournament organiser can add matches to its points table, so this one will not count there.',
        );
      }

      final officials = ending == null
          ? officialsToSend(_draft.officials)
          : const <Map<String, Object?>>[];
      if (officials.isNotEmpty) {
        final told = await ApiClient().assignMatchOfficials(
          matchId: id,
          officials: officials,
          assigner: app.userName,
        );
        if (!mounted) return;
        if (!told) {
          flowWarn(
            context,
            'Match saved, but the WhatsApp messages for officials could not be queued.',
          );
        }
      }

      if (ending != null && !notCounted) flowToast(context, match.resultText);
      if (_fixed) {
        // The tournament page opens scoring, so Back returns there.
        navigator.pop(id);
      } else if (ending != null) {
        navigator.popUntil((route) => route.isFirst);
      } else if (startNow) {
        unawaited(
          navigator.pushAndRemoveUntil(
            MaterialPageRoute<void>(
              builder: (_) => ScoringScreen(matchId: id!, fresh: true),
            ),
            (route) => route.isFirst,
          ),
        );
      } else {
        await flowTell(
          context,
          '${a.name} vs ${b.name}\n${flowDateLabel(_draft.scheduledAt)}\n$venue',
          title: 'Match scheduled',
        );
        if (mounted) navigator.popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (mounted) _failed(friendlyError(error));
    }
  }

  /* ---------------------------------------------------------------- page */

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: PopScope(
      canPop: !_creating,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: FlowAppBar(
            title: 'Start a match',
            actions: [
              if (_details)
                FlowCircleButton(
                  icon: Icons.settings_outlined,
                  tooltip: 'More',
                  onTap: _creating ? null : _gear,
                ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                children: [
                  _teams(box.maxHeight),
                  if (_details)
                    FadeTransition(
                      opacity: _appear,
                      child: MatchDetailsForm(
                        draft: _draft,
                        oversFocus: _oversFocus,
                        perBowlerFocus: _perBowlerFocus,
                      ),
                    ),
                ],
              ),
            ),
          ),
          bottomNavigationBar: !_details
              ? null
              : FlowSplitBar(
                  // A match of the schedule already has its date.
                  quiet: _fixed ? null : 'Schedule match',
                  onQuiet: _schedule,
                  label: 'Next (toss)',
                  loading: _creating,
                  onPressed: _toss,
                ),
        ),
      ),
    ),
  );

  Widget _teams(double room) {
    final text = MediaQuery.textScalerOf(context);
    // Both teams one above the other, and side by side.
    final tall = math.max(room, 400 + text.scale(90));
    final low = _TeamSlot.sideHeight(
      context,
      (MediaQuery.sizeOf(context).width - 74) / 2,
      [?_draft.teamA?.name, ?_draft.teamB?.name],
    );
    return AnimatedBuilder(
      animation: Listenable.merge([_move, _pulse]),
      builder: (context, _) {
        final t = _move.value;
        return SizedBox(
          height: tall + (low - tall) * t,
          child: CustomMultiChildLayout(
            delegate: _TeamsLayout(t, tall),
            children: [
              LayoutId(
                id: _Part.line,
                child: Opacity(
                  opacity: (1 - t * 3).clamp(0, 1),
                  child: Container(height: 1, color: flowLine),
                ),
              ),
              for (final (part, slot, team) in [
                (_Part.a, TeamSlot.a, _draft.teamA),
                (_Part.b, TeamSlot.b, _draft.teamB),
              ])
                LayoutId(
                  id: part,
                  child: _TeamSlot(
                    label: slot == TeamSlot.a
                        ? 'Select team A'
                        : 'Select team B',
                    team: team,
                    captain: _captainOf(team),
                    players: _draft.selectedCount(team),
                    t: t,
                    // Team A first, then team B.
                    pulse:
                        team == null &&
                            (slot == TeamSlot.a || _draft.teamA != null)
                        ? _pulse.value
                        : 0,
                    onPick: _fixed ? null : () => _pick(slot),
                    onSquad: team == null ? null : () => _squad(team),
                  ),
                ),
              LayoutId(id: _Part.vs, child: const _Versus()),
            ],
          ),
        );
      },
    );
  }

  Player? _captainOf(Team? team) => team == null
      ? null
      : _draft.squads[team.id]
            ?.where((player) => player.id == _draft.captains[team.id])
            .firstOrNull;
}

/// Who wins a match that the other team did not come to.
class _WalkoverForm extends StatefulWidget {
  const _WalkoverForm(this.teams);

  final List<Team> teams;

  @override
  State<_WalkoverForm> createState() => _WalkoverFormState();
}

class _WalkoverFormState extends State<_WalkoverForm> {
  Team? _winner;

  @override
  Widget build(BuildContext context) => FlowForm(
    title: 'Walkover',
    ok: 'Save',
    onOk: _winner == null ? null : () => Navigator.pop(context, _winner),
    children: [
      Text(
        'Which team wins the match without playing?',
        style: TextStyle(fontSize: 13.5, height: 1.35, color: flowMuted),
      ),
      const SizedBox(height: 14),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final team in widget.teams)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FlowPickCard(
                  key: Key('walkover-${team.id}'),
                  width: 112,
                  label: team.name,
                  twoLines: widget.teams.any((team) => team.name.length > 13),
                  picture: FlowTeamPicture(team),
                  selected: _winner?.id == team.id,
                  onTap: () => setState(() => _winner = team),
                ),
              ),
            ),
        ],
      ),
    ],
  );
}

enum _Part { line, a, b, vs }

/// The two teams and "VS": one above the other at 0, side by side at 1.
class _TeamsLayout extends MultiChildLayoutDelegate {
  _TeamsLayout(this.t, this.tall);

  final double t;
  final double tall;

  @override
  void performLayout(Size size) {
    final middle = size.width / 2;
    final centre = tall / 2;
    final vs = layoutChild(_Part.vs, const BoxConstraints());
    final width = math.min(190.0, (size.width - vs.width) / 2 - 10);
    final loose = BoxConstraints(maxWidth: width);
    final a = layoutChild(_Part.a, loose);
    final b = layoutChild(_Part.b, loose);
    final line = layoutChild(
      _Part.line,
      BoxConstraints.tightFor(width: size.width * 0.76),
    );
    // Where the middle of a circle is when the teams are side by side.
    final side = size.width * 0.235;
    // First more to the side, then more upwards: they never cover each other.
    final aside = Curves.easeOutSine.transform(t);
    final upwards = Curves.easeInSine.transform(t);
    void place(_Part part, Size child, Offset from, Offset to) => positionChild(
      part,
      Offset(
        from.dx + (to.dx - from.dx) * aside,
        from.dy + (to.dy - from.dy) * upwards,
      ),
    );

    place(
      _Part.a,
      a,
      Offset(middle - a.width / 2, centre - 46 - a.height),
      Offset(side - a.width / 2, 2),
    );
    place(
      _Part.b,
      b,
      Offset(middle - b.width / 2, centre + 40),
      Offset(size.width - side - b.width / 2, 2),
    );
    final at = Offset(middle - vs.width / 2, centre - vs.height / 2);
    place(
      _Part.vs,
      vs,
      at,
      Offset(at.dx, 2 + _TeamSlot.sideBox / 2 - vs.height / 2),
    );
    positionChild(_Part.line, Offset(middle - line.width / 2, centre));
  }

  @override
  bool shouldRelayout(_TeamsLayout old) => old.t != t || old.tall != tall;
}

/// The grey diamond between the teams.
class _Versus extends StatelessWidget {
  const _Versus();

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 54,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Transform.rotate(
          angle: math.pi / 4,
          child: Container(width: 38, height: 38, color: flowSurfaceHigh),
        ),
        Text(
          'VS',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: flowMuted,
          ),
        ),
      ],
    ),
  );
}

/// The circle of a team with the button under it.
class _TeamSlot extends StatelessWidget {
  const _TeamSlot({
    required this.label,
    required this.team,
    required this.captain,
    required this.players,
    required this.t,
    required this.pulse,
    required this.onPick,
    required this.onSquad,
  });

  final String label;
  final Team? team;
  final Player? captain;
  final int players;

  /// 0: one above the other, large. 1: side by side, small.
  final double t;

  /// 0 to 1: how far the circle has grown.
  final double pulse;
  final VoidCallback? onPick;
  final VoidCallback? onSquad;

  static const _box = 104.0;

  /// The height of the circle when the teams are side by side.
  static const sideBox = 76.0;

  static const _sideName = TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 12.5,
    height: 1.25,
    fontWeight: FontWeight.w700,
  );

  /// How much room teams with these [names] need side by side.
  static double sideHeight(
    BuildContext context,
    double width,
    List<String> names,
  ) {
    var name = 0.0;
    for (final text in names) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: _sideName),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 2,
      )..layout(maxWidth: math.min(190, width));
      name = math.max(name, painter.height);
      painter.dispose();
    }
    return 2 + sideBox + 6 + name + 7 + 29 + 2;
  }

  @override
  Widget build(BuildContext context) {
    double mix(double large, double small) => large + (small - large) * t;
    final box = mix(_box, sideBox);
    final team = this.team;
    final size = team == null ? 86 * (1 + 0.2 * pulse) : box - 2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: box + 6,
          height: box,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (team == null)
                _plus(size)
              else
                Tooltip(
                  message: onPick == null ? team.name : 'Change team',
                  child: FlowTeamAvatar(team: team, size: size, onTap: onPick),
                ),
              if (captain case final captain?)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(1.5),
                    decoration: BoxDecoration(
                      color: flowBg,
                      shape: BoxShape.circle,
                    ),
                    child: FlowPlayerAvatar(
                      id: captain.id,
                      name: captain.name,
                      radius: mix(14, 11),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: mix(8, 6)),
        if (team != null)
          Padding(
            padding: EdgeInsets.only(bottom: mix(10, 7)),
            child: Text(
              team.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _sideName.copyWith(fontSize: mix(14.5, 12.5)),
            ),
          ),
        SizedBox(
          width: mix(138, 98),
          height: mix(36, 29),
          child: FilledButton(
            onPressed: team == null ? onPick : onSquad,
            style: FilledButton.styleFrom(
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
              textStyle: TextStyle(
                fontFamily: AppFonts.body,
                fontSize: mix(13, 11.5),
                fontWeight: FontWeight.w700,
              ),
            ),
            child: FittedBox(
              child: Text(
                team == null
                    ? label
                    : players == 0
                    ? 'Select squad'
                    : 'Squad ($players)',
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _plus(double size) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: const Color(0xFF26323A),
      shape: const CircleBorder(),
      elevation: 5,
      shadowColor: const Color(0x66000000),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPick,
        child: SizedBox.square(
          dimension: size,
          child: const Icon(Icons.add_rounded, size: 30, color: Colors.white),
        ),
      ),
    ),
  );
}
