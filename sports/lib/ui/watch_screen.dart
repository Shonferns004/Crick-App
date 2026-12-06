import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/follow_store.dart';
import '../data/models.dart';
import '../domain/highlights.dart';
import '../domain/live_score.dart';
import '../domain/scoring_engine.dart';
import '../state/app_state.dart';
import 'go_live_screen.dart';
import 'match_center_screen.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'stream_player_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key});

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  static const _engine = ScoringEngine();
  static const _highlightEngine = HighlightEngine();

  final _api = ApiClient();
  List<Match> _liveMatches = [];
  List<Match> _followedLive = [];
  Map<String, Map<String, LiveScore>> _followedScores = {};
  List<RemoteLive> _remote = [];
  List<_Moment> _moments = [];
  List<Team> _teams = [];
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
    final matches = await repo.getMatches();
    final teams = await repo.getTeams();
    final players = await repo.getPlayers();
    final names = {for (final p in players) p.id: p.name};
    final following = await FollowStore().ids();
    final followedTeamIds = <String>{
      for (final p in players)
        if (following.contains(p.id) && p.teamId != null) p.teamId!,
    };
    final remoteFuture = _api.live();

    final live = matches.where((m) => m.status == MatchStatus.live).toList();
    final followedLive = matches
        .where(
          (m) =>
              m.status == MatchStatus.live &&
              (followedTeamIds.contains(m.teamAId) ||
                  followedTeamIds.contains(m.teamBId)),
        )
        .toList();
    final reader = LiveScoreReader(repo);
    final followedScores = <String, Map<String, LiveScore>>{};
    for (final match in followedLive) {
      final innings = await reader.all(match);
      if (innings.isNotEmpty) {
        followedScores[match.id] = {
          for (final score in innings) score.battingTeamId: score,
        };
      }
    }
    final moments = <_Moment>[];
    for (final m
        in matches.where((m) => m.status == MatchStatus.completed).take(6)) {
      final innings = await repo.getInnings(m.id);
      for (final inn in innings) {
        final squad = await repo.getMatchPlayers(
          m.id,
          teamId: inn.battingTeamId,
        );
        final events = await repo.getEvents(inn.id);
        if (events.isEmpty || squad.isEmpty) continue;
        final state = _engine.compute(
          innings: inn,
          battingOrder: squad.map((e) => e.playerId).toList(),
          events: events,
          oversLimit: m.overs,
          target: inn.target,
        );
        final found = _highlightEngine.detect(
          events: events,
          state: state,
          nameOf: (id) => names[id] ?? 'Player',
        );
        for (final h in found.take(2)) {
          moments.add(_Moment(match: m, highlight: h));
        }
      }
    }
    moments.sort((a, b) {
      final byWeight = b.highlight.weight.compareTo(a.highlight.weight);
      if (byWeight != 0) return byWeight;
      return (b.match.completedAt ?? DateTime(0)).compareTo(
        a.match.completedAt ?? DateTime(0),
      );
    });

    if (!mounted) return;
    final followedIds = followedLive.map((match) => match.id).toSet();
    setState(() {
      _liveMatches = live
          .where((match) => !followedIds.contains(match.id))
          .toList();
      _followedLive = followedLive;
      _followedScores = followedScores;
      _moments = moments.take(10).toList();
      _teams = teams;
      _loading = false;
    });

    final remote = await remoteFuture;
    if (!mounted) return;
    setState(() => _remote = remote);
  }

  Team? _team(String id) {
    for (final t in _teams) {
      if (t.id == id) return t;
    }
    return null;
  }

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _watch(String title, {bool live = true}) {
    _open(StreamPlayerScreen(title: title, live: live));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Watch'),
        actions: [
          IconButton(
            tooltip: 'Go Live',
            onPressed: () => _open(const GoLiveScreen()),
            icon: const Icon(Icons.podcasts_rounded),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const WatchSkeleton()
          : RefreshIndicator(onRefresh: _load, child: _feed(context)),
    );
  }

  Widget _feed(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final liveCount = _liveMatches.length + _remote.length;
    final hasLive = liveCount > 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, AppLayout.navClearance),
      children: [
        if (hasLive) ...[
          StaggeredEntrance(
            index: 0,
            child: SectionHeader(
              title: 'Live streams',
              action: Pill(
                text: '$liveCount LIVE',
                color: AppColors.red,
                dot: true,
              ),
            ),
          ),
          StaggeredEntrance(
            index: 1,
            child: SizedBox(
              height: 180,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: liveCount,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  if (i < _liveMatches.length) {
                    final m = _liveMatches[i];
                    final a = _team(m.teamAId);
                    final b = _team(m.teamBId);
                    final title =
                        '${a?.name ?? 'Team A'} vs ${b?.name ?? 'Team B'}';
                    return StaggeredEntrance(
                      index: i,
                      child: SizedBox(
                        width: width - 76,
                        child: _LiveStreamCard(
                          title: title,
                          subtitle:
                              '${m.overs} overs · ${m.venue.isEmpty ? 'Local ground' : m.venue}',
                          onTap: () => _watch('Live · $title'),
                        ),
                      ),
                    );
                  }
                  final r = _remote[i - _liveMatches.length];
                  return StaggeredEntrance(
                    index: i,
                    child: SizedBox(
                      width: width - 76,
                      child: _LiveStreamCard(
                        title: '${r.teamA} vs ${r.teamB}',
                        subtitle: '${r.overs} overs · ${r.score}',
                        onTap: () => _watch('Live · ${r.teamA} vs ${r.teamB}'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
        ] else ...[
          StaggeredEntrance(
            index: 0,
            child: _NoLiveCard(onTap: () => _open(const GoLiveScreen())),
          ),
          const SizedBox(height: 16),
        ],
        if (_followedLive.isNotEmpty) ...[
          StaggeredEntrance(
            index: 1,
            child: SectionHeader(
              title: 'From people you follow',
              action: Pill(
                text: '${_followedLive.length} LIVE',
                color: AppColors.red,
                dot: true,
              ),
            ),
          ),
          StaggeredEntrance(
            index: 1,
            child: SizedBox(
              height: 176,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: _followedLive.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final match = _followedLive[i];
                  return SizedBox(
                    width: width - 76,
                    child: LiveMatchCard(
                      match: match,
                      teamA: _team(match.teamAId),
                      teamB: _team(match.teamBId),
                      scores: _followedScores[match.id],
                      onTap: () => _open(MatchCenterScreen(matchId: match.id)),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_moments.isNotEmpty) ...[
          const StaggeredEntrance(
            index: 2,
            child: SectionHeader(title: 'Highlights'),
          ),
          ..._moments.map(
            (m) => StaggeredEntrance(
              index: 3 + _moments.indexOf(m),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _HighlightVideoCard(
                  moment: m,
                  teamA: _team(m.match.teamAId),
                  teamB: _team(m.match.teamBId),
                  onTap: () => _watch(m.highlight.title, live: false),
                ),
              ),
            ),
          ),
        ] else
          StaggeredEntrance(
            index: 0,
            child: EmptyState(
              icon: Icons.video_library_outlined,
              title: 'No videos yet',
              body: 'Live streams and highlight clips will show up here.',
              action: FilledButton.icon(
                onPressed: () => _open(const GoLiveScreen()),
                icon: const Icon(Icons.podcasts_rounded),
                label: const Text('Go Live'),
              ),
            ),
          ),
      ],
    );
  }
}

class _Moment {
  const _Moment({required this.match, required this.highlight});

  final Match match;
  final MatchHighlight highlight;
}

class _LiveStreamCard extends StatelessWidget {
  const _LiveStreamCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Pill(text: 'LIVE', color: AppColors.red, dot: true),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'STREAM',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: scheme.onPrimary,
                      size: 30,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HighlightVideoCard extends StatelessWidget {
  const _HighlightVideoCard({
    required this.moment,
    required this.onTap,
    this.teamA,
    this.teamB,
  });

  final _Moment moment;
  final VoidCallback onTap;
  final Team? teamA;
  final Team? teamB;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = _color(moment.highlight.kind);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: scheme.surfaceContainerHigh),
                  Center(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.94),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: color,
                        size: 28,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _duration(moment.highlight.kind),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 12,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        moment.highlight.kind.name.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    moment.highlight.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    moment.highlight.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        '${teamA?.shortName ?? 'A'} vs ${teamB?.shortName ?? 'B'}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Ov ${moment.highlight.over}',
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _color(HighlightKind kind) => switch (kind) {
    HighlightKind.six => AppColors.red,
    HighlightKind.four => AppColors.teal,
    HighlightKind.wicket => AppColors.amber,
    HighlightKind.fifty || HighlightKind.hundred => AppColors.green,
    HighlightKind.collapse => AppColors.red,
    HighlightKind.surge => AppColors.amber,
  };

  String _duration(HighlightKind kind) => switch (kind) {
    HighlightKind.six => '0:18',
    HighlightKind.four => '0:14',
    HighlightKind.wicket => '0:22',
    HighlightKind.fifty || HighlightKind.hundred => '0:45',
    HighlightKind.collapse => '0:30',
    HighlightKind.surge => '0:26',
  };
}

class _NoLiveCard extends StatelessWidget {
  const _NoLiveCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.videocam_off_rounded,
              color: scheme.primary,
              size: 23,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'No live streams',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  'Start a stream or check back when a match goes live.',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onTap, child: const Text('Go Live')),
        ],
      ),
    );
  }
}
