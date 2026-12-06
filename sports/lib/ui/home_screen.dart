import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../data/models.dart';
import '../data/social_store.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'community_screen.dart';
import 'go_live_screen.dart';
import 'match_setup_screen.dart';
import 'matches_screen.dart';
import 'scorecard_screen.dart';
import 'scoring_screen.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'ticker_strip.dart';
import 'search_screen.dart';
import 'tournaments_screen.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _HomeCreateAction {
  startMatch,
  goLive,
  tournament,
  addTeam,
  looking,
  help,
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final _createAnchorKey = GlobalKey();
  late final AnimationController _pressController;
  late final Animation<double> _pressScale;
  bool _createMenuOpen = false;
  List<Match> _matches = [];
  List<Team> _teams = [];
  List<Player> _players = [];
  List<SocialPost> _feed = [];
  Map<String, Map<String, LiveScore>> _scores = {};
  bool _loading = true;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _pressScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1,
          end: 0.8,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0.8,
          end: 1,
        ).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 65,
      ),
    ]).animate(_pressController);
  }

  @override
  void dispose() {
    _pressController.dispose();
    super.dispose();
  }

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
    final results = await Future.wait([
      repo.getMatches(),
      repo.getTeams(),
      repo.getPlayers(),
    ]);
    final matches = results[0] as List<Match>;
    final feed = await SocialStore().posts();
    final reader = LiveScoreReader(repo);
    final scores = <String, Map<String, LiveScore>>{};
    final toScore = [
      ...matches.where((m) => m.status == MatchStatus.live),
      ...matches.where((m) => m.status == MatchStatus.completed).take(6),
    ];
    for (final m in toScore) {
      final innings = await reader.all(m);
      if (innings.isNotEmpty) {
        scores[m.id] = {for (final s in innings) s.battingTeamId: s};
      }
    }
    if (!mounted) return;
    setState(() {
      _matches = matches;
      _teams = results[1] as List<Team>;
      _players = results[2] as List<Player>;
      _feed = feed.take(2).toList();
      _scores = scores;
      _loading = false;
    });
  }

  Team? _team(String? id) {
    if (id == null) return null;
    for (final t in _teams) {
      if (t.id == id) return t;
    }
    return null;
  }

  int _squadCount(Team team) =>
      _players.where((p) => p.teamId == team.id).length;

  Future<void> _open(Widget page, {bool fromBottom = false}) async {
    await Navigator.of(context).push(
      fromBottom
          ? _bottomUpRoute(page)
          : MaterialPageRoute(builder: (_) => page),
    );
    if (mounted) _load();
  }

  Route<T> _bottomUpRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 340),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: const _MenuSpringCurve(),
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  Future<void> _openProfileSheet() async {
    final state = AppScope.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82,
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SingleChildScrollView(
            child: _ProfileSheet(
              state: state,
              matchCount: _matches.length,
              teamCount: _teams.length,
              playerCount: _players.length,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showNotifications() async {
    final live = _matches.where((m) => m.status == MatchStatus.live).toList();
    final recent = _matches
        .where((m) => m.status == MatchStatus.completed)
        .take(3)
        .toList();
    final tiles = <Widget>[];
    for (final m in live) {
      final nameA = _team(m.teamAId)?.name ?? 'Team A';
      final nameB = _team(m.teamBId)?.name ?? 'Team B';
      final innings = _scores[m.id]?.values.toList() ?? const <LiveScore>[];
      final current = innings.isEmpty ? null : innings.last;
      tiles.add(
        _NotificationTile(
          icon: Icons.sensors_rounded,
          color: AppColors.red,
          title: '$nameA vs $nameB',
          body: current == null
              ? 'Match in progress — tap to continue scoring'
              : '${current.text} (${current.overs} ov) · tap to continue',
          live: true,
          onTap: () {
            Navigator.of(context).pop();
            _open(ScoringScreen(matchId: m.id));
          },
        ),
      );
    }
    for (final m in recent) {
      final nameA = _team(m.teamAId)?.name ?? 'Team A';
      final nameB = _team(m.teamBId)?.name ?? 'Team B';
      tiles.add(
        _NotificationTile(
          icon: Icons.emoji_events_rounded,
          color: AppColors.green,
          title: '$nameA vs $nameB',
          body: m.resultText.isEmpty
              ? 'Match completed — scorecard ready'
              : m.resultText,
          onTap: () {
            Navigator.of(context).pop();
            _open(ScorecardScreen(matchId: m.id));
          },
        ),
      );
    }
    if (_feed.isNotEmpty) {
      tiles.add(
        _NotificationTile(
          icon: Icons.forum_rounded,
          color: AppColors.teal,
          title: 'New in your community',
          body:
              '${_feed.length} new post${_feed.length == 1 ? '' : 's'} from your circle',
          onTap: () {
            Navigator.of(context).pop();
            _open(const CommunityScreen());
          },
        ),
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Notifications',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    if (tiles.isNotEmpty)
                      Pill(text: '${tiles.length} NEW', color: AppColors.red),
                  ],
                ),
                const SizedBox(height: 12),
                if (tiles.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 34),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.notifications_none_rounded,
                            size: 34,
                            color: Theme.of(sheetContext)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'All caught up',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Match updates and community activity will show up here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(sheetContext)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ...tiles,
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _handleCreateTap() {
    if (_createMenuOpen || _pressController.isAnimating) return;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    // Start the push-in and the dropdown together. The button stays visible,
    // so the press effect is still seen while the menu springs open.
    if (!reduceMotion) _pressController.forward(from: 0);
    _showCreateMenu();
  }

  Future<void> _showCreateMenu() async {
    if (_createMenuOpen) return;
    final anchorContext = _createAnchorKey.currentContext;
    if (anchorContext == null) return;
    final anchor = anchorContext.findRenderObject();
    final overlay = Overlay.of(context).context.findRenderObject();
    if (anchor is! RenderBox || overlay is! RenderBox) return;

    const menuWidth = 160.0;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final topLeft = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final maxLeft = (overlay.size.width - menuWidth - 8).clamp(
      8.0,
      double.infinity,
    );
    // Fit the menu to the top-right corner, under the plus icon.
    final left = (overlay.size.width - menuWidth - 8)
        .clamp(8.0, maxLeft)
        .toDouble();
    const gap = 2.0;
    final top = topLeft.dy + anchor.size.height + gap;
    // Grow downwards from the top edge instead of sideways from the right.
    const menuOrigin = Offset(menuWidth / 2, 0);

    setState(() => _createMenuOpen = true);
    _HomeCreateAction? action;
    try {
      action = await showGeneralDialog<_HomeCreateAction>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Create menu',
        barrierColor: Colors.transparent,
        transitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 300),
        pageBuilder: (dialogContext, animation, secondaryAnimation) {
          return _CreateMenuCard(
            animation: animation,
            onSelected: (value) {
              if (mounted) setState(() => _createMenuOpen = false);
              Navigator.of(dialogContext).pop(value);
            },
          );
        },
        transitionBuilder:
            (dialogContext, animation, secondaryAnimation, child) {
              final spring = CurvedAnimation(
                parent: animation,
                curve: const _MenuSpringCurve(),
                reverseCurve: Curves.easeInCubic,
              );
              return Stack(
                children: [
                  Positioned(
                    left: left,
                    top: top,
                    width: menuWidth,
                    child: AnimatedBuilder(
                      animation: spring,
                      child: child,
                      builder: (context, menuChild) {
                        final value = spring.value;
                        final progress = value.clamp(0.0, 1.0);
                        final scale = 0.06 + 0.94 * value;
                        final blur = (1 - progress) * 2.4;
                        final offsetY = (1 - progress) * -18;
                        Widget content = Opacity(
                          opacity: progress,
                          child: Transform.translate(
                            offset: Offset(0, offsetY),
                            child: Transform.scale(
                              scale: scale,
                              origin: menuOrigin,
                              child: menuChild,
                            ),
                          ),
                        );
                        if (blur > 0.05) {
                          content = ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: blur,
                              sigmaY: blur,
                            ),
                            child: content,
                          );
                        }
                        return content;
                      },
                    ),
                  ),
                ],
              );
            },
      );
    } finally {
      if (mounted && _createMenuOpen) {
        setState(() => _createMenuOpen = false);
      }
    }
    if (!mounted || action == null) return;

    switch (action) {
      case _HomeCreateAction.startMatch:
        _open(const MatchSetupScreen(), fromBottom: true);
      case _HomeCreateAction.goLive:
        _open(const GoLiveScreen(), fromBottom: true);
      case _HomeCreateAction.tournament:
        _open(const TournamentsScreen(), fromBottom: true);
      case _HomeCreateAction.addTeam:
        _open(const TeamsScreen(), fromBottom: true);
      case _HomeCreateAction.looking:
        _open(const CommunityScreen(initialTab: 1), fromBottom: true);
      case _HomeCreateAction.help:
        _showHelp();
    }
  }

  Future<void> _showHelp() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        void go(Widget page) {
          Navigator.of(sheetContext).pop();
          _open(page, fromBottom: true);
        }

        Future<void> copySupportEmail() async {
          await Clipboard.setData(
            const ClipboardData(text: 'support@crikapp.app'),
          );
          if (!mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Support email copied')));
        }

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82,
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: Container(
              color: scheme.surfaceContainer,
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                        child: const Text(
                          'Get help',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Text(
                          'Quick answers, or reach the CrikApp team.',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      _CreateListTile(
                        icon: Icons.sports_cricket_rounded,
                        color: AppColors.red,
                        title: 'Scoring a match',
                        subtitle: 'Set up teams, toss and score ball by ball',
                        onTap: () => go(const MatchSetupScreen()),
                      ),
                      _CreateListTile(
                        icon: Icons.podcasts_rounded,
                        color: AppColors.amber,
                        title: 'Go live / OBS',
                        subtitle: 'Stream from the camera or a browser source',
                        onTap: () => go(const GoLiveScreen()),
                      ),
                      _CreateListTile(
                        icon: Icons.groups_rounded,
                        color: AppColors.teal,
                        title: 'Teams & squads',
                        subtitle: 'Add players and manage roles',
                        onTap: () => go(const TeamsScreen()),
                      ),
                      _CreateListTile(
                        icon: Icons.emoji_events_rounded,
                        color: const Color(0xFF7B61FF),
                        title: 'Tournaments & series',
                        subtitle: 'Leagues, fixtures and points tables',
                        onTap: () => go(const TournamentsScreen()),
                      ),
                      _CreateListTile(
                        icon: Icons.person_search_rounded,
                        color: AppColors.amber,
                        title: 'Community & looking for',
                        subtitle: 'Find players, umpires or a ground',
                        onTap: () => go(const CommunityScreen(initialTab: 1)),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(
                              alpha: 0.45,
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.support_agent_rounded,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Still stuck?',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'support@crikapp.app',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: copySupportEmail,
                                child: const Text('Copy'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Match? get _featuredMatch {
    for (final m in _matches) {
      if (m.status == MatchStatus.live) return m;
    }
    for (final m in _matches) {
      if (m.status == MatchStatus.setup) return m;
    }
    return _matches.isEmpty ? null : _matches.first;
  }

  String _dateLabel(DateTime? date) {
    if (date == null) return '';
    final local = date.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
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
    return '${local.day} ${months[local.month - 1]}';
  }

  (String, Color) _matchStatus(Match match) => switch (match.status) {
    MatchStatus.live => ('Live', AppColors.red),
    MatchStatus.completed => ('Result', AppColors.green),
    MatchStatus.setup => ('Scheduled', AppColors.amber),
    MatchStatus.abandoned => ('Abandoned', AppColors.grey),
  };

  String _tossLine(Match match) {
    if (match.resultText.isNotEmpty) return match.resultText;
    final toss = _team(match.tossWinnerId)?.name ?? 'Toss winner';
    final decision = match.tossDecision == TossDecision.bat ? 'bat' : 'bowl';
    return '$toss won the toss and elected to $decision.';
  }

  Widget _searchBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = scheme.surfaceContainer;
    final foreground = scheme.onSurfaceVariant;
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => _open(const SearchScreen()),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24)),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 20, color: foreground),
              const SizedBox(width: 10),
              Text(
                'Search',
                style: TextStyle(fontSize: 13.5, color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topCardSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final featured = _featuredMatch;
    final live = _matches
        .where((m) => m.status == MatchStatus.live && m.id != featured?.id)
        .toList();
    final hasLive = _matches.any((m) => m.status == MatchStatus.live);
    final specs = <_TopCardSpec>[
      _TopCardSpec(
        child: featured == null
            ? _followPromptCard(context)
            : featured.status == MatchStatus.live
            ? Align(
                alignment: Alignment.center,
                child: SizedBox(
                  width: double.infinity,
                  height: 176,
                  child: LiveMatchCard(
                    match: featured,
                    teamA: _team(featured.teamAId),
                    teamB: _team(featured.teamBId),
                    scores: _scores[featured.id],
                    onTap: () => _open(ScoringScreen(matchId: featured.id)),
                  ),
                ),
              )
            : _contactMatchCard(context, featured),
        widthFactor: 0.86,
        minWidth: 260,
        maxWidth: 340,
      ),
      for (final m in live)
        _TopCardSpec(
          child: Align(
            alignment: Alignment.center,
            child: SizedBox(
              width: double.infinity,
              height: 176,
              child: LiveMatchCard(
                match: m,
                teamA: _team(m.teamAId),
                teamB: _team(m.teamBId),
                scores: _scores[m.id],
                onTap: () => _open(ScoringScreen(matchId: m.id)),
              ),
            ),
          ),
          widthFactor: 0.78,
          minWidth: 240,
          maxWidth: 320,
        ),
      _TopCardSpec(
        child: Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: double.infinity,
            height: 150,
            child: _startScoringCard(context),
          ),
        ),
        widthFactor: 0.70,
        minWidth: 210,
        maxWidth: 270,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _open(const MatchesScreen()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Text(
                  hasLive ? 'Live now' : 'Matches of your contacts',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (hasLive) ...[
                  const SizedBox(width: 7),
                  const Pill(text: 'LIVE', color: AppColors.red, dot: true),
                ],
                const SizedBox(width: 3),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 9),
        LayoutBuilder(
          builder: (context, constraints) {
            final viewport = constraints.maxWidth;
            final children = <Widget>[];
            for (var i = 0; i < specs.length; i++) {
              final spec = specs[i];
              final width = (viewport * spec.widthFactor)
                  .clamp(spec.minWidth, spec.maxWidth)
                  .toDouble();
              children.add(SizedBox(width: width, child: spec.child));
              if (i < specs.length - 1) {
                children.add(const SizedBox(width: 10));
              }
            }

            return SizedBox(
              height: 176,
              child: ListView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                children: children,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _followPromptCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = AppScope.of(context);
    final initial = state.userName.isEmpty
        ? '?'
        : state.userName.substring(0, 1).toUpperCase();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 52,
                height: 52,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: scheme.primaryContainer,
                      child: Text(
                        initial,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: AppColors.teal,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Your cricket circle',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Follow players to see their matches here',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            'Follow your favourite cricketers to see their updates here.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: () => _open(const CommunityScreen(initialTab: 1)),
            icon: const Icon(Icons.people_alt_rounded, size: 18),
            label: const Text('Find cricketers'),
          ),
        ],
      ),
    );
  }

  Widget _contactMatchCard(BuildContext context, Match match) {
    final scheme = Theme.of(context).colorScheme;
    final background = scheme.surfaceContainer;
    final foreground = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final teamA = _team(match.teamAId);
    final teamB = _team(match.teamBId);
    final scores = _scores[match.id];
    final (status, statusColor) = _matchStatus(match);
    final meta =
        '${_dateLabel(match.createdAt)}  |  ${match.overs} Ov.'
        '${match.venue.isEmpty ? '' : '  |  ${match.venue}'}';
    final top =
        '${match.venue.isEmpty ? 'Local ground' : match.venue}  ·  '
        '${teamA?.shortName ?? 'A'} vs ${teamB?.shortName ?? 'B'}';

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    top,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: muted),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.people_alt_outlined, size: 15, color: muted),
              ],
            ),
          ),
          _contactDivider(scheme),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Individual Match',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: foreground,
                        ),
                      ),
                    ),
                    _statusPill(status, statusColor),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: muted),
                ),
              ],
            ),
          ),
          _contactDivider(scheme),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
            child: Column(
              children: [
                _contactTeamRow(teamA, scores?[match.teamAId], foreground),
                const SizedBox(height: 6),
                _contactTeamRow(teamB, scores?[match.teamBId], foreground),
              ],
            ),
          ),
          const Spacer(),
          _contactDivider(scheme),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _tossLine(match),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: muted),
              ),
            ),
          ),
          _contactDivider(scheme),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 5, 14, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _contactAction(
                  'Insights',
                  scheme,
                  () => _open(ScorecardScreen(matchId: match.id)),
                ),
                const SizedBox(width: 8),
                _contactAction('Squads', scheme, () => _showSquads(match)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _contactDivider(ColorScheme scheme) =>
      Divider(height: 1, color: scheme.outlineVariant);

  Widget _statusPill(String label, Color color) {
    final onColor = color.computeLuminance() > 0.55
        ? Colors.black
        : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: onColor,
        ),
      ),
    );
  }

  Widget _contactTeamRow(Team? team, LiveScore? score, Color foreground) {
    return Row(
      children: [
        Expanded(
          child: Text(
            team?.name ?? 'Team',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ),
        if (score != null)
          Text(
            '${score.text} (${score.overs} Ov)',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: foreground,
            ),
          ),
      ],
    );
  }

  Widget _contactAction(String label, ColorScheme scheme, VoidCallback onTap) {
    return Material(
      color: scheme.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: scheme.primary,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSquads(Match match) async {
    final teamA = _team(match.teamAId);
    final teamB = _team(match.teamBId);
    final aPlayers = teamA == null
        ? <Player>[]
        : _players.where((p) => p.teamId == teamA.id).toList();
    final bPlayers = teamB == null
        ? <Player>[]
        : _players.where((p) => p.teamId == teamB.id).toList();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
            children: [
              const Text(
                'Squads',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              _squadSection(teamA, aPlayers),
              const SizedBox(height: 18),
              _squadSection(teamB, bPlayers),
            ],
          ),
        ),
      ),
    );
  }

  Widget _squadSection(Team? team, List<Player> players) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (team != null) TeamBadge(team: team, size: 28),
            const SizedBox(width: 8),
            Text(
              team?.name ?? 'Team',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (players.isEmpty)
          Text(
            'No players added yet.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          )
        else
          ...players.map(
            (p) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      p.name.isEmpty
                          ? '?'
                          : p.name.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    p.role.label,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = _matches.where((m) => m.status == MatchStatus.live).toList();
    final recent = _matches
        .where((m) => m.status == MatchStatus.completed)
        .take(3)
        .toList();
    final teams = _teams.take(5).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            StaggeredEntrance(
              index: 0,
              child: _header(
                context,
                state,
                live.isNotEmpty || _feed.isNotEmpty,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  StaggeredEntrance(index: 1, child: const TickerStrip()),
                  StaggeredEntrance(index: 2, child: _searchBar(context)),
                  const SizedBox(height: 10),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.only(
                    bottom: AppLayout.navClearance,
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _loading
                          ? const HomeSkeleton()
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                StaggeredEntrance(
                                  index: 3,
                                  child: _topCardSection(context),
                                ),
                                const SizedBox(height: 12),
                                StaggeredEntrance(
                                  index: 4,
                                  child: _teamsSection(context, teams),
                                ),
                                if (recent.isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  StaggeredEntrance(
                                    index: 5,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SectionHeader(
                                          title: 'Recent results',
                                          action: TextButton(
                                            onPressed: () =>
                                                _open(const MatchesScreen()),
                                            child: const Text('See all'),
                                          ),
                                        ),
                                        _recentResultsRow(context, recent),
                                      ],
                                    ),
                                  ),
                                ],
                                if (_feed.isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  StaggeredEntrance(
                                    index: 6,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SectionHeader(
                                          title: 'From the community',
                                          action: TextButton(
                                            onPressed: () =>
                                                _open(const CommunityScreen()),
                                            child: const Text('Open'),
                                          ),
                                        ),
                                        ..._feed.map(
                                          (p) => _communityCard(context, p),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (!_loading && _matches.isEmpty) ...[
                                  const SizedBox(height: 18),
                                  StaggeredEntrance(
                                    index: 5,
                                    child: EmptyState(
                                      icon: Icons.sports_cricket_outlined,
                                      title: 'No matches yet',
                                      body: 'Create two teams, add your squad, and score your first game. Everything stays on this phone.',
                                      action: FilledButton.icon(
                                        onPressed: () =>
                                            _open(const TeamsScreen()),
                                        icon: const Icon(Icons.add_rounded),
                                        label: const Text('Create a team'),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AppState state, bool hasUpdates) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
      child: Row(
        children: [
          Material(
            color: Colors.transparent,
            child: Tooltip(
              message: 'Profile',
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: _openProfileSheet,
                child: CircleAvatar(
                  radius: 21,
                  backgroundColor: scheme.primaryContainer,
                  child: Text(
                    state.userName.isEmpty
                        ? '?'
                        : state.userName.substring(0, 1).toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          _headerAction(
            context,
            icon: Icons.notifications_none_rounded,
            label: 'Notifications',
            onTap: _showNotifications,
            badge: hasUpdates,
          ),
          const SizedBox(width: 8),
          ScaleTransition(
            scale: _pressScale,
            child: _headerAction(
              context,
              key: _createAnchorKey,
              icon: Icons.add_rounded,
              label: 'Create',
              onTap: _handleCreateTap,
              filled: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerAction(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool filled = false,
    bool badge = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final background = filled ? scheme.primary : scheme.surfaceContainerLow;
    final onBackground = filled
        ? (background.computeLuminance() > 0.55 ? Colors.black : Colors.white)
        : scheme.onSurface;
    final dotColor = filled ? onBackground : scheme.primary;
    return Material(
      key: key,
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide.none,
      ),
      child: Tooltip(
        message: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 21, color: onBackground),
                if (badge)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _startScoringCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final needsTeams = _teams.length < 2;
    final onCard = scheme.onPrimary;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            bottom: -22,
            child: Icon(
              Icons.sports_cricket_rounded,
              size: 104,
              color: onCard.withValues(alpha: 0.08),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => _open(
                needsTeams ? const TeamsScreen() : const MatchSetupScreen(),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: onCard.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            needsTeams
                                ? Icons.groups_rounded
                                : Icons.play_arrow_rounded,
                            color: onCard,
                            size: 22,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: onCard.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            needsTeams ? 'GET STARTED' : 'OFFLINE READY',
                            style: TextStyle(
                              color: onCard,
                              fontSize: 8,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      needsTeams ? 'Set up your teams' : 'Start a match',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onCard,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      needsTeams
                          ? 'Add two squads to begin'
                          : 'Ball by ball · works offline',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onCard.withValues(alpha: 0.75),
                        fontSize: 10.5,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: onCard,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            needsTeams
                                ? Icons.groups_rounded
                                : Icons.play_arrow_rounded,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            needsTeams ? 'Create team' : 'Start scoring',
                            style: TextStyle(
                              color: scheme.primary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _teamsSection(BuildContext context, List<Team> teams) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'My teams',
          action: TextButton(
            onPressed: () => _open(const TeamsScreen()),
            child: const Text('See all'),
          ),
        ),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            itemCount: teams.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              if (i == teams.length) {
                return _AddTeamCard(onTap: () => _open(const TeamsScreen()));
              }
              final team = teams[i];
              return _TeamCard(
                team: team,
                players: _squadCount(team),
                onTap: () => _open(TeamDetailScreen(team: team)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _recentResultsRow(BuildContext context, List<Match> recent) {
    return SizedBox(
      height: 164,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cardWidth = constraints.maxWidth - 28;
          return ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: recent.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final m = recent[i];
              final date = _dateLabel(m.createdAt);
              final meta = [
                if (date.isNotEmpty) date,
                '${m.overs} Ov',
              ].join(' · ');
              return SizedBox(
                width: cardWidth,
                child: _RecentResultCard(
                  match: m,
                  teamA: _team(m.teamAId),
                  teamB: _team(m.teamBId),
                  scores: _scores[m.id],
                  meta: meta,
                  onTap: () => _open(ScorecardScreen(matchId: m.id)),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _communityCard(BuildContext context, SocialPost p) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      p.author.isEmpty
                          ? '?'
                          : p.author.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    p.author,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const Spacer(),
                  if (p.tag != null)
                    Pill(
                      text: p.tag!.name.toUpperCase(),
                      color: AppColors.teal,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                p.title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                p.body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentResultCard extends StatelessWidget {
  const _RecentResultCard({
    required this.match,
    required this.teamA,
    required this.teamB,
    required this.scores,
    required this.meta,
    required this.onTap,
  });

  final Match match;
  final Team? teamA;
  final Team? teamB;
  final Map<String, LiveScore>? scores;
  final String meta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Pill(text: 'RESULT', color: AppColors.teal),
                  const Spacer(),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _teamRow(context, teamA),
              const SizedBox(height: 8),
              _teamRow(context, teamB),
              const Spacer(),
              if (match.resultText.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.emoji_events_rounded,
                        size: 12,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          match.resultText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Text(
                    'View scorecard',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _teamRow(BuildContext context, Team? team) {
    final score = team == null ? null : scores?[team.id];
    return Row(
      children: [
        if (team != null) TeamBadge(team: team, size: 26),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            team?.name ?? 'Team',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
        ),
        if (score != null)
          Text(
            score.text,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
          ),
      ],
    );
  }
}

class _TopCardSpec {
  const _TopCardSpec({
    required this.child,
    required this.widthFactor,
    required this.minWidth,
    required this.maxWidth,
  });

  final Widget child;
  final double widthFactor;
  final double minWidth;
  final double maxWidth;
}

/* ------------------------------------------------------------------ sidebar */

class _ProfileSheet extends StatelessWidget {
  const _ProfileSheet({
    required this.state,
    required this.matchCount,
    required this.teamCount,
    required this.playerCount,
  });

  final AppState state;
  final int matchCount;
  final int teamCount;
  final int playerCount;

  Future<void> _editName(BuildContext context) async {
    final controller = TextEditingController(text: state.userName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Display name'),
          onSubmitted: (v) => Navigator.pop(dialogContext, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await state.setUserName(name.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        return Container(
          color: scheme.surfaceContainer,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _header(context, scheme),
                _section(
                  context,
                  scheme,
                  icon: Icons.person_rounded,
                  title: 'Profile',
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Display name',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        state.userName,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      onTap: () => _editName(context),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: state.isPro,
                      onChanged: (v) => state.setPro(v),
                      activeColor: scheme.primary,
                      activeTrackColor: scheme.primary.withValues(alpha: 0.4),
                      title: const Text(
                        'Pro mode',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        state.isPro
                            ? 'Streaming and highlights unlocked'
                            : 'Unlock streaming and highlights',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                _section(
                  context,
                  scheme,
                  icon: Icons.logout_rounded,
                  title: 'Account',
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.logout_rounded,
                        color: AppColors.red,
                      ),
                      title: const Text(
                        'Sign out',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.red,
                        ),
                      ),
                      subtitle: Text(
                        state.session?.email ?? '',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      onTap: () async {
                        Navigator.of(context).pop();
                        await state.signOut();
                      },
                    ),
                  ],
                ),
                _section(
                  context,
                  scheme,
                  icon: Icons.cloud_outlined,
                  title: 'Backend',
                  children: const [_BackendStatus()],
                ),
                _section(
                  context,
                  scheme,
                  icon: Icons.storage_rounded,
                  title: 'Data',
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.phone_android,
                        color: scheme.onSurfaceVariant,
                      ),
                      title: const Text(
                        'Local-first, synced',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Matches, teams and balls are saved in a local database, so scoring works with no signal. When online, every ball also syncs to your server for the live score and OBS overlay.',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.info_outline,
                        color: scheme.onSurfaceVariant,
                      ),
                      title: const Text(
                        'Version',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        '1.0.0 (local build)',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, ColorScheme scheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: scheme.primary.withValues(alpha: 0.12),
                child: Text(
                  state.userName.isEmpty
                      ? '?'
                      : state.userName.substring(0, 1).toUpperCase(),
                  style: TextStyle(
                    color: scheme.primary,
                    fontSize: 18,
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
                      state.userName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        state.isPro ? 'PRO MEMBER' : 'FREE PLAYER',
                        style: TextStyle(
                          color: scheme.primary,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: _ProfileStat(
                    value: '$matchCount',
                    label: 'Matches',
                    color: scheme.onSurface,
                  ),
                ),
                Expanded(
                  child: _ProfileStat(
                    value: '$teamCount',
                    label: 'Teams',
                    color: scheme.onSurface,
                  ),
                ),
                Expanded(
                  child: _ProfileStat(
                    value: '$playerCount',
                    label: 'Players',
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context,
    ColorScheme scheme, {
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      shape: const Border(),
      collapsedShape: const Border(),
      backgroundColor: Colors.transparent,
      collapsedBackgroundColor: Colors.transparent,
      iconColor: scheme.onSurfaceVariant,
      collapsedIconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      collapsedTextColor: scheme.onSurface,
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 18, color: scheme.primary),
      ),
      title: Text(
        title,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
      children: children,
    );
  }
}

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({
    required this.value,
    required this.label,
    required this.color,
  });

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 17,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          label,
          style: TextStyle(
            color: color.withValues(alpha: 0.7),
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _BackendStatus extends StatefulWidget {
  const _BackendStatus();

  @override
  State<_BackendStatus> createState() => _BackendStatusState();
}

class _BackendStatusState extends State<_BackendStatus> {
  final _client = ApiClient();
  String? _base;
  String? _error;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final error = await _client.test();
    final base = await _client.baseUrl();
    if (!mounted) return;
    setState(() {
      _error = error;
      _base = base;
      _checking = false;
    });
    AppScope.of(context).bumpBackend();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final online = _error == null && _base != null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
        color: online ? AppColors.green : scheme.onSurfaceVariant,
      ),
      title: Text(
        _checking
            ? 'Checking server…'
            : (online ? 'Server connected' : 'Server offline'),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        _checking
            ? 'Live scores load automatically.'
            : (online
                  ? 'Built in: $_base'
                  : 'Using offline mode. Tap refresh to retry.'),
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      trailing: IconButton(
        tooltip: 'Check again',
        onPressed: _checking ? null : _check,
        icon: const Icon(Icons.refresh_rounded),
      ),
    );
  }
}

class _TeamCard extends StatelessWidget {
  const _TeamCard({
    required this.team,
    required this.players,
    required this.onTap,
  });

  final Team team;
  final int players;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 158,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    TeamBadge(team: team, size: 36),
                    const Spacer(),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  team.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$players players',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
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

class _AddTeamCard extends StatelessWidget {
  const _AddTeamCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 132,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: scheme.surfaceContainer,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.add_rounded, color: scheme.primary),
                ),
                const SizedBox(height: 8),
                Text(
                  'Add team',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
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

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    required this.onTap,
    this.live = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final VoidCallback onTap;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (live)
                        const Pill(
                          text: 'LIVE',
                          color: AppColors.red,
                          dot: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    body,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.3,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuSpringCurve extends Curve {
  const _MenuSpringCurve();

  @override
  double transformInternal(double t) {
    // Framer-style spring: stiffness 420, damping 26, mass 0.7.
    const stiffness = 420.0;
    const damping = 26.0;
    const mass = 0.7;
    final w0 = math.sqrt(stiffness / mass);
    final zeta = damping / (2 * math.sqrt(stiffness * mass));
    final wd = w0 * math.sqrt(1 - zeta * zeta);
    final time = t * 0.34;
    return 1 -
        math.exp(-zeta * w0 * time) *
            (math.cos(wd * time) + (zeta * w0 / wd) * math.sin(wd * time));
  }
}

class _CreateMenuCard extends StatelessWidget {
  const _CreateMenuCard({required this.animation, required this.onSelected});

  final Animation<double> animation;
  final ValueChanged<_HomeCreateAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const items = <(String, _HomeCreateAction)>[
      ('Start a match', _HomeCreateAction.startMatch),
      ('Go live', _HomeCreateAction.goLive),
      ('Add a tournament / series', _HomeCreateAction.tournament),
      ('Add team', _HomeCreateAction.addTeam),
      ('Looking for', _HomeCreateAction.looking),
      ('Get help', _HomeCreateAction.help),
    ];
    return Material(
      color: const Color(0xFF181A1E),
      elevation: 14,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < items.length; i++)
              _animatedRow(items[i].$1, items[i].$2, scheme, i),
          ],
        ),
      ),
    );
  }

  Widget _animatedRow(
    String label,
    _HomeCreateAction action,
    ColorScheme scheme,
    int index,
  ) {
    final start = (0.04 + index * 0.045).clamp(0.0, 0.55).toDouble();
    final end = (start + 0.42).clamp(0.0, 1.0).toDouble();
    final curve = Interval(start, end, curve: Curves.easeOutCubic);
    final opacity = animation.drive(CurveTween(curve: curve));
    final scale = animation.drive(
      Tween<double>(begin: 0.94, end: 1).chain(CurveTween(curve: curve)),
    );
    return FadeTransition(
      opacity: opacity,
      child: ScaleTransition(
        scale: scale,
        alignment: Alignment.centerLeft,
        child: _row(label, action, scheme),
      ),
    );
  }

  Widget _row(String label, _HomeCreateAction action, ColorScheme scheme) {
    return InkWell(
      onTap: () => onSelected(action),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.2,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CreateListTile extends StatelessWidget {
  const _CreateListTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
