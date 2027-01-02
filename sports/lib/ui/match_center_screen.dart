import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/badge_api.dart';
import '../data/match_notes_api.dart';
import '../data/match_video.dart';
import '../data/mvp_api.dart';
import '../data/organiser_api.dart';
import '../data/repository.dart';
import '../data/shared_link.dart';
import '../domain/scoring_engine.dart';
import '../state/app_state.dart';
import 'achievement_badge.dart';
import 'delete_match.dart';
import 'live_videos.dart';
import 'match_highlights_screen.dart';
import 'match_video_screen.dart';
import 'mvp_breakdown_sheet.dart';
import 'partnership_section.dart';
import 'share_sheet.dart';
import 'theme.dart';
import 'video_link_screen.dart';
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
  List<MatchNotesGroup> _noteGroups = [];
  bool _notesAi = false;
  MatchVideo? _video;
  bool _canLinkVideo = false;
  final Set<int> _collapsed = {};
  int _overInnings = 0;
  bool _oversNewestFirst = true;
  bool _loading = true;
  bool _refreshing = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    countView(matchId: widget.matchId);
    _load();
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await _load();
    if (mounted) setState(() => _refreshing = false);
  }

  /// Shows the match as it is on the phone at once, then what the server adds:
  /// newer balls, MVP points, badges, notes and the video, each on its own.
  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final extras = _loadExtras();
    if (!await _showMatch(repo) || !(_match?.isOver ?? false)) {
      // Somebody else may be scoring, so the copy on this phone can be old.
      await repo.refresh();
      await _showMatch(repo);
      if (mounted) setState(() => _loading = false);
    }
    await extras;
  }

  Future<void> _loadExtras() async {
    // The match page works without any of these.
    Future<void> part<T>(Future<T> Function() load, void Function(T) show) async {
      try {
        final value = await load();
        if (mounted) setState(() => show(value));
      } catch (_) {}
    }

    await Future.wait([
      part(() => MvpApi().forMatch(widget.matchId), (v) => _mvp = v),
      part(() => BadgeApi().forMatch(widget.matchId), (v) => _badges = v),
      part(() => MatchNotesApi().forMatch(widget.matchId), (v) {
        _noteGroups = v.groups;
        _notesAi = v.ai;
      }),
      _loadVideo(),
    ]);
  }

  /// False when this phone does not have the match.
  Future<bool> _showMatch(CricketRepository repo) async {
    final match = await repo.getMatch(widget.matchId);
    if (match == null) return false;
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
        oversLimit: match.oversOf(innings.number),
        lastBatter: match.lastBatterBats,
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
    if (!mounted) return true;
    setState(() {
      _match = match;
      _teamA = teams.where((t) => t.id == match.teamAId).firstOrNull;
      _teamB = teams.where((t) => t.id == match.teamBId).firstOrNull;
      _players = names;
      _innings = views;
      _squad = squad;
      _loading = false;
    });
    return true;
  }

  Future<void> _loadVideo() async {
    try {
      final state = await const MatchVideoApi().load(widget.matchId);
      if (!mounted) return;
      setState(() {
        _video = state.video;
        _canLinkVideo = state.canManage;
      });
    } catch (_) {
      // The match page works without a video.
    }
  }

  String get _title => '${_teamA?.name ?? 'Team A'} vs ${_teamB?.name ?? 'Team B'}';

  /// Fits beside the buttons of the top bar, where a tournament's name does not.
  String get _shortTitle {
    String short(Team? team, String other) => team == null
        ? other
        : team.shortName.isEmpty
        ? team.name
        : team.shortName;
    return '${short(_teamA, 'Team A')} v ${short(_teamB, 'Team B')}';
  }

  Future<void> _linkVideo() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VideoLinkScreen(matchId: widget.matchId, title: _title),
      ),
    );
    if (mounted) await _loadVideo();
  }

  String _name(String id) => _players[id]?.name ?? id;

  Future<void> _share() async {
    final match = _match;
    if (match == null) return;
    await showShareSheet(
      context,
      title: _title,
      lines: [
        for (final view in _innings)
          '${view.team?.name ?? 'Team'}: ${view.state.runs}/${view.state.wickets} (${view.state.oversText})',
        match.resultText,
      ],
      link: publicLink('/m/${widget.matchId}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Match')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final match = _match;
    if (match == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Match')),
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
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(_shortTitle, semanticsLabel: _title),
          ),
          actions: [
            if (_canLinkVideo)
              IconButton(
                tooltip: 'YouTube live',
                onPressed: _linkVideo,
                icon: const Icon(Icons.smart_display_outlined),
              ),
            if (!match.isOver)
              IconButton(
                tooltip: 'Refresh',
                onPressed: _refreshing ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            IconButton(
              tooltip: 'Highlights',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MatchHighlightsScreen(
                    matchId: widget.matchId,
                    title: _title,
                  ),
                ),
              ),
              icon: const Icon(Icons.star_outline_rounded),
            ),
            IconButton(
              tooltip: 'Share match',
              onPressed: _share,
              icon: const Icon(Icons.ios_share_rounded),
            ),
            if (_canLinkVideo)
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) {
                  if (v == 'delete') {
                    confirmDeleteMatch(
                      context,
                      matchId: widget.matchId,
                      title: _title,
                    );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'delete', child: Text('Delete match')),
                ],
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
        body: Column(
          children: [
            // It may go live, or change, while this page is open.
            LiveVideosBuilder(
              builder: (context, videos) => switch (videos[widget.matchId] ?? _video) {
                final video? => _videoCard(context, video),
                null => const SizedBox.shrink(),
              },
            ),
            Expanded(
              child: TabBarView(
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
          ],
        ),
      ),
    );
  }

  Widget _videoCard(BuildContext context, MatchVideo video) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => openMatchVideo(context, video),
          leading: Icon(
            Icons.play_circle_fill_rounded,
            color: AppColors.red,
            size: 34,
          ),
          title: Text(
            video.isLive
                ? 'Watch live'
                : video.isEnded
                ? 'Watch the recording'
                : 'Live video starts soon',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            video.isEnded ? 'With the score' : 'With the live score',
            style: const TextStyle(fontSize: 11.5),
          ),
          trailing: video.isLive
              ? Pill(text: 'LIVE', color: AppColors.red, dot: true)
              : const Icon(Icons.chevron_right_rounded),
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
    final toss = match.details.tossOpen
        ? 'Not yet'
        : '$tossTeam elected to '
              '${match.tossDecision == TossDecision.bat ? 'bat' : 'bowl'}';
    final rows = <(String, String)>[
      (
        'Tournament',
        match.tournament.isEmpty ? 'Individual match' : match.tournament,
      ),
      if (match.details.round.isNotEmpty) ('Round', match.details.round),
      (
        'Match type',
        match.details.format.isEmpty ? 'Limited Overs' : match.details.format,
      ),
      ('Overs', '${match.overs}'),
      if (match.details.ballType.isNotEmpty)
        ('Ball', match.details.ballType),
      if (match.details.pitchType.isNotEmpty)
        ('Pitch', match.details.pitchType),
      ('Date & time', _dateTimeLabel(match.createdAt)),
      ('Venue', match.venue.isEmpty ? 'Not recorded' : match.venue),
      ('Toss', toss),
      if (match.status == MatchStatus.live &&
          match.details.breakStatus.isNotEmpty)
        ('Break', match.details.breakStatus),
      if (_revisedTarget(match) case final target?)
        ('Revised target', target),
      ('Match ID', match.id),
    ];
    final remarks = [
      (title: 'Scorer notes', lines: match.details.notes),
      (title: 'Scorecard changes', lines: match.details.edits),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        const SectionHeader(title: 'Match details'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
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
                      if (rows[i].$1 == 'Venue')
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: rows[i].$2));
                            ScaffoldMessenger.of(context)
                              ..clearSnackBars()
                              ..showSnackBar(
                                const SnackBar(content: Text('Venue copied')),
                              );
                          },
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: scheme.onSurfaceVariant,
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
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Match notes')),
            if (_notesAi)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.neonSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'AI',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    color: AppColors.teal,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (_noteGroups.isEmpty)
          _notesCard(
            _NotesGroup(
              title: match.tournament.isEmpty
                  ? 'Match summary'
                  : match.tournament,
              lines: _fallbackNotes(match),
            ),
          )
        else
          for (final group in _noteGroups)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _notesCard(
                _NotesGroup(title: group.title, lines: group.lines),
              ),
            ),
        // What the scorer wrote down, newest first.
        for (final (:title, :lines) in remarks)
          if (lines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _notesCard(
                _NotesGroup(
                  title: title,
                  lines: [
                    for (final note in lines.reversed)
                      note.score.isEmpty
                          ? note.text
                          : '${note.text} (${note.score})',
                  ],
                ),
              ),
            ),
      ],
    );
  }

  /// "58 from 6 overs (DLS)", once rain made the match shorter.
  String? _revisedTarget(Match match) {
    if (!match.details.isRevised) return null;
    final target = _innings
        .where((view) => view.innings.number == 2)
        .firstOrNull
        ?.innings
        .target;
    final method = match.details.revisedBy;
    return [
      target == null
          ? '${match.oversOf(2)} overs'
          : '$target from ${match.oversOf(2)} overs',
      if (method.isNotEmpty) '($method)',
    ].join(' ');
  }

  Widget _notesCard(_NotesGroup group) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.title,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final line in group.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.45,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<String> _fallbackNotes(Match match) {
    if (_innings.isEmpty)
      return const ['Scoring has not started for this match.'];
    final lines = <String>[];
    for (final view in _innings) {
      lines.add(
        '${view.team?.name ?? 'Team'}: ${view.state.runs}/${view.state.wickets} '
        'in ${view.state.oversText} overs',
      );
    }
    if (match.resultText.isNotEmpty) lines.add(match.resultText);
    return lines;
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
    List<MatchPlayer> playersOf(Team? team) =>
        _squad.where((entry) => entry.teamId == team?.id).toList()
          ..sort((a, b) => a.battingOrder.compareTo(b.battingOrder));
    final left = playersOf(_teamA);
    final right = playersOf(_teamB);
    final rows = left.length > right.length ? left.length : right.length;

    Widget header(Team? team, {required bool alignEnd}) {
      return Row(
        mainAxisAlignment: alignEnd
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!alignEnd && team != null) TeamBadge(team: team, size: 26),
          if (!alignEnd) const SizedBox(width: 8),
          Flexible(
            child: Text(
              team?.shortName.isNotEmpty == true
                  ? team!.shortName
                  : (team?.name ?? 'Team'),
              maxLines: 1,
              textAlign: alignEnd ? TextAlign.end : TextAlign.start,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
          if (alignEnd) const SizedBox(width: 8),
          if (alignEnd && team != null) TeamBadge(team: team, size: 26),
        ],
      );
    }

    Widget cell(MatchPlayer? entry, {required bool alignEnd}) {
      if (entry == null) return const SizedBox.shrink();
      final name = _name(entry.playerId);
      final role = _players[entry.playerId]?.role.label ?? '';
      final content = Column(
        crossAxisAlignment: alignEnd
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 1,
            textAlign: alignEnd ? TextAlign.end : TextAlign.start,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
          if (role.isNotEmpty)
            Text(
              role,
              maxLines: 1,
              style: TextStyle(fontSize: 8.5, color: scheme.onSurfaceVariant),
            ),
        ],
      );
      return Row(
        mainAxisAlignment: alignEnd
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!alignEnd)
            CircleAvatar(
              radius: 15,
              backgroundColor: scheme.surfaceContainerHigh,
              child: Text(
                name.substring(0, 1).toUpperCase(),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          if (!alignEnd) const SizedBox(width: 8),
          Flexible(child: content),
          if (alignEnd) const SizedBox(width: 8),
          if (alignEnd)
            CircleAvatar(
              radius: 15,
              backgroundColor: scheme.surfaceContainerHigh,
              child: Text(
                name.substring(0, 1).toUpperCase(),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
      children: [
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(child: header(_teamA, alignEnd: false)),
                    Expanded(child: header(_teamB, alignEnd: true)),
                  ],
                ),
              ),
              Container(
                width: double.infinity,
                color: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
                padding: const EdgeInsets.symmetric(vertical: 6),
                alignment: Alignment.center,
                child: const Text(
                  'Playing Squad',
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800),
                ),
              ),
              for (var i = 0; i < rows; i++)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: cell(
                          i < left.length ? left[i] : null,
                          alignEnd: false,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 26,
                        color: scheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                      Expanded(
                        child: cell(
                          i < right.length ? right[i] : null,
                          alignEnd: true,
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
          _mvpCard(context, players[i], i),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.neonSoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'MVP now uses Pressure Index',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _showMvpExplain(context),
                child: const Text(
                  'Know more',
                  style: TextStyle(fontSize: 10.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mvpCard(BuildContext context, MvpPlayer player, int index) {
    final scheme = Theme.of(context).colorScheme;
    final potm = player.playerId == _playerOfMatch?.playerId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showMvpBreakdownSheet(
            context,
            player,
            subtitle: potm ? 'Player of the Match' : null,
          ),
          child: Stack(
            children: [
              Positioned(
                right: -28,
                top: -18,
                bottom: -18,
                child: Container(
                  width: 130,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(80),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    CircleAvatar(
                      radius: 21,
                      backgroundColor: scheme.surfaceContainerHigh,
                      child: Text(
                        player.name.isEmpty
                            ? '?'
                            : player.name.substring(0, 1).toUpperCase(),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  player.name,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (potm) ...[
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
                                  child: Text(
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
                            _teamNameOf(player.playerId),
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
                      player.totalText,
                      style: const TextStyle(
                        fontSize: 15,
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
            ],
          ),
        ),
      ),
    );
  }

  String _teamNameOf(String playerId) {
    for (final entry in _squad) {
      if (entry.playerId != playerId) continue;
      if (entry.teamId == _teamA?.id) return _teamA?.name ?? '';
      if (entry.teamId == _teamB?.id) return _teamB?.name ?? '';
    }
    return '';
  }

  void _showMvpExplain(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Pressure Index MVP'),
        content: const Text(
          'Every delivery moves the batting side\'s win probability. The batter '
          'is credited with that swing, the bowler with the opposite, and '
          'fielders get a share on catches and run outs. Runs, boundaries, '
          'wickets, dots, maidens and economy add the base points, and the '
          'pressure swing nudges the ranking in tight games.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  Widget _summaryTab(BuildContext context, Match match) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        if (_innings.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < _innings.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  _inningsSummaryRow(
                    context,
                    _innings[i],
                    isLast: i == _innings.length - 1,
                    resultText: i == _innings.length - 1
                        ? match.resultText
                        : '',
                  ),
                ],
              ],
            ),
          ),
        if (_innings.isEmpty)
          Text('No play yet', style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 6),
        SectionHeader(title: _finished ? 'Heroes of the match' : 'Best so far'),
        _heroes(context),
        if (_starPerformers.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionHeader(title: 'Star performers'),
          for (final player in _starPerformers) _starRow(context, player),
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

  Widget _inningsSummaryRow(
    BuildContext context,
    _InningsView view, {
    required bool isLast,
    required String resultText,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final live = _match?.status == MatchStatus.live;
    final pause = _match?.details.breakStatus ?? '';
    final statusText = live
        ? (isLast ? (pause.isEmpty ? 'Live' : pause) : '')
        : _match?.status == MatchStatus.abandoned
        ? (isLast ? 'Abandoned' : '')
        : (isLast && _innings.length > 1 ? 'Result' : '');
    final statusColor = live ? AppColors.red : AppColors.green;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            view.team?.name ?? 'Team',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${view.state.runs}/${view.state.wickets}',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '(${view.state.oversText})',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const Spacer(),
              if (statusText.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: statusColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Total overs ${view.state.oversText}',
              style: TextStyle(fontSize: 9, color: scheme.onSurfaceVariant),
            ),
          ),
          if (resultText.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              resultText,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _starRow(BuildContext context, MvpPlayer player) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showMvpBreakdownSheet(context, player),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
    );
  }

  bool get _finished => _match?.status == MatchStatus.completed;

  /// Awards are given once the match is over.
  MvpPlayer? get _playerOfMatch => _finished ? _mvp.playerOfMatch : null;

  List<MvpPlayer> get _starPerformers {
    final shown = {_playerOfMatch?.playerId};
    if (!_finished && _mvp.players.isNotEmpty) {
      // Already on the cards for best batter and best bowler.
      shown
        ..add(_mvp.players.reduce((a, b) => b.batting > a.batting ? b : a).playerId)
        ..add(_mvp.players.reduce((a, b) => b.bowling > a.bowling ? b : a).playerId);
    }
    return _mvp.players
        .where((player) => !shown.contains(player.playerId) && player.total > 0)
        .take(4)
        .toList();
  }

  Widget _heroes(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_mvp.players.isNotEmpty) {
      final potm = _playerOfMatch;
      final fighter = _finished ? _mvp.fighterOfMatch : null;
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
            teamName: _teamNameOf(potm.playerId),
            onTap: () => showMvpBreakdownSheet(
              context,
              potm,
              subtitle: 'Player of the Match',
            ),
          ),
        );
      }
      if (batting.isNotEmpty && batting.first.batting > 0) {
        cards.add(
          _MvpHeroCard(
            label: 'Best batter',
            player: batting.first,
            color: AppColors.amber,
            line: _playerLine(batting.first.playerId),
            teamName: _teamNameOf(batting.first.playerId),
            onTap: () => showMvpBreakdownSheet(
              context,
              batting.first,
              subtitle: 'Best batter',
            ),
          ),
        );
      }
      if (bowling.isNotEmpty && bowling.first.bowling > 0) {
        cards.add(
          _MvpHeroCard(
            label: 'Best bowler',
            player: bowling.first,
            color: AppColors.teal,
            line: _playerLine(bowling.first.playerId),
            teamName: _teamNameOf(bowling.first.playerId),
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
            teamName: _teamNameOf(fighter.playerId),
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
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 30),
      children: [
        for (var i = 0; i < _innings.length; i++) ...[
          _inningsCard(context, _innings[i], i),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _inningsCard(BuildContext context, _InningsView view, int index) {
    final scheme = Theme.of(context).colorScheme;
    final collapsed = _collapsed.contains(index);
    final batters =
        view.state.batters.values.where((batter) => batter.hasBatted).toList()
          ..sort((a, b) => a.battingOrder.compareTo(b.battingOrder));
    final bowlers = view.state.bowlers.values.toList();
    final state = view.state;

    Widget headerCell(String text, {int flex = 1}) => Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: flex <= 2 ? TextAlign.right : TextAlign.left,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    Widget valueCell(String text, {int flex = 1}) => Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: flex <= 2 ? TextAlign.right : TextAlign.left,
        maxLines: 1,
        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() {
              if (collapsed) {
                _collapsed.remove(index);
              } else {
                _collapsed.add(index);
              }
            }),
            child: Container(
              color: AppColors.neonSoft,
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      view.team?.name ?? 'Team',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${state.runs}/${state.wickets}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '(${state.oversText} Ov)',
                    style: TextStyle(
                      fontSize: 9.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Icon(
                    collapsed
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_up_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (!collapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      headerCell('Batters', flex: 5),
                      headerCell('R'),
                      headerCell('B'),
                      headerCell('4s'),
                      headerCell('6s'),
                      headerCell('SR'),
                      headerCell('Min'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final batter in batters)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${_name(batter.playerId)}${batter.isOut ? '' : '*'}',
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (!batter.isOut || batter.outBall != null)
                                  Text(
                                    batter.outBall == null
                                        ? 'not out'
                                        : howOut(batter.outBall!, _name),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          valueCell('${batter.runs}'),
                          valueCell('${batter.balls}'),
                          valueCell('${batter.fours}'),
                          valueCell('${batter.sixes}'),
                          valueCell(batter.strikeRate.toStringAsFixed(0)),
                          valueCell('—'),
                        ],
                      ),
                    ),
                  const SizedBox(height: 4),
                  Divider(height: 1, color: scheme.outlineVariant),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Text(
                            'Extras',
                            style: TextStyle(
                              fontSize: 10,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 6,
                          child: Text(
                            '${state.extrasTotal}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: scheme.outlineVariant),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Text(
                            'Total',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 6,
                          child: Text(
                            '${state.runs}/${state.wickets} (${state.oversText} Ov)'
                            '   RR ${state.runRate.toStringAsFixed(2)}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (bowlers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        headerCell('Bowlers', flex: 5),
                        headerCell('O'),
                        headerCell('M'),
                        headerCell('R'),
                        headerCell('W'),
                        headerCell('Eco', flex: 2),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final bowler in bowlers)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 5,
                              child: Text(
                                _name(bowler.playerId),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            valueCell('${bowler.oversText}'),
                            valueCell('${bowler.maidens}'),
                            valueCell('${bowler.runs}'),
                            valueCell('${bowler.wickets}'),
                            valueCell(bowler.economy.toStringAsFixed(2), flex: 2),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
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
                const SizedBox(height: 16),
                PartnershipSection(
                  partnerships: view.state.partnerships,
                  nameOf: _name,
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
    if (_innings.isEmpty) {
      return const EmptyState(
        icon: Icons.timeline_rounded,
        title: 'No overs yet',
        body: 'Over-by-over detail appears once scoring starts.',
      );
    }
    final index = _overInnings.clamp(0, _innings.length - 1);
    final groups = _overGroups(_innings[index]);
    if (_oversNewestFirst) {
      groups.sort((a, b) => b.number.compareTo(a.number));
    } else {
      groups.sort((a, b) => a.number.compareTo(b.number));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
      children: [
        Row(
          children: [
            _overChip(
              scheme,
              _innings[index].team?.shortName.isNotEmpty == true
                  ? _innings[index].team!.shortName
                  : (_innings[index].team?.name ?? 'Team'),
              selected: true,
              onTap: () {
                if (_innings.length < 2) return;
                setState(() => _overInnings = (index + 1) % _innings.length);
              },
            ),
            const SizedBox(width: 8),
            _overChip(
              scheme,
              _oversNewestFirst ? 'Latest first' : 'Oldest first',
              selected: false,
              onTap: () =>
                  setState(() => _oversNewestFirst = !_oversNewestFirst),
              trailing: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final group in groups) _overCard(context, group),
        if (groups.isEmpty)
          Text(
            'No overs recorded yet.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }

  Widget _overChip(
    ColorScheme scheme,
    String label, {
    required bool selected,
    required VoidCallback onTap,
    bool trailing = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.neonSoft
              : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.teal : scheme.onSurface,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _overCard(BuildContext context, _OverGroup group) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ov ${group.number}',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${group.score}/${group.wickets}',
                  style: TextStyle(fontSize: 9, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 6),
                  child: Text(
                    group.bowler.isEmpty
                        ? 'This over'
                        : '${group.bowler} to ${group.batters.join(', ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 8.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final ball in group.balls) _ballChip(scheme, ball),
                  ],
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          Container(
            width: 58,
            padding: const EdgeInsets.symmetric(vertical: 12),
            color: Colors.black.withValues(alpha: 0.18),
            child: Column(
              children: [
                Text(
                  '${group.runs}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'Runs',
                  style: TextStyle(fontSize: 8, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ballChip(ColorScheme scheme, _BallChip ball) {
    final (background, foreground) = switch (ball.kind) {
      _BallKind.six => (const Color(0xFF1DB37E), Colors.white),
      _BallKind.four => (const Color(0xFFC8A02A), Colors.white),
      _BallKind.wicket => (AppColors.red, Colors.white),
      _BallKind.dot => (scheme.surfaceContainerHigh, scheme.onSurfaceVariant),
      _ => (scheme.surfaceContainerHighest, scheme.onSurface),
    };
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        ball.label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: foreground,
        ),
      ),
    );
  }

  List<_OverGroup> _overGroups(_InningsView view) {
    final groups = <int, _OverGroup>{};
    var legal = 0;
    var runs = 0;
    var wickets = 0;
    for (final event in view.events) {
      if (event.display.isEmpty) continue;
      // Written down after the last ball of an over, it belongs to that over.
      final number =
          (event.isDelivery || legal == 0 ? legal : legal - 1) ~/ 6 + 1;
      final group = groups.putIfAbsent(number, () => _OverGroup(number));
      runs += event.totalRuns;
      if (event.countsAsWicket) wickets += 1;
      group.runs += event.totalRuns;
      group.wickets = wickets;
      group.score = runs;
      group.bowler = _name(event.bowlerId);
      group.batters.add(_name(event.batterId));
      group.balls.add(
        _BallChip(
          label: _ballChipLabel(event),
          kind: event.countsAsWicket
              ? _BallKind.wicket
              : event.isSix
              ? _BallKind.six
              : event.isFour
              ? _BallKind.four
              : event.runsBat == 0 && event.extraType == ExtraType.none
              ? _BallKind.dot
              : _BallKind.other,
        ),
      );
      if (event.isLegalDelivery) legal++;
    }
    return groups.values.toList();
  }

  String _ballChipLabel(BallEvent event) {
    if (event.countsAsWicket) return 'W';
    if (!event.isDelivery) return event.display;
    if (event.extraType == ExtraType.wide) return 'wd';
    if (event.extraType == ExtraType.noBall) return 'nb';
    if (event.extraType == ExtraType.bye) return 'b';
    if (event.extraType == ExtraType.legBye) return 'lb';
    if (event.runsBat == 0) return '\u2022';
    return '${event.runsBat}';
  }
}

class _MvpHeroCard extends StatelessWidget {
  const _MvpHeroCard({
    required this.label,
    required this.player,
    required this.color,
    required this.line,
    required this.teamName,
    required this.onTap,
  });

  final String label;
  final MvpPlayer player;
  final Color color;
  final String line;
  final String teamName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  height: 150,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        color.withValues(alpha: 0.35),
                        const Color(0xFF1B1F24),
                      ],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: CircleAvatar(
                    radius: 46,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    child: Text(
                      player.name.isEmpty
                          ? '?'
                          : player.name.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: const BorderRadius.only(
                        topRight: Radius.circular(10),
                        bottomRight: Radius.circular(10),
                      ),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.ios_share_rounded,
                      size: 15,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              player.name,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (teamName.isNotEmpty)
                              Text(
                                teamName,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 9.5,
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
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: color,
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
                    ],
                  ),
                  if (line.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      line,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 36,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: color.withValues(alpha: 0.6)),
                        foregroundColor: color,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: () {
                        ScaffoldMessenger.of(context)
                          ..clearSnackBars()
                          ..showSnackBar(
                            SnackBar(
                              content: Text('Congratulated ${player.name}'),
                            ),
                          );
                      },
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 15,
                      ),
                      label: const Text(
                        'Congratulate',
                        style: TextStyle(fontSize: 11),
                      ),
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

class _OverGroup {
  _OverGroup(this.number);
  final int number;
  int runs = 0;
  int wickets = 0;
  int score = 0;
  String bowler = '';

  /// Everyone who faced a ball of it, the first one first.
  final Set<String> batters = {};
  final List<_BallChip> balls = [];
}

enum _BallKind { six, four, wicket, dot, other }

class _BallChip {
  const _BallChip({required this.label, required this.kind});
  final String label;
  final _BallKind kind;
}

class _NotesGroup {
  const _NotesGroup({required this.title, required this.lines});
  final String title;
  final List<String> lines;
}
