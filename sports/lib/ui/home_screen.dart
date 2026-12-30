import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../data/models.dart';
import '../data/scoring_lock.dart';
import '../data/social_store.dart';
import '../data/team_access.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import '../state/unread.dart';
import 'community_screen.dart';
import 'discover_screen.dart';
import 'go_live_chooser.dart';
import 'profile_screen.dart';
import 'match_center_screen.dart';
import 'match_page.dart';
import 'match_setup_screen.dart';
import 'matches_screen.dart';
import 'messages_screen.dart';
import 'notifications_screen.dart';
import 'recent_results_row.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'search_screen.dart';
import 'tournaments_screen.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _HomeCreateAction { startMatch, tournament, addTeam, goLive, postUpdate }

const _createMenuItems = <(String, _HomeCreateAction, IconData, Color)>[
  (
    'Start a Match',
    _HomeCreateAction.startMatch,
    Icons.sports_cricket_rounded,
    AppColors.limeVolt,
  ),
  (
    'Create Tournament',
    _HomeCreateAction.tournament,
    Icons.emoji_events_rounded,
    AppColors.textPrimary,
  ),
  (
    'Add a Team',
    _HomeCreateAction.addTeam,
    Icons.groups_rounded,
    AppColors.textPrimary,
  ),
  (
    'Go Live',
    _HomeCreateAction.goLive,
    Icons.videocam_rounded,
    AppColors.liveRed,
  ),
  (
    'Post Update',
    _HomeCreateAction.postUpdate,
    Icons.edit_square,
    AppColors.textPrimary,
  ),
];

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final _createAnchorKey = GlobalKey();
  late final AnimationController _pressController;
  late final Animation<double> _pressScale;
  bool _createMenuOpen = false;
  List<Match> _matches = [];
  List<Team> _teams = [];
  List<SocialPost> _feed = [];
  Map<String, Map<String, LiveScore>> _scores = {};
  bool _loading = true;
  bool _onTop = false;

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
    // Loads at the start and each time the person comes back to Home, so a
    // match that was just started is there.
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    if (onTop && !_onTop) _load();
    _onTop = onTop;
  }

  Future<void> _load() async {
    final app = AppScope.of(context);
    final repo = app.repository;
    unawaited(ScoringLock.refreshMine(repo.client));
    unawaited(TeamAccess.refresh(repo.client));
    final results = await Future.wait([repo.getMatches(), repo.getTeams()]);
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

  Future<void> _open(Widget page, {bool fromBottom = false}) async {
    await Navigator.of(context).push(
      fromBottom
          ? _bottomUpRoute(page)
          : MaterialPageRoute(builder: (_) => page),
    );
  }

  Route<T> _bottomUpRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 340),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: const Cubic(0.22, 1.15, 0.36, 1),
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
    await _open(const ProfileScreen());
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
      final action = ScoringLock.mayScore(m.id) == true
          ? 'continue scoring'
          : 'view';
      tiles.add(
        _NotificationTile(
          icon: Icons.sensors_rounded,
          color: AppColors.red,
          title: '$nameA vs $nameB',
          body: current == null
              ? 'Match in progress — tap to $action'
              : '${current.text} (${current.overs} ov) · tap to $action',
          live: true,
          onTap: () {
            Navigator.of(context).pop();
            _open(matchPage(m));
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
            _open(MatchCenterScreen(matchId: m.id));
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
    var unread = 0;
    final token = AppScope.of(context).session?.token;
    if (token != null) {
      try {
        final social = await DiscoveryApi().notifications(token);
        unread = social
            .where((i) => !i.isRead)
            .where(
              (i) =>
                  isMessageUpdate(i) ||
                  isTournamentUpdate(i) ||
                  i.type == 'follow' ||
                  i.type == 'team.member_left',
            )
            .length;
        // Seen once this sheet is open, so the next visit starts at zero.
        if (unread > 0) {
          DiscoveryApi()
              .markNotificationsRead(token)
              .then((_) => refreshUnread())
              .catchError((_) {});
        }
        // Team entry updates come first: they usually need an answer.
        tiles.insertAll(0, [
          for (final item in social.where(isMessageUpdate).take(3))
            _NotificationTile(
              icon: Icons.chat_bubble_outline_rounded,
              color: AppColors.teal,
              title: item.title,
              body: item.message,
              onTap: () {
                Navigator.of(context).pop();
                openMessageUpdate(context, item);
              },
            ),
          for (final item
              in social.where((i) => i.type == 'team.member_left').take(3))
            _NotificationTile(
              icon: Icons.group_remove_rounded,
              color: AppColors.teal,
              title: item.title,
              body: item.message,
              onTap: () {
                Navigator.of(context).pop();
                _open(const TeamsScreen());
              },
            ),
          for (final item in social.where(isTournamentUpdate).take(5))
            _NotificationTile(
              icon: isScheduleUpdate(item)
                  ? Icons.calendar_month_rounded
                  : Icons.how_to_reg_rounded,
              color: AppColors.teal,
              title: item.title.isEmpty ? 'Tournament entry update' : item.title,
              body: item.message.isEmpty ? 'Tap to see your entry' : item.message,
              onTap: () {
                Navigator.of(context).pop();
                openRegistrationUpdate(context, item);
              },
            ),
        ]);
        for (final item
            in social.where((item) => item.type == 'follow').take(5)) {
          tiles.add(
            _NotificationTile(
              icon: Icons.person_add_alt_1_rounded,
              color: AppColors.teal,
              title: 'New follower',
              body: '${item.actorName} started following you',
              onTap: () {
                Navigator.of(context).pop();
                _open(const DiscoverScreen());
              },
            ),
          );
        }
      } catch (_) {
        // Social notifications are optional for the local feed.
      }
    }
    if (!mounted) return;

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
                    if (unread > 0)
                      Pill(text: '$unread NEW', color: AppColors.red),
                    TextButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _open(const NotificationsScreen());
                      },
                      child: const Text('See all'),
                    ),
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
    final overlayRender = Overlay.of(context).context.findRenderObject();
    if (anchor is! RenderBox || overlayRender is! RenderBox) return;

    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    const menuWidth = 240.0;
    final topLeft = anchor.localToGlobal(Offset.zero, ancestor: overlayRender);
    final left = (topLeft.dx + anchor.size.width - menuWidth)
        .clamp(8.0, overlayRender.size.width - menuWidth - 8)
        .toDouble();
    const gap = 8.0;
    final top = topLeft.dy + anchor.size.height + gap;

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
            : const Duration(milliseconds: 340),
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
              final pop = CurvedAnimation(
                parent: animation,
                curve: const Cubic(0.22, 1.15, 0.36, 1),
                reverseCurve: Curves.easeInCubic,
              );
              final fade = CurvedAnimation(
                parent: animation,
                curve: const Interval(0, 0.65, curve: Curves.easeOut),
                reverseCurve: Curves.easeIn,
              );
              return Stack(
                children: [
                  Positioned(
                    left: left,
                    top: top,
                    width: menuWidth,
                    child: AnimatedBuilder(
                      animation: animation,
                      child: child,
                      builder: (context, menuChild) {
                        final scaleValue = pop.value;
                        return Opacity(
                          opacity: fade.value.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, (1 - scaleValue) * -10),
                            child: Transform.scale(
                              scale: 0.82 + 0.18 * scaleValue,
                              alignment: Alignment.topRight,
                              child: menuChild,
                            ),
                          ),
                        );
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
      case _HomeCreateAction.tournament:
        _open(const TournamentsScreen(), fromBottom: true);
      case _HomeCreateAction.addTeam:
        _open(const TeamsScreen(), fromBottom: true);
      case _HomeCreateAction.goLive:
        showGoLive(context);
      case _HomeCreateAction.postUpdate:
        _open(const CommunityScreen(), fromBottom: true);
    }
  }

  String _tossLine(Match match) {
    if (match.resultText.isNotEmpty) return match.resultText;
    final toss = _team(match.tossWinnerId)?.name ?? 'Toss winner';
    final decision = match.tossDecision == TossDecision.bat ? 'bat' : 'bowl';
    return '$toss won the toss and elected to $decision.';
  }

  Widget _searchBar(BuildContext context) {
    return Material(
      color: AppColors.iosCardElevated,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: () => _open(const SearchScreen()),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.search_rounded,
                size: 20,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Search matches, players, clubs',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyMd.copyWith(color: AppColors.textMuted),
                ),
              ),
              const Icon(
                Icons.mic_none_rounded,
                size: 19,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final live = _matches.where((m) => m.status == MatchStatus.live).toList();
    final recent = _matches
        .where((m) => m.status == MatchStatus.completed)
        .take(6)
        .toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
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
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    color: AppColors.limeVolt,
                    backgroundColor: AppColors.iosCardElevated,
                    child: ListView(
                      padding: const EdgeInsets.only(
                        top: AppRadii.lg,
                        bottom: AppLayout.navClearance,
                      ),
                      children: [
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: HomeSkeleton(),
                          )
                        else ...[
                          StaggeredEntrance(
                            index: 2,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppLayout.pageMargin,
                              ),
                              child: _liveNowSection(context, live),
                            ),
                          ),
                          if (recent.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            StaggeredEntrance(
                              index: 4,
                              child: _recentResultsSection(context, recent),
                            ),
                          ],
                          const SizedBox(height: 24),
                          StaggeredEntrance(
                            index: 6,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppLayout.pageMargin,
                              ),
                              child: _discoverCard(context),
                            ),
                          ),
                          if (_feed.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            StaggeredEntrance(
                              index: 7,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppLayout.pageMargin,
                                ),
                                child: _communitySection(context),
                              ),
                            ),
                          ],
                          if (!_loading && _matches.isEmpty) ...[
                            const SizedBox(height: 18),
                            StaggeredEntrance(
                              index: 8,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppLayout.pageMargin,
                                ),
                                child: EmptyState(
                                  icon: Icons.sports_cricket_outlined,
                                  title: 'No matches yet',
                                  body: 'Create two teams, add your squad, and score your first game. Everything stays on this phone.',
                                  action: FilledButton.icon(
                                    onPressed: () => _open(const TeamsScreen()),
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('Create a team'),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ],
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

  Widget _sectionHeading(
    String title, {
    Widget? badge,
    String? action,
    VoidCallback? onAction,
    bool chevron = false,
  }) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.headlineMd.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (badge != null) ...[const SizedBox(width: 8), badge],
            ],
          ),
        ),
        if (action != null)
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onAction,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: Text(
                action,
                style: AppText.labelLg.copyWith(color: AppColors.limeVolt),
              ),
            ),
          ),
        if (chevron)
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onAction,
            child: const Icon(
              Icons.chevron_right_rounded,
              size: 24,
              color: AppColors.textMuted,
            ),
          ),
      ],
    );
  }

  Widget _liveBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.liveRedContainer,
        borderRadius: BorderRadius.circular(AppRadii.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: AppColors.liveRed,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'LIVE',
            style: AppText.labelMd.copyWith(
              color: AppColors.onLiveRedContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _limeButton(String label, VoidCallback onTap) {
    return Material(
      color: AppColors.limeVolt,
      borderRadius: BorderRadius.circular(AppRadii.full),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.full),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            label,
            style: AppText.labelLg.copyWith(color: AppColors.onLimeVolt),
          ),
        ),
      ),
    );
  }

  Widget _liveNowSection(BuildContext context, List<Match> live) {
    final featured = live.isEmpty ? null : live.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(
          'Live now',
          badge: live.isEmpty ? null : _liveBadge(),
          onAction: () => _open(const MatchesScreen()),
          chevron: true,
        ),
        const SizedBox(height: 12),
        if (featured != null)
          _liveMatchCard(context, featured)
        else
          _noLiveCard(context),
        const SizedBox(height: 12),
        _startMatchStrip(context),
      ],
    );
  }

  Widget _liveMatchCard(BuildContext context, Match match) {
    final teamA = _team(match.teamAId);
    final teamB = _team(match.teamBId);
    final innings = _scores[match.id]?.values.toList() ?? const <LiveScore>[];
    final current = innings.isEmpty ? null : innings.last;
    final batting = current == null
        ? teamA
        : (teamA?.id == current.battingTeamId
              ? teamA
              : (teamB?.id == current.battingTeamId ? teamB : teamA));
    final other = batting?.id == teamA?.id ? teamB : teamA;
    final overs = current?.overs ?? '0.0';
    final runRate = _runRate(current);
    final format = match.overs == 20 ? 'T20' : '${match.overs} Ov';
    final venue = match.venue.isEmpty ? 'Local ground' : match.venue;

    void open() {
      _open(matchPage(match));
    }

    return Material(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        onTap: open,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.xl),
            border: Border.all(color: AppColors.iosHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _liveBadge(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      venue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySm.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    format,
                    style: AppText.labelMd.copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          batting?.name ?? 'Team',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.headlineMd.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          other?.name ?? 'Opponent',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyMd.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        current?.text ?? '0/0',
                        style: AppText.headlineLg.copyWith(
                          color: AppColors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '($overs ov)',
                        style: AppText.monoSm.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: AppColors.iosHairline.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      'RR ${runRate.toStringAsFixed(1)}',
                      style: AppText.monoSm.copyWith(color: AppColors.limeVolt),
                    ),
                    const Spacer(),
                    ValueListenableBuilder(
                      valueListenable: ScoringLock.mine,
                      builder: (_, mine, _) => _limeButton(
                        mine?.contains(match.id) ?? false
                            ? 'Continue scoring'
                            : 'View match',
                        open,
                      ),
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

  Widget _noLiveCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.iosHairline),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.iosCardElevated,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: const Icon(
              Icons.sports_cricket_outlined,
              size: 20,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No match live right now',
                  style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  'Start scoring and your match appears here.',
                  style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _limeButton('Start', () => _open(const MatchSetupScreen())),
        ],
      ),
    );
  }

  Widget _startMatchStrip(BuildContext context) {
    final needsTeams = _teams.length < 2;
    void open() =>
        _open(needsTeams ? const TeamsScreen() : const MatchSetupScreen());

    return Material(
      color: AppColors.limeVolt,
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.onLimeVolt.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  size: 22,
                  color: AppColors.onLimeVolt,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start a match',
                      style: AppText.headlineMd.copyWith(
                        color: AppColors.onLimeVolt,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ball-by-ball live scoring',
                      style: AppText.bodySm.copyWith(
                        color: AppColors.onLimeVolt.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.iosBg,
                  borderRadius: BorderRadius.circular(AppRadii.full),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.play_arrow_rounded,
                      size: 17,
                      color: AppColors.textPrimary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Start',
                      style: AppText.labelLg.copyWith(
                        color: AppColors.textPrimary,
                      ),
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

  Widget _resultBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.resultTealContainer,
        borderRadius: BorderRadius.circular(AppRadii.full),
      ),
      child: Text(
        'RESULT',
        style: AppText.labelMd.copyWith(color: AppColors.onResultTealContainer),
      ),
    );
  }

  Widget _recentResultsSection(BuildContext context, List<Match> recent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppLayout.pageMargin),
          child: _sectionHeading(
            'Recent results',
            action: 'See all',
            onAction: () => _open(const MatchesScreen()),
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.symmetric(horizontal: AppLayout.pageMargin),
          child: Row(
            children: [
              for (var i = 0; i < recent.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                SizedBox(width: 288, child: _resultCard(context, recent[i])),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _resultCard(BuildContext context, Match match) {
    final teamA = _team(match.teamAId);
    final teamB = _team(match.teamBId);
    final scores = _scores[match.id];
    final meta = [
      resultDateLabel(match.createdAt),
      '${match.overs} Ov',
    ].where((part) => part.isNotEmpty).join(' · ');

    return Material(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        onTap: () => _open(MatchCenterScreen(matchId: match.id)),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.xl),
            border: Border.all(color: AppColors.iosHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _resultBadge(),
                  const Spacer(),
                  Text(
                    meta,
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _resultTeamRow(match, teamA, scores?[teamA?.id]),
              const SizedBox(height: 8),
              _resultTeamRow(match, teamB, scores?[teamB?.id]),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: AppColors.iosHairline.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.emoji_events_rounded,
                      size: 16,
                      color: AppColors.limeVolt,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        match.resultText.isEmpty
                            ? _tossLine(match)
                            : match.resultText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodySm.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'View',
                      style: AppText.labelMd.copyWith(
                        color: AppColors.limeVolt,
                      ),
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

  Widget _resultTeamRow(Match match, Team? team, LiveScore? score) {
    final won =
        team != null &&
        match.resultText.toLowerCase().contains(team.name.toLowerCase());
    final lost = team != null && match.resultText.isNotEmpty && !won;
    final name = team?.name ?? 'Team';
    return Row(
      children: [
        if (team != null)
          TeamBadge(team: team, size: 32)
        else
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.iosCardElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.shield_outlined,
              size: 16,
              color: AppColors.textMuted,
            ),
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          score?.text ?? '—',
          style: AppText.titleMd.copyWith(
            color: lost ? AppColors.textMuted : AppColors.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  String _timeAgo(DateTime? date) {
    if (date == null) return 'Just now';
    final diff = DateTime.now().difference(date.toLocal());
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return resultDateLabel(date);
  }

  Widget _communitySection(BuildContext context) {
    final post = _feed.first;
    final initial = post.author.isEmpty
        ? '?'
        : post.author.substring(0, 1).toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(
          'From the community',
          action: 'Open',
          onAction: () => _open(const CommunityScreen()),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.iosCard,
            borderRadius: BorderRadius.circular(AppRadii.xl),
            border: Border.all(color: AppColors.iosHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.iosCardElevated,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.iosHairline),
                    ),
                    child: Text(
                      initial,
                      style: AppText.labelLg.copyWith(
                        color: AppColors.limeVolt,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          post.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.titleMd.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          '${post.kind == PostKind.looking ? 'Looking for' : 'Community'} · ${_timeAgo(post.createdAt)}',
                          style: AppText.bodySm.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                post.body.isEmpty ? post.title : post.body,
                style: AppText.bodyMd.copyWith(color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(
                    Icons.favorite_border_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${post.likes}',
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                  const SizedBox(width: 18),
                  const Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 17,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '0',
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  double _runRate(LiveScore? score) {
    if (score == null) return 0;
    final parts = score.overs.split('.');
    final whole = int.tryParse(parts.first) ?? 0;
    final balls = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    final overs = whole + balls / 6;
    if (overs <= 0) return 0;
    return score.runs / overs;
  }

  Widget _header(BuildContext context, AppState state, bool hasUpdates) {
    final initial = state.userName.isEmpty
        ? 'D'
        : state.userName.substring(0, 1).toUpperCase();
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppLayout.pageMargin,
        8,
        AppLayout.pageMargin,
        12,
      ),
      decoration: const BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: Color(0x6638383A))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Material(
                color: Colors.transparent,
                child: Tooltip(
                  message: 'Profile',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadii.full),
                    onTap: _openProfileSheet,
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.iosCardElevated,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.iosHairline),
                      ),
                      child: Text(
                        initial,
                        style: AppText.titleMd.copyWith(
                          fontFamily: AppFonts.display,
                          color: AppColors.limeVolt,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              if (state.isLoggedIn) ...[
                ValueListenableBuilder(
                  valueListenable: unread,
                  builder: (context, count, _) => _roundHeaderButton(
                    icon: Icons.chat_bubble_rounded,
                    label: 'Messages',
                    onTap: () => _open(
                      MessagesScreen(
                        startWithRequests:
                            count.messages == 0 && count.requests > 0,
                      ),
                    ),
                    count: count.messages + count.requests,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              ValueListenableBuilder(
                valueListenable: unread,
                builder: (context, count, _) => _roundHeaderButton(
                  icon: Icons.notifications_rounded,
                  label: 'Notifications',
                  onTap: _showNotifications,
                  badge: hasUpdates,
                  count: count.notifications,
                ),
              ),
              const SizedBox(width: 8),
              ScaleTransition(
                scale: _pressScale,
                child: AnimatedRotation(
                  turns: _createMenuOpen ? 0.125 : 0,
                  duration:
                      (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
                      ? Duration.zero
                      : const Duration(milliseconds: 320),
                  curve: const Cubic(0.22, 1.15, 0.36, 1),
                  child: _roundHeaderButton(
                    key: _createAnchorKey,
                    icon: Icons.add_rounded,
                    label: 'Start new match',
                    onTap: _handleCreateTap,
                    filled: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Home',
            style: AppText.displayLgMobile.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          _searchBar(context),
        ],
      ),
    );
  }

  Widget _roundHeaderButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool filled = false,
    bool badge = false,
    int count = 0,
  }) {
    final background = filled ? AppColors.limeVolt : AppColors.iosCard;
    final foreground = filled ? AppColors.onLimeVolt : AppColors.textPrimary;
    return Material(
      key: key,
      color: background,
      shape: const CircleBorder(),
      child: Tooltip(
        message: label,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: filled ? null : Border.all(color: AppColors.iosHairline),
            ),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 21, color: foreground),
                if (count > 0)
                  Positioned(
                    top: -5,
                    right: -5,
                    child: MediaQuery.withNoTextScaling(
                      child: CountBadge(count),
                    ),
                  )
                else if (badge)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppColors.limeVolt,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.iosBg, width: 2),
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

  Widget _discoverCard(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(
          'Discover',
          action: 'Open',
          onAction: () => _open(const DiscoverScreen()),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.iosCard,
            borderRadius: BorderRadius.circular(AppRadii.xl),
            border: Border.all(color: AppColors.iosHairline),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.limeVolt.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.limeVolt.withValues(alpha: 0.3),
                  ),
                ),
                child: const Icon(
                  Icons.explore_outlined,
                  color: AppColors.limeVolt,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Find your cricket people',
                      style: AppText.titleMd.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Suggested players, mutual connections, creators and clubs.',
                      style: AppText.bodySm.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _limeButton('Explore', () => _open(const DiscoverScreen())),
            ],
          ),
        ),
      ],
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

class _CreateMenuCard extends StatelessWidget {
  const _CreateMenuCard({required this.animation, required this.onSelected});

  final Animation<double> animation;
  final ValueChanged<_HomeCreateAction> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 28,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xF21C1C1E),
              borderRadius: BorderRadius.circular(AppRadii.xl),
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _createMenuItems.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: AppColors.iosHairline.withValues(alpha: 0.6),
                      ),
                    _animatedRow(i),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _animatedRow(int index) {
    final item = _createMenuItems[index];
    const total = 340.0;
    final delay = 20.0 + index * 25.0;
    final start = (delay / total).clamp(0.0, 1.0);
    final opacityEnd = ((delay + 220) / total).clamp(0.0, 1.0);
    final moveEnd = ((delay + 300) / total).clamp(0.0, 1.0);
    final fade = animation.drive(
      CurveTween(curve: Interval(start, opacityEnd, curve: Curves.easeOut)),
    );
    final move = Interval(start, moveEnd, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: fade,
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final t = move.transform(animation.value);
          return Transform.translate(
            offset: Offset(0, (1 - t) * -6),
            child: child,
          );
        },
        child: _row(item.$1, item.$2, item.$3, item.$4),
      ),
    );
  }

  Widget _row(
    String label,
    _HomeCreateAction action,
    IconData icon,
    Color iconColor,
  ) {
    return InkWell(
      onTap: () => onSelected(action),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
              ),
            ),
            const SizedBox(width: 12),
            Icon(icon, size: 20, color: iconColor),
          ],
        ),
      ),
    );
  }
}
