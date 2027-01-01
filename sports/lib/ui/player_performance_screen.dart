import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/cricket_career.dart';
import '../data/discovery_api.dart';
import '../data/models.dart';
import '../data/shared_link.dart';
import '../domain/duel.dart';
import '../state/app_state.dart';
import 'change_photo.dart';
import 'cricket_profile_screen.dart';
import 'edit_cricket_profile.dart';
import 'match_center_screen.dart';
import 'person_avatar.dart';
import 'player_card.dart';
import 'profile_cover.dart';
import 'share_sheet.dart';
import 'tabbed_page.dart';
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

class _PlayerPerformanceScreenState extends State<PlayerPerformanceScreen>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
    length: 4,
    vsync: this,
    initialIndex: widget.compare ? 2 : 0,
  );

  /// The page belongs to the signed-in person.
  bool get _own => widget.initialCareer == null;

  Map<String, dynamic> _myProfile = const {};
  Map<String, dynamic> _profile = const {};
  CricketCareer _career = CricketCareer.empty;
  Map<String, Team> _teams = {};
  Map<String, Player> _players = {};
  List<Player> _roster = [];

  /// How many balls brought how many runs off the bat, in all innings.
  Map<int, int> _shots = {};

  String? _opponentId;
  CricketCareer? _opponentCareer;
  String _opponentPhoto = '';

  /// Me against their bowling, and they against mine.
  (Duel, Duel)? _duels;
  bool _opponentLoading = false;

  bool _loading = true;
  bool _started = false;
  bool _allBatting = false;
  bool _allBowling = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  String get _username => _profile['username']?.toString() ?? '';

  String get _avatarUrl {
    final remote = _profile['avatarUrl']?.toString();
    // Without a connection the picture of this phone is shown.
    return remote ?? (_own ? AppScope.of(context).avatarUrl : '');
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
          await CricketCareer.ofProfile(
            repo: repo,
            profile: profile,
            userName: app.userName,
          );
      final myProfile = profile;
      if (widget.initialProfile != null) {
        profile = widget.initialProfile!;
      }

      bool batted(BallEvent event) =>
          event.batterId == career.linkedPlayerId ||
          career.playerIds.contains(event.batterId);
      final shots = <int, int>{};
      for (final innings in career.recent) {
        for (final event in await repo.getEvents(innings.inningsId)) {
          if (!batted(event) || event.extraType == ExtraType.wide) continue;
          final runs = runsOffBat(event);
          shots[runs] = (shots[runs] ?? 0) + 1;
        }
      }

      if (!mounted) return;
      final me = myProfile['playerId']?.toString() ?? '';
      setState(() {
        _myProfile = myProfile;
        _profile = profile;
        _career = career;
        _shots = shots;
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
    final selected = await pickPlayer(
      context,
      title: 'Compare with',
      players: _roster,
      teams: _teams,
      selected: _opponentId ?? '',
    );
    if (selected == null || !mounted) return;
    // From the search button the numbers are on another tab.
    if (_tabs.index < 2) _tabs.animateTo(2);
    await _setOpponent(selected);
  }

  Future<void> _setOpponent(String selected) async {
    final app = AppScope.of(context);
    final repo = app.repository;
    final mine = _isMe(selected);
    setState(() {
      _opponentId = selected;
      _opponentCareer = null;
      _opponentPhoto = mine ? app.avatarUrl : '';
      _duels = null;
      _opponentLoading = true;
    });
    // The scorecards on this phone first; then, from the server, the picture
    // and what the same person did in other teams.
    final career = mine
        ? await CricketCareer.ofProfile(
            repo: repo,
            profile: _myProfile,
            userName: app.userName,
          )
        : await CricketCareer.build(repo: repo, playerId: selected);
    await _showOpponent(selected, career);
    if (mine) return;
    final facts = await loadPlayer(
      repo,
      playerId: selected,
      name: career.linkedPlayerName,
    );
    if (facts.card.avatarUrl.isNotEmpty || facts.card.playerIds.length > 1) {
      await _showOpponent(selected, facts.career, facts.card.avatarUrl);
    }
  }

  Future<void> _showOpponent(
    String id,
    CricketCareer career, [
    String? photo,
  ]) async {
    if (!mounted || _opponentId != id) return;
    final repo = AppScope.of(context).repository;
    final batted = await Duel.between(repo, batter: _career, bowler: career);
    final bowled = await Duel.between(repo, batter: career, bowler: _career);
    if (!mounted || _opponentId != id) return;
    setState(() {
      _opponentCareer = career;
      _opponentPhoto = photo ?? _opponentPhoto;
      _duels = (batted, bowled);
      _opponentLoading = false;
    });
  }

  bool _isMe(String playerId) =>
      playerId == _myProfile['playerId']?.toString() ||
      (_myProfile['playerIds'] as List?)?.contains(playerId) == true;

  Future<void> _link() async {
    final current = _profile['playerId']?.toString() ?? '';
    if (await linkMyPlayer(context, current: current) && mounted) await _load();
  }

  Future<void> _edit() async {
    if (await editCricketProfile(context, _profile) && mounted) await _load();
  }

  Future<void> _changePhoto() async {
    if (await changeProfilePhoto(context) && mounted) await _load();
  }

  Future<void> _openProfile() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CricketProfileScreen()),
    );
    if (mounted) await _load();
  }

  void _openMatch(String matchId) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MatchCenterScreen(matchId: matchId),
    ),
  );

  Future<void> _share([List<String> form = const []]) => showShareSheet(
    context,
    title: _name,
    lines: [
      'Matches ${_career.matches} · Runs ${_career.runs} · '
          'Wickets ${_career.bowling.wickets}',
      ...form,
    ],
    link: publicLink(
      _username.isEmpty ? '/' : '/p/${Uri.encodeComponent(_username)}',
    ),
  );

  void _explain(String title, String text) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK'),
        ),
      ],
    ),
  );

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

    // As high as the picture, or the text beside it when that is larger.
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final headerHeight = kToolbarHeight + 18 + math.max(112.0, 20 + 96 * scale);
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;

    return Scaffold(
      body: NestedScrollView(
          headerSliverBuilder: (context, innerScrolled) => [
            SliverTucked(
              by: top,
              sliver: SliverAppBar(
                pinned: true,
                expandedHeight: headerHeight,
                backgroundColor: AppColors.hero.last,
                foregroundColor: Colors.white,
                // The header is dark in every theme.
                systemOverlayStyle: SystemUiOverlayStyle.light,
                leading: IconButton(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                title: CollapsedTitle(
                  _name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                actions: [
                  IconButton(
                    tooltip: 'Search a player to compare',
                    onPressed: _pickOpponent,
                    icon: const Icon(Icons.search_rounded),
                  ),
                  IconButton(
                    tooltip: 'Compare',
                    onPressed: () => _tabs.animateTo(2),
                    icon: const Icon(Icons.compare_arrows_rounded),
                  ),
                  IconButton(
                    tooltip: 'Share',
                    onPressed: _share,
                    icon: const Icon(Icons.ios_share_rounded),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.pin,
                  background: _headerBanner(top),
                ),
              ),
            ),
          ],
          body: TabsBelowHeader(
            color: AppColors.hero.last,
            tabs: TabBar(
              controller: _tabs,
              // Large text needs more room than the screen has.
              isScrollable: scale > 1.15,
              tabAlignment: scale > 1.15
                  ? TabAlignment.start
                  : TabAlignment.fill,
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
            child: TabBarView(
              controller: _tabs,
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

  /// Below the buttons of the app bar: the picture beside the name.
  Widget _headerBanner(double top) {
    final facts = [
      ('Role', _role),
      ('Bats', _battingStyle),
      ('Bowls', _bowlingStyle),
    ];
    final city = _profile['city']?.toString() ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        ProfileCover(
          url: _profile['coverUrl']?.toString() ?? '',
          person: _username.isEmpty ? _name : _username,
        ),
        // White text stays readable on every photo.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x99070A0D), Color(0xCC070A0D)],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, top + 4, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                button: _own,
                label: _own ? 'Change profile picture' : null,
                child: GestureDetector(
                  onTap: _own ? _changePhoto : null,
                  child: Container(
                    width: 92,
                    height: 112,
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white54, width: 1.5),
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _avatar(),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: InkWell(
                  onTap: _own ? _edit : null,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      if (city.isNotEmpty)
                        Text(
                          city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: Colors.white70,
                          ),
                        ),
                      const SizedBox(height: 6),
                      for (final (label, value) in facts)
                        if (value.isNotEmpty || _own) _bannerFact(label, value),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _avatar() {
    final initial = _name.isEmpty
        ? '?'
        : _name.characters.first.toUpperCase();
    return PersonPicture(
      url: _avatarUrl,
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

  Widget _bannerFact(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Text.rich(
      TextSpan(
        text: '$label  ',
        children: [
          TextSpan(
            text: value.isEmpty ? 'Add' : value,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, height: 1.3, color: Colors.white70),
    ),
  );

  // ---------------------------------------------------------------- batting
  Widget _battingTab(BuildContext context) {
    final career = _career;
    final scheme = Theme.of(context).colorScheme;
    final form = career.recent;
    final visible = _allBatting ? form : form.take(5).toList();
    final lastFive = form.take(5).toList();
    final notOutInFive = lastFive.where((i) => !i.isOut).length;
    final runsInFive = lastFive.fold<int>(0, (sum, i) => sum + i.runs);
    final dismissal = _topDismissal(lastFive);

    if (!career.isLinked) {
      return _noPlayerState();
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _sectionBar(
          scheme,
          'Current form',
          help:
              'The latest innings first. A star means not out, and "Ov" is how '
              'many overs the match had. Tap an innings to open its match.',
          onShare: form.isEmpty
              ? null
              : () => _share([
                  'Last innings: ${lastFive.map((i) => '${i.scoreText} (${i.balls})').join(', ')}',
                ]),
        ),
        const SizedBox(height: 6),
        _formTable(
          context,
          header: const ['Score', 'Innings', 'Ov', 'Date'],
          matchIds: [for (final item in visible) item.matchId],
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
        _viewAll(
          form.length,
          _allBatting,
          () => setState(() => _allBatting = !_allBatting),
        ),
        const SizedBox(height: 8),
        _statLine('$runsInFive', 'Total runs in last 5 innings'),
        const SizedBox(height: 8),
        _statLine(
          '${dismissal?.times ?? 0}',
          dismissal == null
              ? 'Dismissals in last 5 innings'
              : '${dismissal.how} in last 5 innings',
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
              child: _bigStat('4s / 6s', '${career.fours}/${career.sixes}'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _bigStat(
                'Boundary runs',
                '${career.fours * 4 + career.sixes * 6}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _sectionBar(
          scheme,
          'Shots analysis',
          help:
              'What each ball faced brought, in all innings together. Where a '
              'shot went is not written down while scoring.',
        ),
        const SizedBox(height: 8),
        if (_shots.isEmpty)
          _unavailableCard(
            scheme,
            title: 'No balls faced yet',
            body: 'Dots, singles and boundaries appear after the first innings.',
          )
        else
          _bars(scheme, [
            ('Dot balls', _shots[0] ?? 0),
            ('Singles', _shots[1] ?? 0),
            ('Twos', _shots[2] ?? 0),
            ('Threes', _shots[3] ?? 0),
            ('Fours', _shots[4] ?? 0),
            if ((_shots[5] ?? 0) > 0) ('Fives', _shots[5]!),
            ('Sixes', _shots[6] ?? 0),
          ]),
      ],
    );
  }

  /// How they were out most often, and how many times.
  ({String how, int times})? _topDismissal(List<CareerInnings> innings) {
    final counts = <String, int>{};
    for (final item in innings) {
      if (!item.isOut) continue;
      counts[item.outLabel] = (counts[item.outLabel] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return (how: entries.first.key, times: entries.first.value);
  }

  Widget _viewAll(int count, bool all, VoidCallback onPressed) => count <= 5
      ? const SizedBox.shrink()
      : Center(
          child: TextButton(
            onPressed: onPressed,
            child: Text(all ? 'Show less' : 'View all $count'),
          ),
        );

  /// How often each thing happened, as bars of the same colour.
  Widget _bars(ColorScheme scheme, List<(String, int)> rows) {
    final total = rows.fold<int>(0, (sum, row) => sum + row.$2);
    final quiet = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (final (label, count) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: quiet,
                    ),
                  ),
                  Expanded(
                    flex: 6,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: total == 0 ? 0 : count / total,
                        minHeight: 8,
                        backgroundColor: scheme.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation(AppColors.limeVolt),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text.rich(
                      TextSpan(
                        text: '$count',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                        children: [
                          TextSpan(
                            text: total == 0
                                ? ''
                                : '  ${(count / total * 100).round()}%',
                            style: quiet,
                          ),
                        ],
                      ),
                      maxLines: 1,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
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

    final recent = _allBowling
        ? bowling.recent
        : bowling.recent.take(5).toList();
    final lastFive = bowling.recent.take(5).toList();
    final wicketsFive = lastFive.fold<int>(0, (s, i) => s + i.wickets);
    final boundariesFive = lastFive.fold<int>(
      0,
      (s, i) => s + i.fours + i.sixes,
    );
    final dotsFive = lastFive.fold<int>(0, (s, i) => s + i.dotBalls);
    final wicketRows = [
      ('Caught', bowling.caught),
      ('Bowled', bowling.bowled),
      ('LBW', bowling.lbw),
      ('Stumped', bowling.stumped),
    ];
    final otherWickets =
        bowling.wickets - wicketRows.fold<int>(0, (s, row) => s + row.$2);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _sectionBar(
          scheme,
          'Current form',
          help:
              'The latest spells first: overs, maidens, runs and wickets. Tap '
              'a spell to open its match.',
          onShare: lastFive.isEmpty
              ? null
              : () => _share([
                  'Last spells: ${lastFive.map((i) => '${i.wickets}/${i.runs}').join(', ')}',
                ]),
        ),
        const SizedBox(height: 6),
        _formTable(
          context,
          header: const ['O-M-R-W', 'Innings', 'Ov', 'Date'],
          matchIds: [for (final item in recent) item.matchId],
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
        _viewAll(
          bowling.recent.length,
          _allBowling,
          () => setState(() => _allBowling = !_allBowling),
        ),
        const SizedBox(height: 8),
        _statLine('$wicketsFive', 'Total wickets in last 5 innings'),
        const SizedBox(height: 8),
        _statLine('$dotsFive', 'Dot balls in last 5 innings'),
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
                'Dot balls',
                bowling.balls == 0
                    ? '—'
                    : '${((bowling.dotBalls / bowling.balls) * 100).toStringAsFixed(0)}%',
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
            ],
          ),
        ),
        const SizedBox(height: 18),
        _sectionBar(
          scheme,
          'How the wickets came',
          help: 'Every wicket credited to the bowler, in all matches together.',
        ),
        const SizedBox(height: 8),
        if (bowling.wickets == 0)
          _unavailableCard(
            scheme,
            title: 'No wickets yet',
            body: 'Caught, bowled, LBW and stumped are counted here.',
          )
        else
          _bars(scheme, [
            ...wicketRows,
            if (otherWickets > 0) ('Other', otherWickets),
          ]),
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
        if (faceOff && opponent == null)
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
                  if (_duels case (final batted, final bowled)) ...[
                    if (batted.balls > 0)
                      _kv(
                        scheme,
                        '$_name facing ${opponent.linkedPlayerName}',
                        batted.text,
                      ),
                    if (bowled.balls > 0)
                      _kv(
                        scheme,
                        '${opponent.linkedPlayerName} facing $_name',
                        bowled.text,
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          _comparisonTable(scheme, opponent),
          const SizedBox(height: 10),
          Center(
            child: TextButton.icon(
              onPressed: _pickOpponent,
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('Choose another player'),
            ),
          ),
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
    final url = me ? _avatarUrl : _opponentPhoto;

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
                  PersonPicture(
                    url: url,
                    cacheWidth: 600,
                    fallback: _initialBlock(context, player.name),
                  )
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
              'Choose the player you are on the scorecards, and this page '
              'builds itself from every ball you have faced and bowled.',
          action: Column(
            children: [
              FilledButton.icon(
                onPressed: _link,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Link player'),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _openProfile,
                child: const Text('Open cricket profile'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionBar(
    ColorScheme scheme,
    String title, {
    required String help,
    VoidCallback? onShare,
  }) {
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          visualDensity: VisualDensity.compact,
          icon: Icon(icon, size: 18, color: scheme.onSurfaceVariant),
        );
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
        button(
          Icons.help_outline_rounded,
          'What is this?',
          () => _explain(title, help),
        ),
        if (onShare != null)
          button(Icons.ios_share_rounded, 'Share form', onShare),
      ],
    );
  }

  Widget _formTable(
    BuildContext context, {
    required List<String> header,
    required List<List<String>> rows,
    required List<String> matchIds,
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
            for (final (index, row) in rows.indexed)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openMatch(matchIds[index]),
                child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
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
