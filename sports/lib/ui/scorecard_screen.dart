import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/mvp_api.dart';
import '../domain/highlights.dart';
import '../domain/scoring_engine.dart';
import '../state/app_state.dart';
import 'skeletons.dart';
import 'mvp_breakdown_sheet.dart';
import 'partnership_section.dart';
import 'theme.dart';
import 'widgets.dart';

class ScorecardScreen extends StatefulWidget {
  const ScorecardScreen({super.key, required this.matchId});

  final String matchId;

  @override
  State<ScorecardScreen> createState() => _ScorecardScreenState();
}

class _InningsView {
  _InningsView({
    required this.innings,
    required this.state,
    required this.events,
  });
  final Innings innings;
  final InningsState state;
  final List<BallEvent> events;
}

class _ScorecardScreenState extends State<ScorecardScreen> {
  Match? _match;
  Team? _teamA;
  Team? _teamB;
  Map<String, Player> _players = {};
  List<_InningsView> _innings = [];
  MatchMvpResult _mvp = MatchMvpResult.empty;
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final match = await repo.getMatch(widget.matchId);
    if (match == null) {
      setState(() => _loading = false);
      return;
    }
    final teams = await repo.getTeams();
    final players = await repo.getPlayers();
    final matchPlayers = await repo.getMatchPlayers(match.id);
    final inningsList = await repo.getInnings(match.id);
    final engine = const ScoringEngine();
    final views = <_InningsView>[];
    for (final innings in inningsList) {
      final squad = matchPlayers
          .where((entry) => entry.teamId == innings.battingTeamId)
          .toList();
      final events = await repo.getEvents(innings.id);
      views.add(
        _InningsView(
          innings: innings,
          events: events,
          state: engine.compute(
            innings: innings,
            battingOrder: squad.map((e) => e.playerId).toList(),
            events: events,
            oversLimit: match.oversOf(innings.number),
            lastBatter: match.lastBatterBats,
            target: innings.target,
          ),
        ),
      );
    }
    MatchMvpResult mvp = MatchMvpResult.empty;
    try {
      mvp = await MvpApi().forMatch(match.id);
    } catch (_) {
      // The scorecard still renders without MVP points when offline.
    }
    if (!mounted) return;
    setState(() {
      _match = match;
      _teamA = teams.where((t) => t.id == match.teamAId).firstOrNull;
      _teamB = teams.where((t) => t.id == match.teamBId).firstOrNull;
      _players = {for (final p in players) p.id: p};
      _innings = views;
      _mvp = mvp;
      _loading = false;
    });
  }

  String _name(String id) => _players[id]?.name ?? id;
  Team? _team(String id) =>
      _teamA?.id == id ? _teamA : (_teamB?.id == id ? _teamB : null);

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return Scaffold(
        appBar: AppBar(title: const Text('Scorecard')),
        body: const ScorecardSkeleton(),
      );
    final match = _match;
    if (match == null)
      return const Scaffold(body: Center(child: Text('Match not found')));

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Scorecard'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Scorecard'),
              Tab(text: 'Commentary'),
              Tab(text: 'Insights'),
              Tab(text: 'Highlights'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _scorecardTab(context, match),
            _commentaryTab(),
            _insightsTab(),
            _highlightsTab(),
          ],
        ),
      ),
    );
  }

  Widget _scorecardTab(BuildContext context, Match match) {
    if (_innings.isEmpty) {
      return const EmptyState(
        icon: Icons.scoreboard_outlined,
        title: 'No play yet',
        body: 'Start scoring to see the card.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (match.resultText.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.emoji_events_outlined,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    match.resultText,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ..._innings.map(
          (view) => _InningsCard(
            view: view,
            team: _team(view.innings.battingTeamId),
            nameOf: _name,
          ),
        ),
        if (_mvp.players.isNotEmpty) ...[
          const SizedBox(height: 18),
          _mvpCard(context),
        ],
      ],
    );
  }

  Widget _mvpCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Awards are given once the match is over.
    final finished = _match?.status == MatchStatus.completed;
    final potm = finished ? _mvp.playerOfMatch : null;
    final fighter = finished ? _mvp.fighterOfMatch : null;
    final top = _mvp.players.take(5).toList();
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
              Icon(
                Icons.military_tech_rounded,
                size: 18,
                color: AppColors.amber,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Most Valuable Player',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
              ),
              Pill(text: 'MVP', color: AppColors.amber),
            ],
          ),
          if (potm != null) ...[
            const SizedBox(height: 10),
            _mvpHighlight(
              scheme,
              label: 'Player of the Match',
              score: potm,
              color: AppColors.amber,
            ),
          ],
          if (fighter != null) ...[
            const SizedBox(height: 6),
            _mvpHighlight(
              scheme,
              label: 'Fighter of the Match',
              score: fighter,
              color: AppColors.teal,
            ),
          ],
          const SizedBox(height: 12),
          for (var i = 0; i < top.length; i++) ...[
            if (i > 0) Divider(height: 14, color: scheme.outlineVariant),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showMvpBreakdownSheet(
                context,
                top[i],
                subtitle: top[i].playerId == potm?.playerId
                    ? 'Player of the Match'
                    : null,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            top[i].name,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (top[i].componentsText.isNotEmpty)
                            Text(
                              top[i].componentsText,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 9.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      top[i].totalText,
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
          ],
          const SizedBox(height: 8),
          Text(
            'Tap a player to see how their points were calculated.',
            style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _mvpHighlight(
    ColorScheme scheme, {
    required String label,
    required MvpPlayer score,
    required Color color,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => showMvpBreakdownSheet(context, score, subtitle: label),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.emoji_events_rounded, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    score.name,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${score.totalText} pts',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.chevron_right_rounded,
              size: 15,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _commentaryTab() {
    final rows = <Widget>[];
    for (final view in _innings.reversed) {
      rows.add(
        SectionHeader(
          title:
              '${_team(view.innings.battingTeamId)?.name ?? 'Innings'} innings',
        ),
      );
      // Balls are numbered in the order they were bowled, newest shown first.
      var legal = 0;
      final numbered = <(String, BallEvent)>[];
      for (final e in view.events) {
        numbered.add((
          e.isDelivery ? '${legal ~/ 6}.${legal % 6 + 1}' : '',
          e,
        ));
        if (e.isLegalDelivery) legal++;
      }
      for (final (overLabel, e) in numbered.reversed) {
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    overLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: e.countsAsWicket
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    e.display,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: e.countsAsWicket
                          ? Theme.of(context).colorScheme.onError
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_name(e.batterId)}  ·  ${_name(e.bowlerId)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        e.isWicket
                            ? '${e.details.brilliant ? 'Brilliant catch' : e.wicketType?.label ?? 'Out'} — ${_name(e.dismissedPlayerId ?? e.batterId)}'
                            : !e.isDelivery
                            ? '${e.details.how == 'bonus' ? 'Bonus' : 'Penalty'}: ${e.extraRuns} run${e.extraRuns == 1 ? '' : 's'}'
                            : e.totalRuns == 0
                            ? 'Dot ball'
                            : '${e.totalRuns} run${e.totalRuns == 1 ? '' : 's'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }
      if (view.events.isEmpty) {
        rows.add(
          Text(
            'No balls bowled.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
      rows.add(const SizedBox(height: 18));
    }
    if (rows.isEmpty) {
      return const EmptyState(
        icon: Icons.format_list_bulleted,
        title: 'Nothing to show',
        body: 'Ball-by-ball commentary appears here.',
      );
    }
    return ListView(padding: const EdgeInsets.all(16), children: rows);
  }

  Widget _insightsTab() {
    if (_innings.isEmpty) {
      return const EmptyState(
        icon: Icons.insights_outlined,
        title: 'No data yet',
        body: 'Charts appear once balls are bowled.',
      );
    }
    final view = _innings.last;
    final runsPerOver = _runsPerOver(view);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SectionHeader(title: 'Runs per over'),
        SizedBox(
          height: 200,
          child: BarChart(
            BarChartData(
              alignment: BarChartAlignment.spaceAround,
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: true, reservedSize: 26),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (value, meta) => Text(
                      '${value.toInt() + 1}',
                      style: const TextStyle(fontSize: 9),
                    ),
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < runsPerOver.length; i++)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: runsPerOver[i].toDouble(),
                        width: 8,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                        ),
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: StatTile(
                label: 'Run rate',
                value: view.state.runRate.toStringAsFixed(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                label: 'Extras',
                value: '${view.state.extrasTotal}',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                label: 'Boundaries',
                value: '${_boundaryCount(view)}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const SectionHeader(title: 'Fall of wickets'),
        if (view.state.fallOfWickets.isEmpty)
          Text(
            'No wickets yet.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: view.state.fallOfWickets
                .map(
                  (f) => Chip(
                    label: Text(
                      '${f.score}/${f.wicket} · ${_name(f.playerId)}',
                    ),
                  ),
                )
                .toList(),
          ),
        for (final inningsView in _innings) ...[
          const SizedBox(height: 20),
          PartnershipSection(
            title: _innings.length == 1
                ? 'Partnerships'
                : 'Partnerships · '
                      '${_team(inningsView.innings.battingTeamId)?.name ?? 'Team'}',
            partnerships: inningsView.state.partnerships,
            nameOf: _name,
          ),
        ],
      ],
    );
  }

  Widget _highlightsTab() {
    if (_innings.isEmpty) {
      return const EmptyState(
        icon: Icons.auto_awesome,
        title: 'No highlights yet',
        body: 'Score some balls and the match picks out the moments worth clipping.',
      );
    }
    final engine = const HighlightEngine();
    final picks = <(int, MatchHighlight)>[];
    for (var i = 0; i < _innings.length; i++) {
      final v = _innings[i];
      for (final h in engine.detect(
        events: v.events,
        state: v.state,
        nameOf: _name,
      )) {
        picks.add((i, h));
      }
    }
    if (picks.isEmpty) {
      return const EmptyState(
        icon: Icons.auto_awesome_outlined,
        title: 'Nothing worth clipping yet',
        body: 'Boundaries, wickets, fifties and collapses show up here automatically.',
      );
    }
    picks.sort((a, b) => b.$2.weight.compareTo(a.$2.weight));

    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            Icon(Icons.auto_awesome, size: 18, color: AppColors.amber),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Match highlights',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'ON-DEVICE',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Ranked from the ball log — boundaries, wickets, milestones, collapses and late surges.',
          style: TextStyle(
            fontSize: 11.5,
            color: scheme.onSurfaceVariant,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 14),
        ...picks.map((entry) {
          final h = entry.$2;
          final inningsView = _innings[entry.$1];
          final (icon, color) = switch (h.kind) {
            HighlightKind.six => (Icons.sports_cricket, AppColors.teal),
            HighlightKind.four => (Icons.bolt_rounded, AppColors.teal),
            HighlightKind.wicket => (Icons.sports_handball, AppColors.red),
            HighlightKind.fifty => (
              Icons.military_tech_outlined,
              AppColors.amber,
            ),
            HighlightKind.hundred => (Icons.emoji_events, AppColors.amber),
            HighlightKind.collapse => (Icons.trending_down, AppColors.red),
            HighlightKind.surge => (Icons.trending_up, AppColors.green),
          };
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 20, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              h.over,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              h.kind.name.toUpperCase(),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                                color: color,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '${_team(inningsView.innings.battingTeamId)?.shortName ?? ''} innings',
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          h.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          h.subtitle,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  List<int> _runsPerOver(_InningsView view) {
    final overs = <int, int>{};
    var legal = 0;
    for (final e in view.events) {
      if (e.isLegalDelivery) legal++;
      final idx = legal == 0 ? 0 : (legal - 1) ~/ 6;
      overs[idx] = (overs[idx] ?? 0) + (e.isDelivery ? e.totalRuns : 0);
    }
    final maxOver = overs.keys.isEmpty
        ? 0
        : overs.keys.reduce((a, b) => a > b ? a : b);
    return [for (var i = 0; i <= maxOver; i++) overs[i] ?? 0];
  }

  int _boundaryCount(_InningsView view) => view.events
      .where((e) => e.isFour || e.isSix)
      .length;
}

class _InningsCard extends StatelessWidget {
  const _InningsCard({
    required this.view,
    required this.team,
    required this.nameOf,
  });

  final _InningsView view;
  final Team? team;
  final String Function(String) nameOf;

  @override
  Widget build(BuildContext context) {
    final s = view.state;
    final scheme = Theme.of(context).colorScheme;
    final batters = s.batters.values.where((b) => b.hasBatted).toList()
      ..sort((a, b) => a.battingOrder.compareTo(b.battingOrder));
    final bowlers = s.bowlers.values.toList()
      ..sort((a, b) => b.wickets.compareTo(a.wickets));

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (team != null) TeamBadge(team: team!, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        team?.name ?? 'Innings',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        '${s.runs}/${s.wickets} (${s.oversText} ov)',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  s.runs.toString(),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(2.6),
                1: FlexColumnWidth(0.7),
                2: FlexColumnWidth(0.7),
                3: FlexColumnWidth(0.5),
                4: FlexColumnWidth(0.5),
                5: FlexColumnWidth(1.0),
              },
              children: [
                _headerRow(context, const [
                  'Batter',
                  'R',
                  'B',
                  '4s',
                  '6s',
                  'SR',
                ]),
                ...batters.map(
                  (b) => TableRow(
                    children: [
                      _cell(
                        context,
                        nameOf(b.playerId),
                        bold: b.atCrease,
                        below: b.outBall == null
                            ? b.atCrease
                                  ? 'not out'
                                  : ''
                            : howOut(b.outBall!, nameOf),
                      ),
                      _cell(context, '${b.runs}'),
                      _cell(context, '${b.balls}'),
                      _cell(context, '${b.fours}'),
                      _cell(context, '${b.sixes}'),
                      _cell(context, b.strikeRate.toStringAsFixed(0)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (s.yetToBat.isNotEmpty)
              Text(
                'Yet to bat: ${s.yetToBat.map(nameOf).join(', ')}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            const SizedBox(height: 10),
            Text(
              'Extras ${s.extrasTotal}  (wd ${s.extrasWide}, nb ${s.extrasNoBall}, b ${s.extrasBye}, lb ${s.extrasLegBye}${s.extrasPenalty > 0 ? ', p ${s.extrasPenalty}' : ''})',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 10),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(2.4),
                1: FlexColumnWidth(0.6),
                2: FlexColumnWidth(0.5),
                3: FlexColumnWidth(0.6),
                4: FlexColumnWidth(0.6),
                5: FlexColumnWidth(0.8),
              },
              children: [
                _headerRow(context, const [
                  'Bowler',
                  'O',
                  'M',
                  'R',
                  'W',
                  'Econ',
                ]),
                ...bowlers.map(
                  (b) => TableRow(
                    children: [
                      _cell(context, nameOf(b.playerId)),
                      _cell(context, b.oversText),
                      _cell(context, '${b.maidens}'),
                      _cell(context, '${b.runs}'),
                      _cell(context, '${b.wickets}'),
                      _cell(context, b.economy.toStringAsFixed(1)),
                    ],
                  ),
                ),
              ],
            ),
            if (s.fallOfWickets.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'FOW: ${s.fallOfWickets.map((f) => '${f.score}-${f.wicket} (${nameOf(f.playerId)})').join(', ')}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }

  TableRow _headerRow(BuildContext context, List<String> labels) {
    return TableRow(
      children: labels
          .map(
            (l) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                l,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _cell(
    BuildContext context,
    String text, {
    bool bold = false,
    String below = '',
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (below.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 6),
            child: Text(
              below,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.25,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    ),
  );
}
