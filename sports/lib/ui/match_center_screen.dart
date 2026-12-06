import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../domain/scoring_engine.dart';
import '../state/app_state.dart';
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
    if (!mounted) return;
    setState(() {
      _match = match;
      _teamA = teams.where((t) => t.id == match.teamAId).firstOrNull;
      _teamB = teams.where((t) => t.id == match.teamBId).firstOrNull;
      _players = names;
      _innings = views;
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
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Individual match'),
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
              Tab(text: 'Summary'),
              Tab(text: 'Scorecard'),
              Tab(text: 'Insights'),
              Tab(text: 'Overs'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _summaryTab(context, match),
            _scorecardTab(context),
            _insightsTab(context),
            _oversTab(context),
          ],
        ),
      ),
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
      ],
    );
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
