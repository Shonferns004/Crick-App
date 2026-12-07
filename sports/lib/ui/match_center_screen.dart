import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/badge_api.dart';
import '../data/mvp_api.dart';
import '../domain/scoring_engine.dart';
import '../state/app_state.dart';
import 'achievement_badge.dart';
import 'mvp_breakdown_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

class MatchCenterScreen extends StatefulWidget {
  const MatchCenterScreen({super.key, required this.matchId});

  final String matchId;

  @override
  State<MatchCenterScreen> createState() => _MatchCenterScreenState();
}

class _InningsView {
  const _InningsView({
    required this.innings,
    required this.state,
    required this.events,
    required this.team,
  });

  final Innings innings;
  final InningsState state;
  final List<BallEvent> events;
  final Team? team;
}

class _MatchCenterScreenState extends State<MatchCenterScreen> {
  static const _engine = ScoringEngine();

  Match? _match;
  Team? _teamA;
  Team? _teamB;
  Map<String, Player> _players = {};
  List<_InningsView> _innings = [];
  List<MatchPlayer> _squad = [];
  MatchMvpResult _mvp = MatchMvpResult.empty;
  List<AwardedBadge> _badges = [];
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final match = await repo.getMatch(widget.matchId);
    if (match == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final teams = await repo.getTeams();
    final players = await repo.getPlayers();
    final squad = await repo.getMatchPlayers(match.id);
    final inningsList = await repo.getInnings(match.id);
    final names = {for (final p in players) p.id: p};
    final views = <_InningsView>[];
    for (final innings in inningsList) {
      final squad = await repo.getMatchPlayers(
        match.id,
        teamId: innings.battingTeamId,
      );
      final events = await repo.getEvents(innings.id);
      final state = _engine.compute(
        innings: innings,
        battingOrder: squad.map((e) => e.playerId).toList(),
        events: events,
        oversLimit: match.overs,
        target: innings.target,
      );
      views.add(
        _InningsView(
          innings: innings,
          state: state,
          events: events,
          team: teams.where((t) => t.id == innings.battingTeamId).firstOrNull,
        ),
      );
    }
    MatchMvpResult mvp = MatchMvpResult.empty;
    try {
      mvp = await MvpApi().forMatch(match.id);
    } catch (_) {
      // MVP comes from the backend engine; the match page still works without.
    }
    var badges = <AwardedBadge>[];
    try {
      badges = await BadgeApi().forMatch(match.id);
    } catch (_) {
      // Badge awards are optional context.
    }
    if (!mounted) return;
    setState(() {
      _match = match;
      _teamA = teams.where((t) => t.id == match.teamAId).firstOrNull;
      _teamB = teams.where((t) => t.id == match.teamBId).firstOrNull;
      _players = names;
      _innings = views;
      _squad = squad;
      _mvp = mvp;
      _badges = badges;
      _loading = false;
    });
  }

  String _name(String id) => _players[id]?.name ?? id;

  String get _scoreLine {
    if (_innings.isEmpty) return 'Match';
    final last = _innings.last;
    return '${last.team?.shortName ?? ''} ${last.state.runs}/${last.state.wickets} (${last.state.oversText})';
  }

  Future<void> _share() async {
    final match = _match;
    if (match == null) return;
    final lines = <String>[
      '${_teamA?.name ?? 'Team A'} vs ${_teamB?.name ?? 'Team B'}',
      for (final view in _innings)
        '${view.team?.name ?? 'Team'}: ${view.state.runs}/${view.state.wickets} (${view.state.oversText})',
      if (match.resultText.isNotEmpty) match.resultText,
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Match summary copied')));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Individual match')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final match = _match;
    if (match == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Individual match')),
        body: const EmptyState(
          icon: Icons.sports_cricket_outlined,
          title: 'Match not found',
          body: 'This match may have been removed.',
        ),
      );
    }
    return DefaultTabController(
      length: 7,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            match.tournament.isEmpty ? 'Individual match' : match.tournament,
          ),
          actions: [
            IconButton(
              tooltip: 'Share summary',
              onPressed: _share,
              icon: const Icon(Icons.ios_share_rounded),
            ),
            IconButton(
              tooltip: 'More',
              onPressed: () {},
              icon: const Icon(Icons.more_vert_rounded),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Info'),
              Tab(text: 'Summary'),
              Tab(text: 'Scorecard'),
              Tab(text: 'Insights'),
              Tab(text: 'Overs'),
              Tab(text: 'Squads'),
              Tab(text: 'MVP'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _infoTab(context, match),
            _summaryTab(context, match),
            _scorecardTab(context),
            _insightsTab(context),
            _oversTab(context),
            _squadsTab(context),
            _mvpTab(context),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- info
  Widget _infoTab(BuildContext context, Match match) {
    final scheme = Theme.of(context).colorScheme;
    final tossTeam = match.tossWinnerId == match.teamAId
        ? (_teamA?.name ?? 'Team A')
        : (_teamB?.name ?? 'Team B');
    final toss =
        '$tossTeam elected to '
        '${match.tossDecision == TossDecision.bat ? 'bat' : 'bowl'}';
    final rows = <(String, String)>[
      (
        'Tournament',
        match.tournament.isEmpty ? 'Individual match' : match.tournament,
      ),
      ('Match type', match.overs <= 20 ? 'Limited Overs' : 'Limited Overs'),
      ('Overs', '${match.overs}'),
      ('Date & time', _dateTimeLabel(match.createdAt)),
      ('Venue', match.venue.isEmpty ? 'Not recorded' : match.venue),
      ('Toss', toss),
      ('Match ID', match.id),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        const SectionHeader(title: 'Match details'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 110,
                        child: Text(
                          rows[i].$1,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          rows[i].$2,
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (i != rows.length - 1)
                  Divider(height: 1, color: scheme.outlineVariant),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: 'Match officials'),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: scheme.surfaceContainerHigh,
                child: Text(
                  AppScope.of(context).userName.isEmpty
                      ? '?'
                      : AppScope.of(context).userName
                            .substring(0, 1)
                            .toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppScope.of(context).userName,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Scorer',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: 'Match notes'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final note in _notes(match))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 5, right: 8),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: scheme.onSurfaceVariant,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          note,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.45,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<String> _notes(Match match) {
    final notes = <String>[];
    if (_innings.isEmpty) {
      notes.add('Scoring has not started for this match.');
      return notes;
    }
    final tossTeam = match.tossWinnerId == match.teamAId
        ? (_teamA?.name ?? 'Team A')
        : (_teamB?.name ?? 'Team B');
    notes.add(
      '$tossTeam won the toss and elected to '
      '${match.tossDecision == TossDecision.bat ? 'bat' : 'bowl'}.',
    );
    for (var i = 0; i < _innings.length; i++) {
      final view = _innings[i];
      final name = view.team?.name ?? 'Team';
      final powerplay = _powerplay(view);
      if (powerplay != null) notes.add('$name — $powerplay');
      notes.add(
        '$name: ${view.state.runs}/${view.state.wickets} in '
        '${view.state.oversText} overs',
      );
      if (i == 0 && _innings.length > 1) notes.add('Innings break.');
    }
    if (match.resultText.isNotEmpty) notes.add(match.resultText);
    return notes;
  }

  String? _powerplay(_InningsView view) {
    var legal = 0;
    var runs = 0;
    var wickets = 0;
    for (final event in view.events) {
      runs += event.totalRuns;
      if (event.isWicket) wickets += 1;
      if (event.isLegalDelivery) legal += 1;
      if (legal >= 6 * 6) break;
    }
    if (legal < 6) return null;
    return 'Powerplay 1: $runs/$wickets (${legal ~/ 6} overs)';
  }

  String _dateTimeLabel(DateTime? date) {
    if (date == null) return 'Not recorded';
    final local = date.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day.toString().padLeft(2, '0')}-'
        '${months[local.month - 1]}-${local.year} '
        '${hour.toString().padLeft(2, '0')}:$minute $ampm';
  }

  // ----------------------------------------------------------------- squads
  Widget _squadsTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_squad.isEmpty) {
      return const EmptyState(
        icon: Icons.groups_2_outlined,
        title: 'No squads',
        body: 'Add players to both teams while scoring to see the line-ups.',
      );
    }
    Widget teamBlock(Team? team) {
      final players = _squad.where((entry) => entry.teamId == team?.id).toList()
        ..sort((a, b) => a.battingOrder.compareTo(b.battingOrder));
      if (players.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (team != null) TeamBadge(team: team, size: 26),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  team?.name ?? 'Team',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${players.length} players',
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                for (var i = 0; i < players.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 22,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            _name(players[i].playerId),
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          _players[players[i].playerId]?.role.label ?? 'Player',
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (i != players.length - 1)
                    Divider(height: 1, color: scheme.outlineVariant),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [teamBlock(_teamA), teamBlock(_teamB)],
    );
  }

  // -------------------------------------------------------------------- mvp
  Widget _mvpTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final players = _mvp.players;
    if (players.isEmpty) {
      return const EmptyState(
        icon: Icons.military_tech_outlined,
        title: 'No MVP points yet',
        body:
            'MVP points are calculated by the server from the ball log once '
            'the match has some play.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Most Valuable Player')),
            Pill(text: 'MVP', color: AppColors.amber),
          ],
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < players.length; i++)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showMvpBreakdownSheet(
              context,
              players[i],
              subtitle: players[i].playerId == _mvp.playerOfMatch?.playerId
                  ? 'Player of the Match'
                  : null,
            ),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: scheme.surfaceContainerHigh,
                    child: Text(
                      players[i].name.isEmpty
                          ? '?'
                          : players[i].name.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                players[i].name,
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (players[i].playerId ==
                                _mvp.playerOfMatch?.playerId) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.amber.withValues(
                                    alpha: 0.18,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'POTM',
                                  style: TextStyle(
                                    fontSize: 7.5,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.amber,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          players[i].componentsText,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 9,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    players[i].totalText,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          'Tap a player to see exactly how their points were earned. '
          'This match list is the same one the tournament MVP uses.',
          style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _summaryTab(BuildContext context, Match match) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(
                match.status == MatchStatus.live
                    ? Icons.sensors_rounded
                    : Icons.emoji_events_outlined,
                color: match.status == MatchStatus.live
                    ? AppColors.red
                    : scheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  match.resultText.isEmpty
                      ? (match.status == MatchStatus.live
                            ? 'Live · $_scoreLine'
                            : 'Match summary')
                      : match.resultText,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              for (var i = 0; i < _innings.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 24,
                    color: scheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                _inningsRow(context, _innings[i]),
              ],
              if (_innings.isEmpty)
                Text(
                  'No play yet',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionHeader(title: 'Milestones'),
        _milestones(context),
        const SizedBox(height: 16),
        const SectionHeader(title: 'Heroes of the match'),
        _heroes(context),
        if (_starPerformers.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionHeader(title: 'Star performers'),
          for (final player in _starPerformers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => showMvpBreakdownSheet(context, player),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: scheme.surfaceContainerHigh,
                        child: Text(
                          player.name.substring(0, 1).toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              player.name,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              player.componentsText,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 9,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        player.totalText,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
        if (_badges.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionHeader(title: 'Badges unlocked'),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final badge in _badges)
                SizedBox(
                  width: 92,
                  child: Column(
                    children: [
                      AchievementBadge(
                        icon: badge.icon,
                        color: badge.color,
                        imageUrl: badge.imageUrl,
                        size: 62,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        badge.name,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        badge.playerName,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 8.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  List<MvpPlayer> get _starPerformers {
    final potm = _mvp.playerOfMatch?.playerId;
    return _mvp.players
        .where((player) => player.playerId != potm && player.total > 0)
        .take(4)
        .toList();
  }

  Widget _inningsRow(BuildContext context, _InningsView view) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: view.team?.color ?? scheme.surfaceContainerHigh,
          child: Text(
            (view.team?.shortName ?? '?').substring(0, 1),
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                view.team?.name ?? 'Team',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                '${view.state.oversText} overs · RR ${view.state.runRate.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Text(
          '${view.state.runs}/${view.state.wickets}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
      ],
    );
  }

  Widget _milestones(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = <_Milestone>[];
    for (final view in _innings) {
      for (final bat in view.state.batters.values) {
        if (bat.runs >= 50 && bat.hasBatted) {
          items.add(
            _Milestone(
              player: _name(bat.playerId),
              runs: bat.runs,
              balls: bat.balls,
              team: view.team?.shortName ?? '',
            ),
          );
        }
      }
    }
    items.sort((a, b) => b.runs.compareTo(a.runs));
    if (items.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          'Fifties and hundreds will appear here once a batter reaches 50.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      );
    }
    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final item = items[i];
          final century = item.runs >= 100;
          return Container(
            width: 210,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: (century ? AppColors.amber : scheme.primary)
                        .withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    century ? '100' : '50',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: century ? AppColors.amber : scheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item.player,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${item.runs} off ${item.balls} · ${item.team}',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _heroes(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_mvp.players.isNotEmpty) {
      final potm = _mvp.playerOfMatch;
      final fighter = _mvp.fighterOfMatch;
      final batting = [..._mvp.players]
        ..sort((a, b) => b.batting.compareTo(a.batting));
      final bowling = [..._mvp.players]
        ..sort((a, b) => b.bowling.compareTo(a.bowling));
      final cards = <Widget>[];
      if (potm != null) {
        cards.add(
          _MvpHeroCard(
            label: 'Player of the match',
            player: potm,
            color: AppColors.red,
            line: _playerLine(potm.playerId),
            onTap: () => showMvpBreakdownSheet(
              context,
              potm,
              subtitle: 'Player of the Match',
            ),
          ),
        );
      }
      if (batting.isNotEmpty &&
          batting.first.batting > 0 &&
          batting.first.playerId != potm?.playerId) {
        cards.add(
          _MvpHeroCard(
            label: 'Best batter',
            player: batting.first,
            color: AppColors.amber,
            line: _playerLine(batting.first.playerId),
            onTap: () => showMvpBreakdownSheet(
              context,
              batting.first,
              subtitle: 'Best batter',
            ),
          ),
        );
      }
      if (bowling.isNotEmpty &&
          bowling.first.bowling > 0 &&
          bowling.first.playerId != potm?.playerId &&
          bowling.first.playerId != batting.first.playerId) {
        cards.add(
          _MvpHeroCard(
            label: 'Best bowler',
            player: bowling.first,
            color: AppColors.teal,
            line: _playerLine(bowling.first.playerId),
            onTap: () => showMvpBreakdownSheet(
              context,
              bowling.first,
              subtitle: 'Best bowler',
            ),
          ),
        );
      }
      if (fighter != null && fighter.playerId != potm?.playerId) {
        cards.add(
          _MvpHeroCard(
            label: 'Fighter of the match',
            player: fighter,
            color: const Color(0xFF7C5CBF),
            line: _playerLine(fighter.playerId),
            onTap: () => showMvpBreakdownSheet(
              context,
              fighter,
              subtitle: 'Fighter of the Match',
            ),
          ),
        );
      }
      if (cards.isNotEmpty) {
        return Column(
          children: [
            for (final card in cards)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: card),
          ],
        );
      }
    }
    BatterStat? bestBat;
    BowlerStat? bestBowl;
    _InningsView? batView;
    for (final view in _innings) {
      for (final bat in view.state.batters.values) {
        if (bestBat == null || bat.runs > bestBat.runs) {
          bestBat = bat;
          batView = view;
        }
      }
      for (final bowl in view.state.bowlers.values) {
        if (bestBowl == null ||
            bowl.wickets > bestBowl.wickets ||
            (bowl.wickets == bestBowl.wickets &&
                bowl.economy < bestBowl.economy)) {
          bestBowl = bowl;
        }
      }
    }
    if (bestBat == null && bestBowl == null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          'Player of the match and top performances will appear after play.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      );
    }
    return Row(
      children: [
        if (bestBat != null)
          Expanded(
            child: _HeroCard(
              icon: Icons.sports_cricket_rounded,
              label: 'Top batter',
              name: _name(bestBat.playerId),
              detail:
                  '${bestBat.runs} (${bestBat.balls}) · ${batView?.team?.shortName ?? ''}',
              color: AppColors.red,
            ),
          ),
        if (bestBowl != null) ...[
          const SizedBox(width: 10),
          Expanded(
            child: _HeroCard(
              icon: Icons.sports_baseball_rounded,
              label: 'Top bowler',
              name: _name(bestBowl.playerId),
              detail:
                  '${bestBowl.wickets}/${bestBowl.runs} · ${bestBowl.oversText} ov',
              color: AppColors.teal,
            ),
          ),
        ],
      ],
    );
  }

  String _playerLine(String playerId) {
    String? bat;
    String? bowl;
    for (final view in _innings) {
      final b = view.state.batters[playerId];
      if (b != null && b.hasBatted) {
        bat = '${b.runs}${b.isOut ? '' : '*'} (${b.balls})';
      }
      final w = view.state.bowlers[playerId];
      if (w != null && w.balls > 0) {
        bowl = '${w.oversText}-${w.runs}-${w.wickets}';
      }
    }
    return [if (bat != null) bat, if (bowl != null) bowl].join(' · ');
  }

  Widget _scorecardTab(BuildContext context) {
    if (_innings.isEmpty) {
      return const EmptyState(
        icon: Icons.scoreboard_outlined,
        title: 'No play yet',
        body: 'The scorecard will fill once scoring starts.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        for (final view in _innings) ...[
          _inningsCard(context, view),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  Widget _inningsCard(BuildContext context, _InningsView view) {
    final scheme = Theme.of(context).colorScheme;
    final batters = view.state.batters.values.where((b) => b.hasBatted).toList()
      ..sort((a, b) => a.battingOrder.compareTo(b.battingOrder));
    final bowlers = view.state.bowlers.values.toList()
      ..sort((a, b) => b.wickets.compareTo(a.wickets));
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${view.team?.name ?? 'Team'} innings',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${view.state.runs}/${view.state.wickets} (${view.state.oversText})',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final bat in batters)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _name(bat.playerId),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  Text(
                    '${bat.runs} (${bat.balls})',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          if (bowlers.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Bowling',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: scheme.onSurfaceVariant,
              ),
            ),
            for (final bowl in bowlers.take(4))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _name(bowl.playerId),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(
                      '${bowl.oversText}-${bowl.runs}-${bowl.wickets}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _insightsTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_innings.isEmpty) {
      return const EmptyState(
        icon: Icons.insights_outlined,
        title: 'No insights yet',
        body: 'Run rate, boundaries and top performances appear after play.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        for (final view in _innings) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${view.team?.name ?? 'Team'} · ${view.state.runs}/${view.state.wickets}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _InsightStat(
                      label: 'Run rate',
                      value: view.state.runRate.toStringAsFixed(2),
                    ),
                    _InsightStat(
                      label: 'Extras',
                      value: '${view.state.extrasTotal}',
                    ),
                    _InsightStat(
                      label: '4s / 6s',
                      value:
                          '${view.state.batters.values.fold<int>(0, (a, b) => a + b.fours)} / '
                          '${view.state.batters.values.fold<int>(0, (a, b) => a + b.sixes)}',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _oversTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        for (final view in _innings) ...[
          SectionHeader(title: '${view.team?.name ?? 'Team'} overs'),
          for (final over in _overRows(view))
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 54,
                    child: Text(
                      'Over ${over.number}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${over.runs} runs · ${over.wickets} wkt',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Text(
                    over.balls.trim(),
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  List<_OverRow> _overRows(_InningsView view) {
    final rows = <int, _OverRow>{};
    var legal = 0;
    for (final event in view.events) {
      final number = legal ~/ 6 + 1;
      final row = rows.putIfAbsent(number, () => _OverRow(number));
      row.runs += event.totalRuns;
      if (event.isWicket) row.wickets += 1;
      row.balls += '${_ballLabel(event)} ';
      if (event.isLegalDelivery) legal++;
    }
    return rows.values.toList();
  }

  String _ballLabel(BallEvent event) {
    if (event.isWicket) return 'W';
    if (event.extraType == ExtraType.wide) return 'wd';
    if (event.extraType == ExtraType.noBall) return 'nb';
    if (event.runsBat == 0) return '•';
    return '${event.runsBat}';
  }
}

class _Milestone {
  const _Milestone({
    required this.player,
    required this.runs,
    required this.balls,
    required this.team,
  });
  final String player;
  final int runs;
  final int balls;
  final String team;
}

class _MvpHeroCard extends StatelessWidget {
  const _MvpHeroCard({
    required this.label,
    required this.player,
    required this.color,
    required this.line,
    required this.onTap,
  });

  final String label;
  final MvpPlayer player;
  final Color color;
  final String line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color: color,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: scheme.surfaceContainerHigh,
                    child: Text(
                      player.name.isEmpty
                          ? '?'
                          : player.name.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          player.name,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (line.isNotEmpty)
                          Text(
                            line,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 10,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        player.totalText,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'MVP',
                        style: TextStyle(
                          fontSize: 8.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.icon,
    required this.label,
    required this.name,
    required this.detail,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String name;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _InsightStat extends StatelessWidget {
  const _InsightStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _OverRow {
  _OverRow(this.number);
  final int number;
  int runs = 0;
  int wickets = 0;
  String balls = '';
}
