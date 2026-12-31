import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../data/cricket_career.dart';
import '../data/discovery_api.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'cricket_profile_screen.dart';
import 'person_avatar.dart';
import 'theme.dart';
import 'widgets.dart';

/// "My Performance" — batting, bowling, comparison and face-off views rebuilt
/// from the ball-by-ball log for the player linked to this account.
class PlayerPerformanceScreen extends StatefulWidget {
  const PlayerPerformanceScreen({
    super.key,
    this.initialCareer,
    this.initialProfile,
    this.compare = false,
  });

  /// Somebody else's career, already counted. Left out for the own one.
  final CricketCareer? initialCareer;
  final Map<String, dynamic>? initialProfile;

  /// Opens on "Compare", beside the signed-in person's own numbers.
  final bool compare;

  @override
  State<PlayerPerformanceScreen> createState() =>
      _PlayerPerformanceScreenState();
}

class _PlayerPerformanceScreenState extends State<PlayerPerformanceScreen> {
  Map<String, dynamic> _profile = const {};
  CricketCareer _career = CricketCareer.empty;
  Map<String, Team> _teams = {};
  Map<String, Player> _players = {};
  List<Player> _roster = [];
  List<FlSpot> _progression = [];
  int _progressionBalls = 0;
  int _firstTenRuns = 0;

  String? _opponentId;
  CricketCareer? _opponentCareer;
  bool _opponentLoading = false;

  bool _loading = true;
  bool _started = false;
  bool _showAllForm = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  String get _name {
    final remote = _profile['name']?.toString() ?? '';
    return remote.isNotEmpty ? remote : AppScope.of(context).userName;
  }

  String get _battingStyle => _profile['battingStyle']?.toString() ?? '';

  String get _bowlingStyle => _profile['bowlingStyle']?.toString() ?? '';

  String get _role => _profile['role']?.toString() ?? '';

  Future<void> _load() async {
    final app = AppScope.of(context);
    final repo = app.repository;
    final token = app.session?.token;
    try {
      final base = await Future.wait([repo.getTeams(), repo.getPlayers()]);
      final teams = base[0] as List<Team>;
      final players = base[1] as List<Player>;

      Map<String, dynamic> profile = const {};
      if (token != null) {
        try {
          profile = await _api.myCricketProfile(token);
        } catch (_) {
          // Offline: fall back to local identity.
        }
      }

      final career =
          widget.initialCareer ??
          await CricketCareer.build(
            repo: repo,
            playerId: profile['playerId']?.toString(),
            fallbackName: profile['name']?.toString() ?? app.userName,
          );
      final myProfile = profile;
      if (widget.initialProfile != null) {
        profile = widget.initialProfile!;
      }

      final progression = <FlSpot>[];
      var firstTen = 0;
      var totalBalls = 0;
      if (career.recent.isNotEmpty) {
        final latest = career.recent.first;
        final events = await repo.getEvents(latest.inningsId);
        var ball = 0;
        var runs = 0;
        progression.add(const FlSpot(0, 0));
        for (final event in events) {
          if (event.batterId != career.linkedPlayerId &&
              !career.playerIds.contains(event.batterId)) {
            continue;
          }
          final faced = event.extraType != ExtraType.wide;
          final batRuns =
              (event.extraType == ExtraType.none ||
                  event.extraType == ExtraType.noBall)
              ? event.runsBat
              : 0;
          runs += batRuns;
          if (faced) ball++;
          if (ball == 10 && firstTen == 0) firstTen = runs;
          progression.add(FlSpot(ball.toDouble(), runs.toDouble()));
        }
        totalBalls = ball;
      }

      if (!mounted) return;
      final me = myProfile['playerId']?.toString() ?? '';
      setState(() {
        _profile = profile;
        _career = career;
        _teams = {for (final t in teams) t.id: t};
        _players = {for (final p in players) p.id: p};
        _roster =
            players
                .where(
                  (p) =>
                      p.id != career.linkedPlayerId &&
                      !career.playerIds.contains(p.id),
                )
                .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
        _progression = progression;
        _progressionBalls = totalBalls;
        _firstTenRuns = firstTen;
        _loading = false;
        _error = null;
      });
      if (widget.compare && _roster.any((player) => player.id == me)) {
        await _setOpponent(me);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load your performance.';
      });
    }
  }

  final _api = DiscoveryApi();

  Future<void> _pickOpponent() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        var query = '';
        return SafeArea(
          top: false,
          child: StatefulBuilder(
            builder: (sheetContext, setSheetState) {
              final filtered = _roster
                  .where(
                    (p) => p.name.toLowerCase().contains(query.toLowerCase()),
                  )
                  .toList();
              return Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
                ),
                child: SizedBox(
                  height: MediaQuery.sizeOf(sheetContext).height * 0.7,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        child: TextField(
                          autofocus: false,
                          decoration: InputDecoration(
                            hintText: 'Search players',
                            prefixIcon: const Icon(Icons.search_rounded),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onChanged: (value) =>
                              setSheetState(() => query = value.trim()),
                        ),
                      ),
                      Expanded(
                        child: filtered.isEmpty
                            ? const EmptyState(
                                icon: Icons.person_search_outlined,
                                title: 'No players found',
                                body: 'Players appear here once squads are added to scored matches.',
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                                itemCount: filtered.length,
                                itemBuilder: (context, index) {
                                  final player = filtered[index];
                                  final team = _teams[player.teamId];
                                  return ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHigh,
                                      child: Text(
                                        player.name.isEmpty
                                            ? '?'
                                            : player.name
                                                  .substring(0, 1)
                                                  .toUpperCase(),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    title: Text(
                                      player.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    subtitle: Text(
                                      team == null
                                          ? 'Player'
                                          : '${team.name} · ${player.role.label}',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    onTap: () =>
                                        Navigator.pop(sheetContext, player.id),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
    if (selected != null && mounted) await _setOpponent(selected);
  }

  Future<void> _setOpponent(String selected) async {
    setState(() {
      _opponentId = selected;
      _opponentCareer = null;
      _opponentLoading = true;
    });
    final career = await CricketCareer.build(
      repo: AppScope.of(context).repository,
      playerId: selected,
    );
    if (!mounted) return;
    setState(() {
      _opponentCareer = career;
      _opponentLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('My Performance')),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load performance',
          body: _error!,
          action: FilledButton.icon(
            onPressed: () {
              setState(() {
                _loading = true;
                _error = null;
              });
              _load();
            },
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ),
      );
    }

    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final headerHeight = 190 + (scale - 1) * 100;

    return Scaffold(
      body: DefaultTabController(
        length: 4,
        initialIndex: widget.compare ? 2 : 0,
        child: NestedScrollView(
          headerSliverBuilder: (context, innerScrolled) => [
            SliverAppBar(
              pinned: true,
              expandedHeight: headerHeight,
              backgroundColor: AppColors.hero[1],
              foregroundColor: Colors.white,
              leading: IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              title: Text(
                _name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              actions: [
                IconButton(
                  tooltip: 'Search',
                  onPressed: _pickOpponent,
                  icon: const Icon(Icons.search_rounded),
                ),
                IconButton(
                  tooltip: 'Compare',
                  onPressed: () {
                    DefaultTabController.of(context).animateTo(2);
                  },
                  icon: const Icon(Icons.ios_share_rounded),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                collapseMode: CollapseMode.parallax,
                background: _headerBanner(),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _PerformanceTabDelegate(
                TabBar(
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white70,
                  labelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  indicatorColor: AppColors.neon,
                  indicatorWeight: 2.4,
                  indicatorSize: TabBarIndicatorSize.tab,
                  dividerColor: Colors.black26,
                  tabs: const [
                    Tab(text: 'Batting'),
                    Tab(text: 'Bowling'),
                    Tab(text: 'Compare'),
                    Tab(text: 'Face off'),
                  ],
                ),
                height: 46,
                color: AppColors.hero.last,
              ),
            ),
          ],
          body: TabBarView(
            children: [
              _battingTab(context),
              _bowlingTab(context),
              _compareTab(context, faceOff: false),
              _compareTab(context, faceOff: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerBanner() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.hero,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 56, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 92,
            height: 112,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white24),
            ),
            clipBehavior: Clip.antiAlias,
            child: _avatar(),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _bannerFact(
                  'Batting style',
                  _battingStyle.isEmpty ? 'Not set' : _battingStyle,
                ),
                const SizedBox(height: 10),
                _bannerFact('Batting order', _role.isEmpty ? 'Not set' : _role),
                const SizedBox(height: 10),
                _bannerFact(
                  'Bowling style',
                  _bowlingStyle.isEmpty ? 'Not set' : _bowlingStyle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _avatar() {
    final initial = _name.isEmpty ? '?' : _name.substring(0, 1).toUpperCase();
    return PersonPicture(
      url: _profile['avatarUrl']?.toString() ?? '',
      animate: true,
      cacheWidth: 400,
      fallback: Center(
        child: Text(
          initial,
          style: const TextStyle(
            fontSize: 38,
            fontWeight: FontWeight.w900,
            color: Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _bannerFact(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 9.5, color: Colors.white70),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- batting
  Widget _battingTab(BuildContext context) {
    final career = _career;
    final scheme = Theme.of(context).colorScheme;
    final form = career.recent;
    final visible = _showAllForm ? form : form.take(5).toList();
    final lastFive = form.take(5).toList();
    final caughtInFive = lastFive.where((i) => i.outLabel == 'Caught').length;
    final notOutInFive = lastFive.where((i) => !i.isOut).length;
    final runsInFive = lastFive.fold<int>(0, (sum, i) => sum + i.runs);
    final topDismissal = _topDismissalLabel(lastFive);

    if (!career.isLinked) {
      return _noPlayerState();
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _sectionBar(
          scheme,
          'Current form',
          trailingIcon: Icons.ios_share_rounded,
        ),
        const SizedBox(height: 6),
        _formTable(
          context,
          header: const ['Score', 'Innings', 'Ov', 'Date'],
          rows: [
            for (final item in visible)
              [
                item.scoreText,
                '${item.teamName} vs ${item.opponentName}',
                '${item.matchOvers}',
                _dayMonthYear(item.date),
              ],
          ],
          emptyLabel: 'No batting innings recorded yet.',
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: form.length <= 5
                ? null
                : () => setState(() => _showAllForm = !_showAllForm),
            child: Text(_showAllForm ? 'Show less' : 'View all'),
          ),
        ),
        const SizedBox(height: 4),
        _statLine('$runsInFive', 'Total runs in last 5 innings'),
        const SizedBox(height: 8),
        _statLine(
          '$caughtInFive',
          topDismissal == null
              ? 'No dismissals in last 5 innings'
              : '$topDismissal in last 5 innings',
        ),
        const SizedBox(height: 8),
        _statLine('$notOutInFive', 'Not out in last 5 innings'),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _bigStat('Strike rate', career.strikeRateText)),
            const SizedBox(width: 8),
            Expanded(child: _bigStat('Average', career.averageText)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _bigStat('${career.fours}/${career.sixes}', '4s / 6s'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _bigStat(
                '${career.fours * 4 + career.sixes * 6}',
                'Boundary runs',
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _sectionBar(scheme, 'Playing style'),
        const SizedBox(height: 8),
        _progressionCard(scheme),
        const SizedBox(height: 18),
        _sectionBar(scheme, 'Shots analysis'),
        const SizedBox(height: 8),
        _unavailableCard(
          scheme,
          title: 'Shot mapping is not recorded yet',
          body:
              'The scorer logs runs, extras, wickets and dismissals only. '
              'Shot type and direction are not captured, so no shot '
              'numbers are shown rather than inventing them.',
        ),
      ],
    );
  }

  String? _topDismissalLabel(List<CareerInnings> innings) {
    final counts = <String, int>{};
    for (final item in innings) {
      if (!item.isOut) continue;
      counts[item.outLabel] = (counts[item.outLabel] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.first.key;
  }

  Widget _progressionCard(ColorScheme scheme) {
    if (_progression.length < 2) {
      return _unavailableCard(
        scheme,
        title: 'No innings to graph',
        body: 'Ball-by-ball progression appears after the next scored match.',
      );
    }
    final maxBall = math.max(1, _progressionBalls);
    final maxRuns = _progression
        .map((p) => p.y)
        .fold<double>(1, (a, b) => math.max(a, b));
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 16, 14, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Latest innings · runs by ball',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 170,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: maxBall.toDouble(),
                minY: 0,
                maxY: (maxRuns * 1.15).ceilToDouble(),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: math.max(
                    20,
                    (maxRuns / 5).ceilToDouble(),
                  ),
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                    strokeWidth: 1,
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      interval: math.max(20, (maxRuns / 5).ceilToDouble()),
                      getTitlesWidget: (value, meta) => Text(
                        value.toInt().toString(),
                        style: TextStyle(
                          fontSize: 9,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      interval: math.max(1, maxBall / 5).ceilToDouble(),
                      getTitlesWidget: (value, meta) => Text(
                        value.toInt().toString(),
                        style: TextStyle(
                          fontSize: 9,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
                lineBarsData: [
                  LineChartBarData(
                    spots: _progression,
                    isCurved: false,
                    barWidth: 2,
                    color: AppColors.red,
                    dotData: FlDotData(show: false),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Balls',
                  style: TextStyle(
                    fontSize: 9.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                '${(_firstTenRuns / math.max(1, math.min(10, _progressionBalls)) * 100).toStringAsFixed(2)} SR first ${math.min(10, _progressionBalls)} balls',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- bowling
  Widget _bowlingTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bowling = _career.bowling;
    if (!_career.isLinked) return _noPlayerState();

    final recent = _showAllForm
        ? bowling.recent
        : bowling.recent.take(5).toList();
    final lastFive = bowling.recent.take(5).toList();
    final wicketsFive = lastFive.fold<int>(0, (s, i) => s + i.wickets);
    final boundariesFive = lastFive.fold<int>(
      0,
      (s, i) => s + i.fours + i.sixes,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _sectionBar(
          scheme,
          'Current form',
          trailingIcon: Icons.ios_share_rounded,
        ),
        const SizedBox(height: 6),
        _formTable(
          context,
          header: const ['O-M-R-W', 'Innings', 'Ov', 'Date'],
          rows: [
            for (final item in recent)
              [
                item.figures,
                '${item.teamName} vs ${item.opponentName}',
                item.oversText,
                _dayMonthYear(item.date),
              ],
          ],
          emptyLabel: 'No bowling spells recorded yet.',
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: bowling.recent.length <= 5
                ? null
                : () => setState(() => _showAllForm = !_showAllForm),
            child: Text(_showAllForm ? 'Show less' : 'View all'),
          ),
        ),
        const SizedBox(height: 4),
        _statLine('$wicketsFive', 'Total wickets in last 5 innings'),
        const SizedBox(height: 8),
        _statLine('${bowling.caught}', 'Caught dismissals'),
        const SizedBox(height: 8),
        _statLine('$boundariesFive', 'Boundaries given in last 5 innings'),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _bigStat('Economy', bowling.economyText)),
            const SizedBox(width: 8),
            Expanded(child: _bigStat('Average', bowling.averageText)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _bigStat('Best', bowling.bestText)),
            const SizedBox(width: 8),
            Expanded(
              child: _bigStat(
                bowling.balls == 0
                    ? '—'
                    : '${((bowling.dotBalls / bowling.balls) * 100).toStringAsFixed(0)}%',
                'Dot balls',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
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
                'Career bowling',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              _kv(scheme, 'Overs', bowling.oversText),
              _kv(scheme, 'Maidens', '${bowling.maidens}'),
              _kv(scheme, 'Runs conceded', '${bowling.runs}'),
              _kv(scheme, 'Wickets', '${bowling.wickets}'),
              _kv(scheme, 'Strike rate', bowling.strikeRateText),
              _kv(scheme, 'Bowled / LBW', '${bowling.bowled} / ${bowling.lbw}'),
              _kv(scheme, 'Stumped', '${bowling.stumped}'),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _unavailableCard(
          scheme,
          title: 'Pitch map needs ball tracking',
          body:
              'Line and length maps are not captured by the scorer, so no '
              'pitch map is shown.',
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- compare
  Widget _compareTab(BuildContext context, {required bool faceOff}) {
    final scheme = Theme.of(context).colorScheme;
    final opponent = _opponentCareer;
    if (!_career.isLinked) return _noPlayerState();

    final commonMatches = opponent == null
        ? <String>[]
        : _career.matchIds.intersection(opponent.matchIds).toList();
    final myCommonRuns = opponent == null
        ? 0
        : _career.recent
              .where((i) => commonMatches.contains(i.matchId))
              .fold<int>(0, (s, i) => s + i.runs);
    final theirCommonRuns = opponent == null
        ? 0
        : opponent.recent
              .where((i) => commonMatches.contains(i.matchId))
              .fold<int>(0, (s, i) => s + i.runs);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        if (faceOff)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Select a player to see how the two did in the same matches.',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _playerPanel(context, me: true)),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 54),
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Text(
                  'VS',
                  style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: _playerPanel(context, me: false, faceOff: faceOff)),
          ],
        ),
        if (_opponentLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (opponent != null) ...[
          const SizedBox(height: 16),
          if (faceOff) ...[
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
                    'Head to head',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    commonMatches.isEmpty
                        ? 'No scored match with both of them yet.'
                        : '${commonMatches.length} scored match${commonMatches.length == 1 ? '' : 'es'} together',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (commonMatches.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _kv(scheme, '$_name runs', '$myCommonRuns'),
                    _kv(
                      scheme,
                      '${opponent.linkedPlayerName} runs',
                      '$theirCommonRuns',
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          _comparisonTable(scheme, opponent),
        ] else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: OutlinedButton.icon(
                onPressed: _pickOpponent,
                icon: const Icon(Icons.person_search_rounded, size: 17),
                label: const Text('Select player'),
              ),
            ),
          ),
      ],
    );
  }

  Widget _playerPanel(
    BuildContext context, {
    required bool me,
    bool faceOff = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final career = me ? _career : _opponentCareer;
    final player = me ? null : _players[_opponentId];
    final name = me
        ? _name
        : (career?.linkedPlayerName.isNotEmpty == true
              ? career!.linkedPlayerName
              : 'Select player');
    final url = me ? (_profile['avatarUrl']?.toString() ?? '') : '';

    return Column(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: me ? null : _pickOpponent,
          child: Container(
            width: double.infinity,
            height: 118,
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: scheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (me)
                  PersonPicture(
                    url: url,
                    cacheWidth: 600,
                    fallback: _initialBlock(context, _name),
                  )
                else if (player != null)
                  _initialBlock(context, player.name)
                else
                  Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.person_add_alt_1_rounded,
                          size: 26,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Select player',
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
        ),
        const SizedBox(height: 6),
        Text(
          name,
          maxLines: 2,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
        ),
        if (career != null && career.isLinked)
          Text(
            '${career.runs} runs · ${career.bowling.wickets} wkts',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }

  Widget _initialBlock(BuildContext context, String name) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
        style: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w900,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _comparisonTable(ColorScheme scheme, CricketCareer other) {
    final rows = <(String, String, String)>[
      ('Matches', '${_career.matches}', '${other.matches}'),
      ('Innings', '${_career.innings}', '${other.innings}'),
      ('Runs', '${_career.runs}', '${other.runs}'),
      ('Strike rate', _career.strikeRateText, other.strikeRateText),
      ('Average', _career.averageText, other.averageText),
      ('Highest', _career.highestText, other.highestText),
      (
        '4s / 6s',
        '${_career.fours}/${_career.sixes}',
        '${other.fours}/${other.sixes}',
      ),
      ('Wickets', '${_career.bowling.wickets}', '${other.bowling.wickets}'),
      ('Economy', _career.bowling.economyText, other.bowling.economyText),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$2,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      rows[i].$1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      rows[i].$3,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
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
    );
  }

  // ----------------------------------------------------------------- shared
  Widget _noPlayerState() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        EmptyState(
          icon: Icons.person_search_outlined,
          title: 'No player linked',
          body:
              'Link the scorer player you bat as from your cricket profile and '
              'this page builds itself from every ball you have faced.',
          action: FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CricketProfileScreen()),
            ),
            icon: const Icon(Icons.badge_outlined),
            label: const Text('Open cricket profile'),
          ),
        ),
      ],
    );
  }

  Widget _sectionBar(
    ColorScheme scheme,
    String title, {
    IconData? trailingIcon,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
        ),
        Icon(
          Icons.help_outline_rounded,
          size: 14,
          color: scheme.onSurfaceVariant,
        ),
        if (trailingIcon != null) ...[
          const SizedBox(width: 10),
          Icon(trailingIcon, size: 15, color: scheme.onSurfaceVariant),
        ],
      ],
    );
  }

  Widget _formTable(
    BuildContext context, {
    required List<String> header,
    required List<List<String>> rows,
    required String emptyLabel,
  }) {
    final scheme = Theme.of(context).colorScheme;
    const flex = [2, 5, 1, 3];
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < header.length; i++)
                Expanded(
                  flex: flex[i],
                  child: Text(
                    header[i],
                    textAlign: i == 0 ? TextAlign.start : TextAlign.center,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                emptyLabel,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < row.length; i++)
                      Expanded(
                        flex: flex[i],
                        child: Text(
                          row[i],
                          textAlign: i == 0
                              ? TextAlign.start
                              : TextAlign.center,
                          maxLines: i == 1 ? 4 : 2,
                          style: TextStyle(
                            fontSize: i == 1 ? 10 : 10.5,
                            fontWeight: i == 0 || i == 1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: i == 1
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _statLine(String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.containerHigh.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              style: TextStyle(
                fontSize: 10.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bigStat(String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _unavailableCard(
    ColorScheme scheme, {
    required String title,
    required String body,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.45,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(ColorScheme scheme, String key, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              key,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  String _dayMonthYear(DateTime? date) {
    if (date == null) return '';
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year % 100}';
  }
}

class _PerformanceTabDelegate extends SliverPersistentHeaderDelegate {
  _PerformanceTabDelegate(
    this.tabBar, {
    required this.height,
    required this.color,
  });

  final TabBar tabBar;
  final double height;
  final Color color;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      color: color,
      child: Align(alignment: Alignment.centerLeft, child: tabBar),
    );
  }

  @override
  bool shouldRebuild(covariant _PerformanceTabDelegate oldDelegate) =>
      oldDelegate.height != height || oldDelegate.color != color;
}
