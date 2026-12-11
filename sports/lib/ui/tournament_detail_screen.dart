import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../data/mvp_api.dart';
import '../data/tournament_api.dart';
import '../data/tournament_stats.dart';
import '../state/app_state.dart';
import 'go_live_chooser.dart';
import 'match_center_screen.dart';
import 'match_setup_screen.dart';
import 'mvp_breakdown_sheet.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'tournament_form_screen.dart';
import 'tournament_groups_screen.dart';
import 'widgets.dart';

class TournamentDetailScreen extends StatefulWidget {
  const TournamentDetailScreen({super.key, required this.tournament});

  final Tournament tournament;

  @override
  State<TournamentDetailScreen> createState() => _TournamentDetailScreenState();
}

class _TournamentDetailScreenState extends State<TournamentDetailScreen> {
  final _api = TournamentApi();
  late Tournament _tournament = widget.tournament;
  TournamentStats _stats = TournamentStats.empty;
  TournamentMvpResult _mvp = TournamentMvpResult.empty;
  List<Match> _matches = [];
  Map<String, Team> _teams = {};
  bool _loading = true;
  int _matchFilter = 0;
  int _boardMode = 0; // 0 batting, 1 bowling

  String? get _token => AppScope.of(context).session?.token;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _matches.isEmpty) _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final token = _token;
    try {
      final results = await Future.wait([repo.getMatches(), repo.getTeams()]);
      final all = results[0] as List<Match>;
      final teams = results[1] as List<Team>;
      final mine =
          all
              .where(
                (m) =>
                    m.tournament.trim().toLowerCase() ==
                    _tournament.name.trim().toLowerCase(),
              )
              .toList()
            ..sort(
              (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                a.createdAt ?? DateTime(0),
              ),
            );
      final stats = await TournamentStats.build(repo, mine);
      TournamentMvpResult mvp = TournamentMvpResult.empty;
      try {
        mvp = await MvpApi().forTournament(_tournament.id);
      } catch (_) {
        // MVP points come from the backend engine; the page still works
        // without them when the server is unreachable.
      }
      Tournament detail = _tournament;
      if (token != null) {
        try {
          detail = await _api.get(token, _tournament.id);
        } catch (_) {
          // keep the header we already have
        }
      }
      if (!mounted) return;
      setState(() {
        _tournament = detail;
        _matches = mine;
        _teams = {for (final t in teams) t.id: t};
        _stats = stats;
        _mvp = mvp;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _share() async {
    final link = '$kPublicBaseUrl/t/${_tournament.id}';
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    _snack('Tournament link copied');
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _savePatch(Map<String, dynamic> payload) async {
    final token = _token;
    if (token == null) return;
    try {
      final updated = await _api.update(token, _tournament.id, payload);
      if (!mounted) return;
      setState(() => _tournament = updated);
    } catch (error) {
      if (!mounted) return;
      _snack(
        error is TournamentApiException
            ? error.message
            : 'Could not save changes.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF101214),
      body: DefaultTabController(
        length: 8,
        child: NestedScrollView(
          headerSliverBuilder: (context, inner) => [
            SliverAppBar(
              pinned: true,
              expandedHeight: 190,
              backgroundColor: AppColors.red,
              foregroundColor: Colors.white,
              leading: IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              actions: [
                IconButton(
                  tooltip: 'Share tournament',
                  onPressed: _share,
                  icon: const Icon(Icons.qr_code_2_rounded),
                ),
                IconButton(
                  tooltip: 'Invite',
                  onPressed: _share,
                  icon: const Icon(Icons.ios_share_rounded),
                ),
                IconButton(
                  tooltip: 'Setup',
                  onPressed: () async {
                    final updated = await Navigator.of(context)
                        .push<Tournament>(
                          MaterialPageRoute(
                            builder: (_) =>
                                TournamentFormScreen(existing: _tournament),
                          ),
                        );
                    if (updated != null && mounted) {
                      setState(() => _tournament = updated);
                      _load();
                    }
                  },
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(background: _banner(scheme)),
            ),
            SliverToBoxAdapter(child: _identity(scheme)),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabStrip(
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white60,
                  indicatorColor: AppColors.red,
                  indicatorWeight: 2.4,
                  indicatorSize: TabBarIndicatorSize.label,
                  dividerColor: Color(0xFF23262A),
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                  unselectedLabelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  tabs: [
                    Tab(text: 'Matches'),
                    Tab(text: 'Teams'),
                    Tab(text: 'Points Table'),
                    Tab(text: 'Leaderboard'),
                    Tab(text: 'Stats'),
                    Tab(text: 'Heroes'),
                    Tab(text: 'Sponsors'),
                    Tab(text: 'Profile'),
                  ],
                ),
                height: 46,
              ),
            ),
          ],
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  children: [
                    _matchesTab(scheme),
                    _teamsTab(scheme),
                    _pointsTab(scheme),
                    _leaderboardTab(scheme),
                    _statsTab(scheme),
                    _heroesTab(scheme),
                    _sponsorsTab(scheme),
                    _profileTab(scheme),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _banner(ColorScheme scheme) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_tournament.bannerUrl.isNotEmpty)
          Image.network(
            _tournament.bannerUrl,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(color: AppColors.red),
          )
        else
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.red, AppColors.redDark, Color(0xFF2A0508)],
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                const Color(0xFF101214),
                const Color(0xFF101214).withValues(alpha: 0.4),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _identity(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Row(
        children: [
          if (_tournament.logoUrl.isNotEmpty)
            Container(
              width: 52,
              height: 52,
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                image: DecorationImage(
                  image: NetworkImage(_tournament.logoUrl),
                  fit: BoxFit.cover,
                ),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tournament.name,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_matches.length} match${_matches.length == 1 ? '' : 'es'} Â· ${_tournament.category}',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  _tournament.dateRange,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            children: [
              SizedBox(
                height: 34,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => showGoLive(context),
                  child: const Text('Go live', style: TextStyle(fontSize: 11)),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 34,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _showHelp,
                  child: const Text(
                    'Need help?',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showHelp() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tournament setup help',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Add rounds, groups and teams from the Points Table tab. '
              'Matches you score with this tournament name appear here '
              'automatically.',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(
                  const ClipboardData(text: 'support@acticossportsandevents.com'),
                );
                Navigator.pop(sheetContext);
                _snack('Support email copied');
              },
              icon: const Icon(Icons.mail_outline_rounded),
              label: const Text('Copy support email'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- matches
  List<Match> get _filteredMatches => _matches.where((m) {
    return switch (_matchFilter) {
      1 => m.status == MatchStatus.live,
      2 => m.status == MatchStatus.setup,
      3 => m.status == MatchStatus.completed,
      _ => true,
    };
  }).toList();

  Widget _matchesTab(ColorScheme scheme) {
    final items = _filteredMatches;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _chipRow(scheme, const ['Filters', 'Live', 'Upcoming', 'Past']),
        const SizedBox(height: 14),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 30),
            child: Column(
              children: [
                Icon(
                  Icons.calendar_month_outlined,
                  size: 42,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 14),
                Text(
                  _matches.isEmpty
                      ? 'Matches will show up here once the organiser adds them.'
                      : 'No matches in this filter.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.teal,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _open(const MatchSetupScreen()),
                    child: const Text('Schedule'),
                  ),
                ),
                TextButton(
                  onPressed: () => _open(const MatchSetupScreen()),
                  child: const Text('Start a match'),
                ),
              ],
            ),
          )
        else
          for (final match in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _matchCard(scheme, match),
            ),
      ],
    );
  }

  Widget _matchCard(ColorScheme scheme, Match match) {
    final teamA = _teams[match.teamAId];
    final teamB = _teams[match.teamBId];
    final status = switch (match.status) {
      MatchStatus.live => ('LIVE', AppColors.red),
      MatchStatus.completed => ('RESULT', AppColors.green),
      MatchStatus.setup => ('UPCOMING', AppColors.grey),
      MatchStatus.abandoned => ('ABANDONED', AppColors.grey),
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(MatchCenterScreen(matchId: match.id)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      match.tournament,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Pill(text: status.$1, color: status.$2),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [
                  _dayLabel(match.createdAt),
                  '${match.overs} Ov',
                  if (match.venue.isNotEmpty) match.venue,
                ].join(' Â· '),
                maxLines: 2,
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              _teamLine(teamA),
              const SizedBox(height: 6),
              _teamLine(teamB),
              if (match.resultText.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  match.resultText,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _teamLine(Team? team) {
    return Row(
      children: [
        if (team != null) TeamBadge(team: team, size: 24),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            team?.name ?? 'Team',
            maxLines: 2,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ teams
  Widget _teamsTab(ColorScheme scheme) {
    final ids = <String>{};
    for (final match in _matches) {
      ids
        ..add(match.teamAId)
        ..add(match.teamBId);
    }
    final teams = ids.map((id) => _teams[id]).whereType<Team>().toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    if (teams.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 28),
        children: [
          Icon(
            Icons.groups_outlined,
            size: 44,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 16),
          const Text(
            'Invite Captains to Add Teams',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'Save time! Share this link with captains, and they\'ll add their teams and players.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: _share,
              child: const Text('SHARE WITH CAPTAINS'),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => _open(const TeamsScreen()),
            child: const Text('ADD MANUALLY'),
          ),
          const SizedBox(height: 20),
          TextButton(
            onPressed: _share,
            child: const Text('Looking for more teams?'),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Teams')),
            TextButton(onPressed: _share, child: const Text('Invite')),
          ],
        ),
        const SizedBox(height: 4),
        for (final team in teams)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  TeamBadge(team: team, size: 38),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      team.name,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${_matches.where((m) => m.teamAId == team.id || m.teamBId == team.id).length} matches',
                    style: TextStyle(
                      fontSize: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        TextButton(
          onPressed: () => _open(const TeamsScreen()),
          child: const Text('Add another team'),
        ),
      ],
    );
  }

  // ----------------------------------------------------------- points table
  Widget _pointsTab(ColorScheme scheme) {
    final standings = _stats.standings;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Points table')),
            TextButton.icon(
              onPressed: () async {
                await _open(TournamentGroupsScreen(tournament: _tournament));
                if (mounted) _load();
              },
              icon: const Icon(Icons.account_tree_outlined, size: 15),
              label: const Text('Rounds'),
            ),
          ],
        ),
        if (standings.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(
              children: [
                Icon(
                  Icons.table_chart_outlined,
                  size: 42,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Standings are not available or not applicable for this tournament.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.teal,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () =>
                        _open(TournamentGroupsScreen(tournament: _tournament)),
                    child: const Text('Create Points Table'),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: _editBonusPoints,
                  child: const Text('Set up bonus points'),
                ),
              ],
            ),
          )
        else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    _cell('Team', flex: 4, header: true),
                    _cell('P', header: true),
                    _cell('W', header: true),
                    _cell('L', header: true),
                    _cell('Pts', header: true),
                    _cell('NRR', flex: 2, header: true),
                  ],
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < standings.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        _cell('${i + 1}. ${standings[i].teamName}', flex: 4),
                        _cell('${standings[i].played}'),
                        _cell('${standings[i].won}'),
                        _cell('${standings[i].lost}'),
                        _cell('${standings[i].points}'),
                        _cell(standings[i].nrrText, flex: 2),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Points and NRR update after every completed match.',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  Widget _cell(String text, {int flex = 1, bool header = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: flex,
      child: Text(
        text,
        maxLines: 2,
        textAlign: flex > 1 ? TextAlign.start : TextAlign.center,
        style: TextStyle(
          fontSize: header ? 9.5 : 11,
          fontWeight: header ? FontWeight.w600 : FontWeight.w700,
          color: header ? scheme.onSurfaceVariant : scheme.onSurface,
        ),
      ),
    );
  }

  void _editBonusPoints() {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bonus points'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Bonus points per team',
            helperText: 'Applied when a team wins a bonus-eligible match.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _snack('Bonus points will apply once playoff rounds are set.');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------- leaderboard
  Widget _leaderboardTab(ColorScheme scheme) {
    final mode = _boardMode;
    final mvpRows = mode == 2
        ? _mvp.players.where((row) => row.total > 0).toList()
        : const <MvpPlayer>[];
    final rows = <({String name, String detail})>[
      if (mode == 1)
        ..._stats.topBowling
            .where((row) => row.ballsBowled > 0)
            .map(
              (row) => (
                name: row.name,
                detail: '${row.wickets} wkts Â· ${row.economyText} econ',
              ),
            )
      else if (mode == 2)
        ...mvpRows.map(
          (row) => (name: row.name, detail: '${row.totalText} pts'),
        )
      else
        ..._stats.topBatting
            .where((row) => row.innings > 0)
            .map(
              (row) => (
                name: row.name,
                detail: '${row.runs} runs Â· ${row.strikeRateText} SR',
              ),
            ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _toggle('Batting', mode == 0, () {
                setState(() => _boardMode = 0);
              }),
              const SizedBox(width: 8),
              _toggle('Bowling', mode == 1, () {
                setState(() => _boardMode = 1);
              }),
              const SizedBox(width: 8),
              _toggle('MVP', mode == 2, () {
                setState(() => _boardMode = 2);
              }),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(
              children: [
                Icon(
                  Icons.sports_cricket_outlined,
                  size: 40,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 12),
                Text(
                  switch (mode) {
                    1 => 'No records found for bowling leaderboard.',
                    2 => 'No MVP points yet. Score a match to build this list.',
                    _ => 'No records found for batting leaderboard.',
                  },
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.teal,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => setState(() => _boardMode = 0),
                    child: const Text('Reset filters'),
                  ),
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < rows.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: mode == 2 && i < mvpRows.length
                  ? () => showMvpBreakdownSheet(
                      context,
                      mvpRows[i],
                      subtitle: 'Tournament MVP',
                    )
                  : null,
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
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
                    Expanded(
                      child: Text(
                        rows[i].name,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      rows[i].detail,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (mode == 2) ...[
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _toggle(String label, bool selected, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.teal : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- stats
  Widget _statsTab(ColorScheme scheme) {
    final s = _stats;
    final tiles = <(String, String)>[
      ('Matches', '${s.matchesPlayed}'),
      ('Innings', '${s.innings}'),
      ('Runs', '${s.runs}'),
      ('Wickets', '${s.wickets}'),
      ('Balls', '${s.balls}'),
      ('Extras', '${s.extras}'),
      ('Fours', '${s.fours}'),
      ('Sixes', '${s.sixes}'),
      ('50s', '${s.fifties}'),
      ('100s', '${s.hundreds}'),
      ('Catches', '${s.catches}'),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        for (var i = 0; i < tiles.length; i += 3)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + 3; j++) ...[
                    if (j > i) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              j < tiles.length ? tiles[j].$2 : '',
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              j < tiles.length ? tiles[j].$1 : '',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 9.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ------------------------------------------------------------------ heroes
  Widget _heroesTab(ColorScheme scheme) {
    final heroes = _tournament.heroes;
    final entries = <(String, String)>[
      ('Player of the tournament', '${heroes['player'] ?? ''}'),
      ('Best batter', '${heroes['batter'] ?? ''}'),
      ('Best bowler', '${heroes['bowler'] ?? ''}'),
    ].where((entry) => entry.$2.isNotEmpty).toList();

    if (entries.isEmpty) {
      final suggested = _mvp.heroes;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 28),
        children: [
          Icon(
            Icons.emoji_events_outlined,
            size: 44,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 16),
          const Text(
            'Give recognition to the best players of your tournament. Set best player, batter, and bowler of the tournament after your final match here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, height: 1.45),
          ),
          const SizedBox(height: 18),
          if (suggested != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.amber.withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 15,
                        color: AppColors.amber,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Suggested from MVP points',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _suggestionRow('Player', suggested.player),
                  _suggestionRow('Batter', suggested.batter),
                  _suggestionRow('Bowler', suggested.bowler),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _savePatch({
                  'heroes': {
                    'player': suggested.player,
                    'batter': suggested.batter,
                    'bowler': suggested.bowler,
                  },
                }),
                child: const Text('Use MVP winners'),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _pickHeroes,
              child: const Text('Pick manually'),
            ),
          ] else
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: _pickHeroes,
                child: const Text('Set tournament heroes'),
              ),
            ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        for (final entry in entries)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.emoji_events_rounded,
                  color: AppColors.amber,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.$1,
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        entry.$2,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        TextButton(onPressed: _pickHeroes, child: const Text('Change heroes')),
      ],
    );
  }

  Widget _suggestionRow(String label, String name) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickHeroes() async {
    final names = _stats.topBatting
        .where((row) => row.innings > 0)
        .map((row) => row.name)
        .toSet()
        .toList();
    if (names.isEmpty) {
      _snack('Score a match first so there are players to pick.');
      return;
    }
    var player = names.first;
    var batter = names.first;
    var bowler = names.first;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Tournament heroes'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _heroDropdown(
                  'Player of the tournament',
                  player,
                  names,
                  (value) => setDialogState(() => player = value),
                ),
                const SizedBox(height: 10),
                _heroDropdown(
                  'Best batter',
                  batter,
                  names,
                  (value) => setDialogState(() => batter = value),
                ),
                const SizedBox(height: 10),
                _heroDropdown(
                  'Best bowler',
                  bowler,
                  names,
                  (value) => setDialogState(() => bowler = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await _savePatch({
        'heroes': {'player': player, 'batter': batter, 'bowler': bowler},
      });
    }
  }

  Widget _heroDropdown(
    String label,
    String value,
    List<String> options,
    ValueChanged<String> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final name in options)
          DropdownMenuItem(value: name, child: Text(name)),
      ],
      onChanged: (next) {
        if (next != null) onChanged(next);
      },
    );
  }

  // ---------------------------------------------------------------- sponsors
  Widget _sponsorsTab(ColorScheme scheme) {
    final sponsors = _tournament.sponsors;
    if (sponsors.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 28),
        children: [
          Icon(
            Icons.campaign_outlined,
            size: 42,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 16),
          const Text(
            'Add your sponsors',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Promote local brands on your tournament page.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: _addSponsor,
              child: const Text('ADD SPONSOR'),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        for (final sponsor in sponsors)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.campaign_rounded, color: AppColors.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    sponsor is Map
                        ? '${sponsor['name'] ?? 'Sponsor'}'
                        : '$sponsor',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        TextButton(onPressed: _addSponsor, child: const Text('Add sponsor')),
      ],
    );
  }

  Future<void> _addSponsor() async {
    final name = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add sponsor'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Sponsor name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (saved == true && mounted) {
      final list = [
        ..._tournament.sponsors,
        {'name': name.text.trim()},
      ];
      await _savePatch({'sponsors': list});
    }
    name.dispose();
  }

  // ----------------------------------------------------------------- profile
  Widget _profileTab(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        const SectionHeader(title: 'Tournament setup help'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Help videos',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(onPressed: _showHelp, child: const Text('View')),
                ],
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              const SizedBox(height: 10),
              Text(
                'Cricket support',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showHelp,
                      icon: const Icon(Icons.call_outlined, size: 15),
                      label: const Text('Call', style: TextStyle(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showHelp,
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 15,
                      ),
                      label: const Text(
                        'WhatsApp',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: 'Organiser details'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              _detailRow('Name', _tournament.organiserName),
              _detailRow('Number', _tournament.organiserNumber),
              _detailRow('Email', _tournament.organiserEmail),
              _detailRow('City', _tournament.city),
              _detailRow('Ground', _tournament.ground),
              _detailRow('Category', _tournament.category),
              _detailRow('Ball', _tournament.ballType),
              _detailRow('Pitch', _tournament.pitchType, last: true),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: 'Setup progress'),
        _progressTile(
          scheme,
          'Rounds',
          _tournament.rounds.isEmpty
              ? 'Not set'
              : _tournament.rounds.join(', '),
          done: _tournament.rounds.isNotEmpty,
        ),
        _progressTile(
          scheme,
          'Groups',
          _tournament.groups.isEmpty
              ? 'Not set'
              : '${_tournament.groups.length} group${_tournament.groups.length == 1 ? '' : 's'}',
          done: _tournament.groups.isNotEmpty,
        ),
        _progressTile(
          scheme,
          'Teams',
          '${_matches.expand((m) => [m.teamAId, m.teamBId]).toSet().length} in matches',
          done: _matches.isNotEmpty,
        ),
        _progressTile(
          scheme,
          'Matches',
          '${_matches.length} scheduled',
          done: _matches.isNotEmpty,
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () async {
            final updated = await Navigator.of(context).push<Tournament>(
              MaterialPageRoute(
                builder: (_) => TournamentFormScreen(existing: _tournament),
              ),
            );
            if (updated != null && mounted) {
              setState(() => _tournament = updated);
              _load();
            }
          },
          child: const Text('Edit tournament details'),
        ),
      ],
    );
  }

  Widget _progressTile(
    ColorScheme scheme,
    String label,
    String value, {
    required bool done,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 16,
            color: done ? AppColors.green : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool last = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 90,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  value.isEmpty ? 'Not set' : value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!last) Divider(height: 1, color: scheme.outlineVariant),
      ],
    );
  }

  Widget _chipRow(ColorScheme scheme, List<String> labels) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.tune_rounded, size: 14),
                const SizedBox(width: 4),
                Text('Filters', style: TextStyle(fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          for (var i = 1; i < labels.length; i++) ...[
            GestureDetector(
              onTap: () => setState(() => _matchFilter = i),
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: _matchFilter == i
                      ? AppColors.teal
                      : scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _matchFilter == i
                        ? Colors.white
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _dayLabel(DateTime? date) {
    if (date == null) return '';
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
    return '${local.day.toString().padLeft(2, '0')}-${months[local.month - 1]}-${local.year % 100}';
  }
}

class _TabStrip extends SliverPersistentHeaderDelegate {
  _TabStrip(this.tabBar, {required this.height});

  final TabBar tabBar;
  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return Material(color: const Color(0xFF101214), child: tabBar);
  }

  @override
  bool shouldRebuild(covariant _TabStrip oldDelegate) =>
      oldDelegate.height != height;
}
