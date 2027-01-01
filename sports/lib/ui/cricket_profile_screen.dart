import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/shared_link.dart';
import '../data/cricket_career.dart';
import '../data/badge_api.dart';
import '../data/discovery_api.dart';
import '../data/highlight_api.dart';
import '../data/models.dart';
import '../data/player_api.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'change_photo.dart';
import 'connections_screen.dart';
import 'discover_screen.dart';
import 'edit_cricket_profile.dart';
import 'gallery.dart';
import 'highlight_screen.dart';
import 'highlight_widgets.dart';
import 'achievement_badge.dart';
import 'person_avatar.dart';
import 'player_card.dart';
import 'player_performance_screen.dart';
import 'profile_cover.dart';
import 'qr_code.dart';
import 'share_sheet.dart';
import 'tabbed_page.dart';
import 'team_detail_screen.dart';
import 'stats_screen.dart';
import 'match_center_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// The tabs of the page, in their order.
enum CricketProfileTab {
  matches('Matches'),
  stats('Stats'),
  trophies('Trophies'),
  badges('Badges'),
  highlights('Highlights'),
  teams('Teams'),
  connections('Connections'),
  profile('Profile');

  const CricketProfileTab(this.label);

  final String label;
}

/// Full cricket profile: cover, identity, eight tabs and everything the app
/// can prove about the player from the ball-by-ball log. The signed-in
/// person's own one, or that of [player].
class CricketProfileScreen extends StatefulWidget {
  const CricketProfileScreen({
    super.key,
    this.player,
    this.career,
    this.startWith = CricketProfileTab.matches,
  });

  final CricketProfileTab startWith;

  final PlayerCard? player;

  /// Given when it was counted before, for the card of the player.
  final CricketCareer? career;

  @override
  State<CricketProfileScreen> createState() => _CricketProfileScreenState();
}

class _CricketProfileScreenState extends State<CricketProfileScreen> {
  final _api = DiscoveryApi();

  Map<String, dynamic> _profile = const {};
  CricketCareer _career = CricketCareer.empty;
  List<Match> _matches = [];
  Map<String, Team> _teams = {};
  Map<String, Player> _players = {};

  /// Match id to the score of every innings.
  Map<String, List<LiveScore>> _scores = {};
  List<DiscoveryUser> _following = [];
  List<DiscoveryUser> _followers = [];
  List<AwardedBadge> _badges = [];

  /// Marked moments that play from the match videos.
  List<Highlight> _clips = [];

  bool _loading = true;
  bool _started = false;
  String? _error;
  int _matchFilter = 0;
  _Listing _matchListing = _everything;
  int _inningsFilter = 0;
  _Listing _inningsListing = _everything;
  bool _allInnings = false;
  int _connectionsTab = 0;

  late final PlayerCard? _other = widget.player;
  bool get _own => _other == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final app = AppScope.of(context);
    final repo = app.repository;
    final token = app.session?.token;
    try {
      final base = await Future.wait([
        repo.getMatches(limit: 1 << 30),
        repo.getTeams(),
        repo.getPlayers(),
      ]);
      final matches = base[0] as List<Match>;
      final teams = base[1] as List<Team>;
      final players = base[2] as List<Player>;

      final other = _other;
      var profile = other?.profile ?? const <String, dynamic>{};
      if (token != null && other == null) {
        try {
          profile = await _api.myCricketProfile(token);
        } catch (_) {
          // Offline: keep the local profile.
        }
      }

      final career =
          widget.career ??
          await CricketCareer.ofProfile(
            repo: repo,
            profile: profile,
            userName: app.userName,
          );

      final reader = LiveScoreReader(repo);
      final scores = {
        for (final match in matches)
          if (career.matchIds.contains(match.id))
            match.id: await reader.all(match),
      };

      var following = <DiscoveryUser>[];
      var followers = <DiscoveryUser>[];
      var badges = other?.badges ?? <AwardedBadge>[];

      void show() => setState(() {
        _profile = profile;
        _career = career;
        _matches = matches;
        _teams = {for (final t in teams) t.id: t};
        _players = {for (final p in players) p.id: p};
        _scores = scores;
        _following = following;
        _followers = followers;
        _badges = badges;
        _loading = false;
        _error = null;
      });

      if (career.isLinked) unawaited(_loadClips(career));

      // Everything but the followers of another player is already here.
      if (other != null) {
        if (!mounted) return;
        show();
      }
      final userId = other == null ? app.userId : other.user?.id ?? '';
      if (token != null && userId.isNotEmpty) {
        try {
          final results = await Future.wait([
            other == null
                ? _api.myFollowing(token, limit: 50)
                : _api.following(token, userId, limit: 50),
            _api.followers(token, userId, limit: 50),
          ]);
          following = results[0].items;
          followers = results[1].items;
          if (other != null) {
            final status = await _api.followStatus(token, userId);
            profile = {
              ...profile,
              'followerCount': status.followerCount,
              'followingCount': status.followingCount,
            };
          }
        } catch (_) {
          // Connections stay empty when the social API is unreachable.
        }
        if (other == null) {
          try {
            badges = await BadgeApi().mine(token);
          } catch (_) {
            // Badges are optional context.
          }
        }
      }

      if (!mounted) return;
      show();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Please check your connection and try again.';
      });
    }
  }

  /// Highlights with a video come from the server, after the page is shown.
  Future<void> _loadClips(CricketCareer career) async {
    final ids = {career.linkedPlayerId, ...career.playerIds};
    try {
      final pages = await Future.wait([
        for (final id in ids.take(6))
          const HighlightApi().list(filter: {'player': id}),
      ]);
      if (!mounted) return;
      setState(() => _clips = [for (final page in pages) ...page.items]);
    } catch (_) {
      // The moments of the scorecards are shown without them.
    }
  }

  String get _name {
    final remote = _profile['name']?.toString() ?? '';
    if (remote.isNotEmpty) return remote;
    return AppScope.of(context).userName;
  }

  String get _username => _profile['username']?.toString() ?? '';

  String get _avatarUrl {
    final remote = _profile['avatarUrl']?.toString() ?? '';
    // Without a connection the picture of this phone is shown.
    return remote.isEmpty && _own && !_profile.containsKey('avatarUrl')
        ? AppScope.of(context).avatarUrl
        : remote;
  }

  String get _coverUrl => _profile['coverUrl']?.toString() ?? '';

  String get _city => _profile['city']?.toString() ?? '';

  String get _role => _profile['role']?.toString() ?? '';

  String get _battingStyle => _profile['battingStyle']?.toString() ?? '';

  String get _bowlingStyle => _profile['bowlingStyle']?.toString() ?? '';

  bool get _isPro => _own && AppScope.of(context).isPro;

  int get _followerCount {
    final remote = _profile['followerCount'];
    if (remote is num) return remote.toInt();
    return _followers.length;
  }

  int get _followingCount {
    final remote = _profile['followingCount'];
    if (remote is num) return remote.toInt();
    return _following.length;
  }

  List<Match> get _myMatches {
    final ids = _career.matchIds;
    final list = _matches.where((m) => ids.contains(m.id)).toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    return list;
  }

  /// Teams they are in now, and those they have played for.
  Set<String> get _myTeamIds => {
    ..._career.teamOf.values,
    for (final id in _career.playerIds) ?_players[id]?.teamId,
  };

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  String get _profileLink => publicLink(
    _username.isEmpty ? '/' : '/p/${Uri.encodeComponent(_username)}',
  );

  Future<void> _share() => showShareSheet(
    context,
    title: _name,
    lines: [
      [if (_role.isNotEmpty) _role, if (_city.isNotEmpty) _city].join(' · '),
      if (_career.isLinked)
        'Matches ${_career.matches} · Runs ${_career.runs} · '
            'Wickets ${_career.bowling.wickets}',
    ],
    link: _profileLink,
  );

  /// Large, to be scanned from this phone.
  Future<void> _showQr() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Scan this code to open the profile.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            QrCodeView(data: _profileLink, size: 220),
            const SizedBox(height: 14),
            SelectableText(
              _profileLink,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _share();
                },
                icon: const Icon(Icons.ios_share_rounded),
                label: const Text('Share profile'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _changePhoto() async {
    if (await changeProfilePhoto(context) && mounted) await _load();
  }

  Future<void> _changeCover() async {
    if (await changeProfileCover(context, _profile) && mounted) await _load();
  }

  Future<void> _editProfile() async {
    if (await editCricketProfile(context, _profile) && mounted) await _load();
  }

  Future<void> _linkPlayer() async {
    final current = _profile['playerId']?.toString() ?? '';
    if (await linkMyPlayer(context, current: current) && mounted) await _load();
  }

  /// The profile picture, as large as the screen allows.
  void _viewPhoto() => showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: AspectRatio(
        aspectRatio: 1,
        child: PlayerPhoto(name: _name, url: _avatarUrl),
      ),
    ),
  );

  /// Follower numbers come from the server; a tap changes them here at once.
  void _countFollowing(int by) {
    if (_profile['followingCount'] case final num count) {
      _profile = {..._profile, 'followingCount': math.max(0, count + by)};
    }
  }

  Future<void> _toggleFollow(DiscoveryUser user) async {
    final token = AppScope.of(context).session?.token;
    if (token == null) return;
    final index = _following.indexWhere((item) => item.id == user.id);
    if (index < 0) return;
    final wasFollowing = _following[index].isFollowing;
    setState(() {
      _following[index] = _following[index].copyWith(
        isFollowing: !wasFollowing,
        followerCount:
            (_following[index].followerCount + (wasFollowing ? -1 : 1)).clamp(
              0,
              1 << 30,
            ),
      );
      _countFollowing(wasFollowing ? -1 : 1);
    });
    try {
      if (wasFollowing) {
        await _api.unfollow(token, user.id);
      } else {
        await _api.follow(token, user.id);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _following[index] = user;
        _countFollowing(wasFollowing ? 1 : -1);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is DiscoveryApiException
                ? error.message
                : 'Could not update this follow.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cricket profile')),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load this profile',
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

    return DefaultTabController(
      length: CricketProfileTab.values.length,
      initialIndex: widget.startWith.index,
      child: Scaffold(
        body: NestedScrollView(
          headerSliverBuilder: (context, innerScrolled) => [
            SliverAppBar(
              pinned: true,
              stretch: true,
              expandedHeight: 152 + CoverHeader.hangOf(44),
              backgroundColor: _own ? AppTheme.bg : AppColors.iosCard,
              title: CollapsedTitle(
                _name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              leading: Center(
                child: PhotoButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
              actions: [
                if (_own) ...[
                  PhotoButton(
                    icon: Icons.qr_code_2_rounded,
                    tooltip: 'QR code',
                    onPressed: _showQr,
                  ),
                  PhotoButton(
                    icon: Icons.ios_share_rounded,
                    tooltip: 'Share profile',
                    onPressed: _share,
                  ),
                ] else ...[
                  if (_other!.canBeContacted)
                    PhotoButton(
                      icon: Icons.chat_outlined,
                      tooltip: 'Message',
                      onPressed: () => messagePlayer(context, _other),
                    ),
                  PhotoButton(
                    icon: Icons.reply_rounded,
                    tooltip: 'Share',
                    onPressed: () => sharePlayer(context, _other, _career),
                  ),
                ],
                const SizedBox(width: 4),
              ],
              flexibleSpace: FlexibleSpaceBar(
                collapseMode: CollapseMode.pin,
                background: CoverHeader(
                  coverUrl: _coverUrl,
                  person: _username.isEmpty ? _name : _username,
                  name: _name,
                  avatarUrl: _avatarUrl,
                  belowStatusBar: true,
                  background: _own ? AppTheme.bg : AppColors.iosCard,
                  onAvatar: _own
                      ? _changePhoto
                      : _avatarUrl.isEmpty
                      ? null
                      : _viewPhoto,
                  canChangeAvatar: _own,
                  onChangeCover: _own ? _changeCover : null,
                  action: _own
                      ? IconButton(
                          tooltip: 'Edit profile',
                          onPressed: _editProfile,
                          icon: const Icon(Icons.edit_outlined, size: 21),
                        )
                      : null,
                ),
              ),
            ),
            SliverTucked(
              by: pinnedBarHeight(context),
              sliver: SliverToBoxAdapter(
                child: _own ? _identity(context) : _playerIdentity(),
              ),
            ),
          ],
          body: TabsBelowHeader(
            color: AppTheme.bg,
            tabs: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelPadding: const EdgeInsets.symmetric(horizontal: 14),
              labelStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              indicatorSize: TabBarIndicatorSize.label,
              indicatorColor: AppTheme.primary,
              indicatorWeight: 2.4,
              dividerColor: AppTheme.border,
              tabs: [
                for (final tab in CricketProfileTab.values)
                  Tab(text: tab.label),
              ],
            ),
            child: TabBarView(
              children: [
                _matchesTab(context),
                _statsTab(context),
                _trophiesTab(context),
                _badgesTab(context),
                _highlightsTab(context),
                _teamsTab(context),
                _connectionsPane(context),
                _profileTab(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Name, place and what can be done with somebody else's profile.
  Widget _playerIdentity() {
    final player = _other!;
    final meta = [
      if (_city.isNotEmpty) _city,
      if (player.views > 0)
        '${player.views} view${player.views == 1 ? '' : 's'}',
      if (_followerCount > 0)
        '$_followerCount follower${_followerCount == 1 ? '' : 's'}',
      if (player.user == null && player.teamName.isNotEmpty) player.teamName,
    ].join('  ·  ');
    return Container(
      color: AppColors.iosCard,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              meta,
              style: TextStyle(fontSize: 12, color: AppColors.grey2),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (player.canBeContacted)
                PlayerFollowButton(userId: player.user!.id),
              PlayerPill(
                label: 'Insights',
                onPressed: () => openPlayerInsights(context, player, _career),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- identity
  Widget _identity(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = [
      if (_city.isNotEmpty) _city,
      if (_followerCount > 0) '$_followerCount followers',
      if (_followingCount > 0) '$_followingCount following',
    ].join(' · ');
    final skills = [
      _role,
      _battingStyle,
      _bowlingStyle,
    ].where((value) => value.isNotEmpty).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  _name.isEmpty ? 'Your name' : _name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (_isPro) ...[
                const SizedBox(width: 6),
                Pill(text: 'PRO', color: AppColors.teal),
              ],
            ],
          ),
          if (meta.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                meta,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 8),
          if (skills.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final skill in skills) _MetaPill(text: skill)],
            )
          else
            _MetaPill(text: '+ Add your playing style', onTap: _editProfile),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    backgroundColor: scheme.surfaceContainerHigh.withValues(
                      alpha: 0.55,
                    ),
                    foregroundColor: scheme.onSurface,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      _open(const StatsScreen(title: 'Leaderboards')),
                  icon: const Icon(Icons.military_tech_rounded, size: 16),
                  label: const Text('Rank', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    backgroundColor: scheme.surfaceContainerHigh.withValues(
                      alpha: 0.55,
                    ),
                    foregroundColor: scheme.onSurface,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PlayerPerformanceScreen(),
                      ),
                    );
                    // A player may have been linked there.
                    if (mounted) await _load();
                  },
                  icon: const Icon(Icons.auto_graph_rounded, size: 16),
                  label: const Text('Insights', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
          if (_profile['bio']?.toString().isNotEmpty == true) ...[
            const SizedBox(height: 10),
            Text(
              _profile['bio'].toString(),
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<int> _yearsOf(Iterable<DateTime?> dates) =>
      dates.map((date) => date?.toLocal().year).nonNulls.toSet().toList()
        ..sort((a, b) => b.compareTo(a));

  // ---------------------------------------------------------------- matches
  Widget _matchesTab(BuildContext context) {
    final matches = _myMatches;
    final filtered = matches.where((match) {
      return switch (_matchFilter) {
        1 => match.status == MatchStatus.live,
        2 => match.status == MatchStatus.completed,
        _ => true,
      };
    }).where((match) {
      final year = _matchListing.year;
      return year == null || match.createdAt?.toLocal().year == year;
    }).toList();
    final shown = _matchListing.oldestFirst
        ? filtered.reversed.toList()
        : filtered;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _FilterRow(
          labels: const ['All', 'Live', 'Results'],
          selected: _matchFilter,
          onSelected: (value) => setState(() => _matchFilter = value),
          years: _yearsOf(matches.map((match) => match.createdAt)),
          listing: _matchListing,
          onListing: (value) => setState(() => _matchListing = value),
        ),
        const SizedBox(height: 12),
        if (matches.isEmpty)
          EmptyState(
            icon: Icons.sports_cricket_outlined,
            title: !_own
                ? 'No matches yet'
                : _career.isLinked
                ? 'No matches in your squad yet'
                : 'No player linked',
            body: !_own
                ? 'Matches appear here once this player has played.'
                : _career.isLinked
                ? 'Matches appear here once a scorer adds you to a squad.'
                : 'Link a scorer player to pull your matches, stats and trophies from the ball log.',
            action: _own
                ? FilledButton.icon(
                    onPressed: _linkPlayer,
                    icon: const Icon(Icons.link_rounded),
                    label: Text(
                      _career.isLinked ? 'Change player' : 'Link player',
                    ),
                  )
                : null,
          )
        else if (filtered.isEmpty)
          const EmptyState(
            icon: Icons.filter_alt_off_outlined,
            title: 'Nothing in this filter',
            body: 'Try another match filter.',
          )
        else
          for (final match in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ProfileMatchCard(
                match: match,
                teamA: _teams[match.teamAId],
                teamB: _teams[match.teamBId],
                scores: _scores[match.id] ?? const [],
                matchLabel:
                    _career.recent
                        .where((item) => item.matchId == match.id)
                        .firstOrNull
                        ?.matchLabel ??
                    'Individual Match',
                onTap: () => _open(MatchCenterScreen(matchId: match.id)),
              ),
            ),
      ],
    );
  }

  // ------------------------------------------------------------------ stats
  Widget _statsTab(BuildContext context) {
    final career = _career;
    final scheme = Theme.of(context).colorScheme;
    final rows = [
      ('Mat', '${career.matches}'),
      ('Inns', '${career.innings}'),
      ('Not out', '${career.notOuts}'),
      ('Runs', '${career.runs}'),
      ('Highest', career.highestText),
      ('Avg', career.averageText),
      ('SR', career.strikeRateText),
      ('30s', '${career.thirties}'),
      ('50s', '${career.fifties}'),
      ('100s', '${career.hundreds}'),
      ('200s', '${career.twoHundreds}'),
      ('4s', '${career.fours}'),
      ('6s', '${career.sixes}'),
      ('Ducks', '${career.ducks}'),
      ('Won', '${career.wins}'),
    ];

    final filtered = career.recent.where((item) {
      return switch (_inningsFilter) {
        1 => item.isWin,
        2 => item.isLoss,
        _ => true,
      };
    }).where((item) {
      final year = _inningsListing.year;
      return year == null || item.date?.toLocal().year == year;
    }).toList();
    final innings = _inningsListing.oldestFirst
        ? filtered.reversed.toList()
        : filtered;
    final bowling = career.bowling;
    final bowlingRows = [
      ('Inns', '${bowling.innings}'),
      ('Overs', bowling.oversText),
      ('Wickets', '${bowling.wickets}'),
      ('Best', bowling.bestText),
      ('Econ', bowling.economyText),
      ('Avg', bowling.averageText),
      ('SR', bowling.strikeRateText),
      ('Maidens', '${bowling.maidens}'),
      ('Dots', '${bowling.dotBalls}'),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        if (_own) ...[_insightCard(scheme), const SizedBox(height: 14)],
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Career stats')),
            if (!_own)
              PlayerPill(
                label: 'Compare',
                onPressed: () => openPlayerInsights(
                  context,
                  _other!,
                  career,
                  compare: true,
                ),
              )
            else if (career.innings > 0)
              Pill(text: '${career.runs} RUNS', color: AppTheme.primary),
          ],
        ),
        const SizedBox(height: 8),
        ..._statGrid(rows, highlight: 'Runs'),
        if (bowling.hasBowled) ...[
          const SizedBox(height: 10),
          const SectionHeader(title: 'Bowling'),
          const SizedBox(height: 8),
          ..._statGrid(bowlingRows, highlight: 'Wickets'),
        ],
        const SizedBox(height: 10),
        const SectionHeader(title: 'Innings'),
        _FilterRow(
          labels: const ['All innings', 'Won', 'Lost'],
          selected: _inningsFilter,
          onSelected: (value) => setState(() => _inningsFilter = value),
          years: _yearsOf(career.recent.map((item) => item.date)),
          listing: _inningsListing,
          onListing: (value) => setState(() => _inningsListing = value),
        ),
        const SizedBox(height: 6),
        if (!career.isLinked && _own)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _linkPlayer,
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('Link player'),
            ),
          ),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              career.recent.isNotEmpty
                  ? 'Nothing in this filter.'
                  : career.isLinked || !_own
                  ? 'No innings recorded yet.'
                  : 'Link a scorer player to build your innings list.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          )
        else
          for (final item in innings.take(_allInnings ? innings.length : 12))
            _InningsRow(
              item: item,
              onTap: () {
                _open(MatchCenterScreen(matchId: item.matchId));
              },
            ),
        if (innings.length > 12)
          Center(
            child: TextButton(
              onPressed: () => setState(() => _allInnings = !_allInnings),
              child: Text(
                _allInnings ? 'Show less' : 'Show all ${innings.length}',
              ),
            ),
          ),
      ],
    );
  }

  /// Three beside each other.
  List<Widget> _statGrid(
    List<(String, String)> rows, {
    required String highlight,
  }) => [
    for (var i = 0; i < rows.length; i += 3)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = i; j < math.min(i + 3, rows.length); j++) ...[
                if (j > i) const SizedBox(width: 8),
                Expanded(
                  child: _StatCell(
                    value: rows[j].$2,
                    label: rows[j].$1,
                    highlight: rows[j].$1 == highlight,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
  ];

  Widget _insightCard(ColorScheme scheme) {
    final career = _career;
    final String text;
    if (!career.isLinked) {
      text = 'Link the scorer player you bat as and this page fills itself from every ball you have faced.';
    } else if (career.innings == 0) {
      text =
          'You are linked as ${career.linkedPlayerName}. Your first innings will appear here after the next scored match.';
    } else {
      final boundaries = career.fours * 4 + career.sixes * 6;
      final share = career.runs == 0
          ? 0
          : ((boundaries / career.runs) * 100).round();
      text =
          '${career.runs} runs in ${career.innings} innings at ${career.strikeRateText} strike rate. '
          '$share% of your runs came in boundaries, with ${career.fifties + career.hundreds} innings past fifty.';
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.neon,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'PRO',
                  style: TextStyle(
                    color: AppColors.onNeon,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Intelligence',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: AppTheme.primary.withValues(alpha: 0.7),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Built from your scorecards on this account.',
            style: TextStyle(
              fontSize: 10,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- trophies
  Widget _trophiesTab(BuildContext context) {
    final knocks = _career.recent.where((item) => item.runs >= 25).toList()
      ..sort((a, b) => b.runs.compareTo(a.runs));
    final spells =
        _career.bowling.recent.where((item) => item.wickets >= 2).toList()
          ..sort((a, b) {
            final by = b.wickets.compareTo(a.wickets);
            return by != 0 ? by : a.runs.compareTo(b.runs);
          });
    final scheme = Theme.of(context).colorScheme;

    if (knocks.isEmpty && spells.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          EmptyState(
            icon: Icons.emoji_events_outlined,
            title: 'No trophies yet',
            body: _own
                ? 'Score 25 runs or take 2 wickets in an innings and it is framed here.'
                : 'Innings of 25 runs and spells of 2 wickets are framed here.',
          ),
        ],
      );
    }

    void share(String matchId, String what, String match) => showShareSheet(
      context,
      title: _name,
      lines: [what, match],
      link: publicLink('/m/$matchId'),
    );
    String about(String tournament, DateTime? date) => [
      if (tournament.isNotEmpty) tournament,
      if (date != null) _dayLabel(date),
    ].join(' · ');
    final accents = [AppColors.teal, AppColors.red, AppColors.amber];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        for (final (i, item) in knocks.take(3).indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _AwardCard(
              title: const ['Best innings', 'Second best', 'Third best'][i],
              kind: 'Batting',
              main: item.scoreText,
              side: '(${item.balls})',
              figures: [
                ('${item.fours}', '4s'),
                ('${item.sixes}', '6s'),
                (item.strikeRateText, 'SR'),
              ],
              match: '${item.teamName} vs ${item.opponentName}',
              about: about(item.tournament, item.date),
              accent: accents[i],
              onTap: () => _open(MatchCenterScreen(matchId: item.matchId)),
              onShare: () => share(
                item.matchId,
                '${item.scoreText} (${item.balls}) · ${item.fours} fours · ${item.sixes} sixes',
                '${item.teamName} vs ${item.opponentName}',
              ),
            ),
          ),
        for (final (i, item) in spells.take(3).indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _AwardCard(
              title: const [
                'Best bowling',
                'Second best bowling',
                'Third best bowling',
              ][i],
              kind: 'Bowling',
              main: '${item.wickets}/${item.runs}',
              side: '(${item.oversText} Ov)',
              figures: [
                (item.economyText, 'Econ'),
                ('${item.maidens}', 'Maidens'),
                ('${item.dotBalls}', 'Dots'),
              ],
              match: '${item.teamName} vs ${item.opponentName}',
              about: about(item.matchLabel, item.date),
              accent: accents[i],
              onTap: () => _open(MatchCenterScreen(matchId: item.matchId)),
              onShare: () => share(
                item.matchId,
                '${item.wickets}/${item.runs} in ${item.oversText} overs',
                '${item.teamName} vs ${item.opponentName}',
              ),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          'The best performances with bat and ball, counted from the scorecards.',
          style: TextStyle(
            fontSize: 11,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------------- badges
  Widget _badgesTab(BuildContext context) {
    final career = _career;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        const SectionHeader(title: 'Unlocked'),
        const SizedBox(height: 8),
        if (_badges.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.workspace_premium_outlined,
                  size: 34,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
                const SizedBox(height: 8),
                const Text(
                  'No badges yet',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Fifties, three-fors and landmark milestones unlock medals '
                  'when a match finishes.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 14,
            children: [
              for (final badge in _badges)
                SizedBox(
                  width: 88,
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
                      if (badge.earnedDate != null)
                        Text(
                          _dayLabel(badge.earnedDate!),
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
        const SizedBox(height: 18),
        SectionHeader(
          title: 'Progress',
          action: _own && !career.isLinked
              ? TextButton(
                  onPressed: _linkPlayer,
                  child: const Text('Link player'),
                )
              : null,
        ),
        const SizedBox(height: 8),
        _BadgeGroup(
          title: 'Runs',
          value: career.runs,
          thresholds: const [500, 1000, 2500, 5000, 10000],
          unit: 'runs',
          color: AppColors.teal,
        ),
        const SizedBox(height: 10),
        _BadgeGroup(
          title: 'Fours',
          value: career.fours,
          thresholds: const [50, 100, 250, 500],
          unit: 'fours',
          color: AppColors.amber,
        ),
        const SizedBox(height: 10),
        _BadgeGroup(
          title: 'Sixes',
          value: career.sixes,
          thresholds: const [25, 50, 100, 250],
          unit: 'sixes',
          color: AppColors.red,
        ),
        const SizedBox(height: 10),
        _BadgeGroup(
          title: 'Fifties',
          value: career.fifties + career.hundreds,
          thresholds: const [1, 5, 10, 25],
          unit: 'fifty-plus scores',
          color: AppTheme.primary,
        ),
        const SizedBox(height: 14),
        Text(
          'Badges unlock from scorecards. Locked badges show the '
          'next target, never a made-up number.',
          style: TextStyle(
            fontSize: 11,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------- highlights
  Widget _highlightsTab(BuildContext context) {
    final moments = <_Moment>[];
    for (final item in _career.recent) {
      if (item.runs >= 100) {
        moments.add(
          _Moment(
            icon: Icons.local_fire_department_rounded,
            title: 'Hundred — ${item.runs}',
            subtitle:
                '${item.teamName} vs ${item.opponentName} · ${item.balls} balls',
            date: item.date,
            weight: 4,
            matchId: item.matchId,
          ),
        );
      } else if (item.runs >= 50) {
        moments.add(
          _Moment(
            icon: Icons.bolt_rounded,
            title: 'Fifty — ${item.runs}',
            subtitle:
                '${item.teamName} vs ${item.opponentName} · ${item.sixes} sixes',
            date: item.date,
            weight: 3,
            matchId: item.matchId,
          ),
        );
      }
      if (item.sixes >= 3) {
        moments.add(
          _Moment(
            icon: Icons.sports_cricket_rounded,
            title: '${item.sixes} sixes in an innings',
            subtitle: '${item.teamName} vs ${item.opponentName}',
            date: item.date,
            weight: 2,
            matchId: item.matchId,
          ),
        );
      }
      if (item.fours >= 5) {
        moments.add(
          _Moment(
            icon: Icons.swap_horiz_rounded,
            title: '${item.fours} fours in an innings',
            subtitle: '${item.teamName} vs ${item.opponentName}',
            date: item.date,
            weight: 1,
            matchId: item.matchId,
          ),
        );
      }
    }
    for (final item in _career.bowling.recent) {
      if (item.wickets < 3) continue;
      moments.add(
        _Moment(
          icon: Icons.sports_baseball_rounded,
          title: '${item.wickets} wickets for ${item.runs}',
          subtitle:
              '${item.teamName} vs ${item.opponentName} · ${item.oversText} overs',
          date: item.date,
          weight: item.wickets >= 5 ? 4 : 3,
          matchId: item.matchId,
        ),
      );
    }
    moments.sort((a, b) {
      final w = b.weight.compareTo(a.weight);
      if (w != 0) return w;
      return (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0));
    });

    if (moments.isEmpty && _clips.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: const [
          EmptyState(
            icon: Icons.movie_filter_outlined,
            title: 'No highlights yet',
            body:
                'Clips from match videos, fifties, big hits and wicket hauls '
                'collect here.',
          ),
        ],
      );
    }

    final videos = [
      if (_clips.isNotEmpty) const SectionHeader(title: 'Videos'),
      for (final clip in _clips)
        HighlightCard(
          highlight: clip,
          onTap: () => _open(
            HighlightScreen(
              matchId: clip.matchId,
              highlight: clip,
              queue: _clips,
            ),
          ),
        ),
      if (_clips.isNotEmpty && moments.isNotEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: SectionHeader(title: 'From the scorecards'),
        ),
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      itemCount: videos.length + moments.length,
      itemBuilder: (context, index) {
        if (index < videos.length) return videos[index];
        final moment = moments[index - videos.length];
        final scheme = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _open(MatchCenterScreen(matchId: moment.matchId)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.neonSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(moment.icon, size: 19, color: AppTheme.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          moment.title,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          moment.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (moment.date != null)
                    Text(
                      _shortDate(moment.date),
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------ teams
  Widget _teamsTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ids = _myTeamIds;
    final teams = ids.map((id) => _teams[id]).whereType<Team>().toList()
      ..sort(
        (a, b) => b.createdAt != null && a.createdAt != null
            ? b.createdAt!.compareTo(a.createdAt!)
            : a.name.compareTo(b.name),
      );

    if (teams.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          EmptyState(
            icon: Icons.groups_2_outlined,
            title: 'No teams yet',
            body: _own
                ? 'Teams appear here once you are in their squad.'
                : 'Teams appear here once this player is in their squad.',
          ),
        ],
      );
    }

    final matches = _myMatches;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        for (final team in teams)
          Builder(
            builder: (context) {
              final teamMatches = matches
                  .where(
                    (m) =>
                        (m.teamAId == team.id || m.teamBId == team.id) &&
                        m.status == MatchStatus.completed,
                  )
                  .toList();
              final won = teamMatches
                  .where((m) => _career.winners[m.id] == team.id)
                  .length;
              final lost = teamMatches
                  .where(
                    (m) =>
                        _career.winners[m.id] != null &&
                        _career.winners[m.id] != team.id,
                  )
                  .length;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _open(TeamDetailScreen(team: team)),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          TeamBadge(team: team, size: 46),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  team.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  team.createdAt == null
                                      ? 'Cricket team'
                                      : 'Since ${_dayLabel(team.createdAt!)}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Played ${teamMatches.length}  ·  Won $won  ·  Lost $lost',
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
                ),
              );
            },
          ),
      ],
    );
  }

  // ------------------------------------------------------------ connections
  Widget _connectionsPane(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _connectionsTab == 0 ? _following : _followers;
    final count = _connectionsTab == 0 ? _followingCount : _followerCount;
    final userId = _own
        ? AppScope.of(context).userId
        : _other!.user?.id ?? '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _ConnectionTab(
                label: 'Following',
                count: _followingCount,
                selected: _connectionsTab == 0,
                onTap: () => setState(() => _connectionsTab = 0),
              ),
              const SizedBox(width: 8),
              _ConnectionTab(
                label: 'Followers',
                count: _followerCount,
                selected: _connectionsTab == 1,
                onTap: () => setState(() => _connectionsTab = 1),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (items.isEmpty)
          EmptyState(
            icon: Icons.people_outline_rounded,
            title: _connectionsTab == 0
                ? 'Not following anyone yet'
                : 'No followers yet',
            body: !_own
                ? _other!.user == null
                      ? '$_name has not joined ActiScore with this player yet.'
                      : 'New connections appear here.'
                : _connectionsTab == 0
                ? 'Find players in Discover and follow them.'
                : 'Share your profile link to grow your cricket circle.',
            action: _own
                ? FilledButton.icon(
                    onPressed: () => _open(const DiscoverScreen()),
                    icon: const Icon(Icons.explore_outlined),
                    label: const Text('Open Discover'),
                  )
                : null,
          )
        else
          for (final user in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _openConnection(user),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        PersonAvatar(
                          name: user.name,
                          url: user.avatarUrl,
                          radius: 21,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.name,
                                maxLines: 2,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                [
                                  if (user.role.isNotEmpty) user.role,
                                  if (user.city.isNotEmpty) user.city,
                                  '@${user.username}',
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Somebody else's list: follow on the person's own page.
                        if (!_own)
                          const SizedBox.shrink()
                        else if (_connectionsTab == 0)
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _toggleFollow(user),
                            child: Text(
                              user.isFollowing ? 'Following' : 'Follow',
                              style: const TextStyle(fontSize: 11),
                            ),
                          )
                        else
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _toggleFollowBack(user),
                            child: Text(
                              user.isFollowing ? 'Following' : 'Follow back',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        // Only the first ones are loaded with this page.
        if (count > items.length && items.isNotEmpty)
          Center(
            child: TextButton(
              onPressed: () => _open(
                ConnectionsScreen(
                  userId: userId,
                  token: AppScope.of(context).session?.token,
                  initialTab: _connectionsTab == 0 ? 1 : 0,
                ),
              ),
              child: Text('See all $count'),
            ),
          ),
      ],
    );
  }

  Future<void> _toggleFollowBack(DiscoveryUser user) async {
    final token = AppScope.of(context).session?.token;
    if (token == null) return;
    final wasFollowing = user.isFollowing;
    final updated = user.copyWith(isFollowing: !wasFollowing);
    final before = _following;
    setState(() {
      _countFollowing(wasFollowing ? -1 : 1);
      _followers = [
        for (final item in _followers)
          if (item.id == user.id) updated else item,
      ];
      _following = wasFollowing
          ? _following.where((item) => item.id != user.id).toList()
          : [
              updated,
              for (final item in _following)
                if (item.id != user.id) item,
            ];
    });
    try {
      if (wasFollowing) {
        await _api.unfollow(token, user.id);
      } else {
        await _api.follow(token, user.id);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _followers = [
          for (final item in _followers)
            if (item.id == user.id) user else item,
        ];
        _following = before;
        _countFollowing(wasFollowing ? 1 : -1);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is DiscoveryApiException
                ? error.message
                : 'Could not update this follow.',
          ),
        ),
      );
    }
  }

  void _openConnection(DiscoveryUser user) {
    final token = AppScope.of(context).session?.token;
    if (token == null) return;
    _open(DiscoveryProfileScreen(initial: user, token: token));
  }

  // ---------------------------------------------------------------- profile
  Widget _profileTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final years = _yearsOf(_career.recent.map((item) => item.date));
    int inningsIn(int year) => _career.recent
        .where((item) => item.date?.toLocal().year == year)
        .length;
    final galleries = _other?.galleries ?? galleriesOf(_profile['galleries']);
    final edit = _own ? _editProfile : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Details')),
            if (_own)
              TextButton.icon(
                onPressed: _editProfile,
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: const Text('Edit', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            children: [
              _DetailRow(label: 'Location', value: _city, onTap: edit),
              _DetailRow(label: 'Playing role', value: _role, onTap: edit),
              _DetailRow(
                label: 'Batting style',
                value: _battingStyle,
                onTap: edit,
              ),
              _DetailRow(
                label: 'Bowling style',
                value: _bowlingStyle,
                last: !_own,
                onTap: edit,
              ),
              if (_own)
                _DetailRow(
                  label: 'Scorer player',
                  value: _career.linkedPlayerName,
                  last: true,
                  onTap: _linkPlayer,
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeader(title: 'Innings by year'),
        const SizedBox(height: 8),
        if (years.isEmpty)
          Text(
            'No innings recorded yet.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          )
        else
          // Below the tabs, so that it can open another one.
          Builder(
            builder: (context) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final year in years)
                  ActionChip(
                    label: Text('$year · ${inningsIn(year)}'),
                    tooltip: 'Show the innings of $year',
                    avatar: const Icon(Icons.calendar_today_outlined, size: 13),
                    onPressed: () {
                      setState(() {
                        _inningsFilter = 0;
                        _inningsListing = (year: year, oldestFirst: false);
                        _allInnings = true;
                      });
                      DefaultTabController.of(context)
                          .animateTo(CricketProfileTab.stats.index);
                    },
                  ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        if (galleries.isNotEmpty)
          for (final gallery in galleries)
            GallerySection(
              key: ValueKey(gallery.id),
              tournamentId: gallery.id,
              tournamentName: gallery.name,
              title: 'Photos · ${gallery.name}',
            )
        else ...[
        const SectionHeader(title: 'Gallery'),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.border),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.photo_library_outlined,
                size: 26,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Text(
                _own
                    ? 'Photos of the tournaments you play in appear here, once '
                          'their organiser has added them.'
                    : 'No photos of the tournaments of this player yet.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        ],
      ],
    );
  }

  // ----------------------------------------------------------------- helpers
  String _shortDate(DateTime? date) {
    if (date == null) return '';
    return _dayLabel(date);
  }

  String _dayLabel(DateTime date) {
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
    final local = date.toLocal();
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }
}

// ------------------------------------------------------------------ widgets

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.text, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: onTap == null ? 9 : 12,
            vertical: onTap == null ? 4 : 8,
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: onTap == null
                  ? scheme.onSurfaceVariant
                  : AppTheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Which year of a list is shown, and in which order.
typedef _Listing = ({int? year, bool oldestFirst});

const _Listing _everything = (year: null, oldestFirst: false);

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.labels,
    required this.selected,
    required this.onSelected,
    required this.years,
    required this.listing,
    required this.onListing,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// The years there is something of.
  final List<int> years;
  final _Listing listing;
  final ValueChanged<_Listing> onListing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (:year, :oldestFirst) = listing;
    PopupMenuItem<_Listing> item(String text, _Listing value) =>
        CheckedPopupMenuItem(
          value: value,
          checked: value == listing,
          child: Text(text),
        );
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    GestureDetector(
                      onTap: () => onSelected(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: selected == i
                              ? scheme.surfaceContainerHighest
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          labels[i],
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: selected == i
                                ? AppTheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (year != null)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(
              '$year',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.primary,
              ),
            ),
          ),
        PopupMenuButton<_Listing>(
          tooltip: 'Sort and year',
          onSelected: onListing,
          icon: Icon(
            Icons.tune_rounded,
            size: 19,
            color: listing == _everything
                ? scheme.onSurfaceVariant
                : AppTheme.primary,
          ),
          itemBuilder: (_) => [
            item('Newest first', (year: year, oldestFirst: false)),
            item('Oldest first', (year: year, oldestFirst: true)),
            if (years.isNotEmpty) const PopupMenuDivider(),
            if (years.isNotEmpty)
              item('All years', (year: null, oldestFirst: oldestFirst)),
            for (final one in years)
              item('$one', (year: one, oldestFirst: oldestFirst)),
          ],
        ),
      ],
    );
  }
}

class _ProfileMatchCard extends StatelessWidget {
  const _ProfileMatchCard({
    required this.match,
    required this.teamA,
    required this.teamB,
    required this.scores,
    required this.matchLabel,
    required this.onTap,
  });

  final Match match;
  final Team? teamA;
  final Team? teamB;

  /// One for each innings, oldest first.
  final List<LiveScore> scores;
  final String matchLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isLive = match.status == MatchStatus.live;
    final isResult = match.status == MatchStatus.completed;
    final meta = [
      _dateLabel(match.createdAt),
      '${match.overs} Ov',
      if (match.venue.isNotEmpty) match.venue,
    ].where((part) => part.isNotEmpty).join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      matchLabel,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isLive)
                    Pill(text: 'LIVE', color: AppColors.red, dot: true)
                  else if (isResult)
                    Pill(text: 'RESULT', color: AppColors.green)
                  else
                    Pill(text: 'UPCOMING', color: AppColors.grey),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              _teamLine(context, teamA),
              const SizedBox(height: 6),
              _teamLine(context, teamB),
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

  Widget _teamLine(BuildContext context, Team? team) {
    final scheme = Theme.of(context).colorScheme;
    final score = scores
        .where((score) => score.battingTeamId == team?.id)
        .firstOrNull;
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
        if (score != null)
          Text.rich(
            TextSpan(
              text: score.text,
              children: [
                TextSpan(
                  text: '  (${score.overs})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: scheme.onSurface,
            ),
          ),
      ],
    );
  }

  String _dateLabel(DateTime? date) {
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

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.value,
    required this.label,
    this.highlight = false,
  });

  final String value;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.2,
              color: highlight ? AppTheme.primary : scheme.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _InningsRow extends StatelessWidget {
  const _InningsRow({required this.item, required this.onTap});

  final CareerInnings item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 54,
              child: Text(
                '${item.scoreText} (${item.balls})',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: item.runs >= 50 ? AppTheme.primary : scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${item.teamName} vs ${item.opponentName}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${item.matchOvers}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(width: 10),
            Text(
              item.date == null ? '' : _short(item.date!),
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  String _short(DateTime date) {
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year % 100}';
  }
}

/// One of the best performances, framed.
class _AwardCard extends StatelessWidget {
  const _AwardCard({
    required this.title,
    required this.kind,
    required this.main,
    required this.side,
    required this.figures,
    required this.match,
    required this.about,
    required this.accent,
    required this.onTap,
    required this.onShare,
  });

  final String title;

  /// "Batting" or "Bowling".
  final String kind;
  final String main;
  final String side;

  /// Like (4, "6s").
  final List<(String, String)> figures;
  final String match;
  final String about;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = TextStyle(fontSize: 11, color: scheme.onSurfaceVariant);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: 0.22),
                scheme.surfaceContainer,
                scheme.surfaceContainer,
              ],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Share',
                    onPressed: onShare,
                    icon: Icon(Icons.share_outlined, size: 18, color: accent),
                  ),
                ],
              ),
              Text(
                kind,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text.rich(
                    TextSpan(
                      text: main,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                      children: [TextSpan(text: ' $side', style: quiet)],
                    ),
                  ),
                  for (final (value, label) in figures)
                    Text.rich(
                      TextSpan(
                        text: value,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                        children: [TextSpan(text: ' $label', style: quiet)],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                match,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (about.isNotEmpty)
                Text(
                  about,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: quiet,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BadgeGroup extends StatelessWidget {
  const _BadgeGroup({
    required this.title,
    required this.value,
    required this.thresholds,
    required this.unit,
    required this.color,
  });

  final String title;
  final int value;
  final List<int> thresholds;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final unlocked = thresholds.where((t) => value >= t).toList();
    final next = thresholds.where((t) => value < t).firstOrNull;
    final visible = <int>[
      ...unlocked.reversed.take(2).toList().reversed,
      ...thresholds.where((t) => value < t).take(next == null ? 0 : 1),
    ];
    final slots = visible.isEmpty ? thresholds.take(3).toList() : visible;
    final progress = next == null ? 1.0 : (value / next).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$title · ${unlocked.length}/${thresholds.length}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '$value $unit',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final target in slots) ...[
                _Badge(
                  target: target,
                  unlocked: value >= target,
                  progress: value >= target ? 1 : progress,
                  color: color,
                ),
                const SizedBox(width: 12),
              ],
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: scheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${next - value} $unit to unlock $next',
              style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.target,
    required this.unlocked,
    required this.progress,
    required this.color,
  });

  final int target;
  final bool unlocked;
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ring = unlocked ? color : scheme.surfaceContainerHighest;
    return SizedBox(
      width: 62,
      height: 62,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 62,
            height: 62,
            child: CircularProgressIndicator(
              value: unlocked ? 1 : progress,
              strokeWidth: 4,
              backgroundColor: scheme.surfaceContainerHigh,
              valueColor: AlwaysStoppedAnimation(ring),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                unlocked
                    ? Icons.emoji_events_rounded
                    : Icons.lock_outline_rounded,
                size: 16,
                color: unlocked ? color : scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 1),
              Text(
                _short(target),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: unlocked ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _short(int target) {
    if (target >= 1000) {
      final k = target ~/ 1000;
      return '${k}k';
    }
    return '$target';
  }
}

class _ConnectionTab extends StatelessWidget {
  const _ConnectionTab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.neonSoft
              : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? AppTheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.last = false,
    this.onTap,
  });

  final String label;
  final String value;
  final bool last;

  /// Changes it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 118,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  value.isNotEmpty
                      ? value
                      : onTap == null
                      ? 'Not set'
                      : 'Add',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: value.isNotEmpty
                        ? scheme.onSurface
                        : onTap == null
                        ? scheme.onSurfaceVariant
                        : AppTheme.primary,
                  ),
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
          ),
        ),
        if (!last) Divider(height: 1, color: AppTheme.border),
      ],
    );
  }
}

class _Moment {
  const _Moment({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.date,
    required this.weight,
    required this.matchId,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final DateTime? date;
  final int weight;
  final String matchId;
}
