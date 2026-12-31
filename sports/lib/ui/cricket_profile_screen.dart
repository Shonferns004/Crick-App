import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/shared_link.dart';
import '../data/cricket_career.dart';
import '../data/badge_api.dart';
import '../data/discovery_api.dart';
import '../data/models.dart';
import '../data/player_api.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'change_photo.dart';
import 'dispose_on_close.dart';
import 'discover_screen.dart';
import 'achievement_badge.dart';
import 'person_avatar.dart';
import 'player_card.dart';
import 'player_performance_screen.dart';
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
  Map<String, LiveScore> _scores = {};
  List<DiscoveryUser> _following = [];
  List<DiscoveryUser> _followers = [];
  List<AwardedBadge> _badges = [];

  bool _loading = true;
  bool _started = false;
  String? _error;
  int _matchFilter = 0;
  int _inningsFilter = 0;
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
        repo.getMatches(),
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
          await CricketCareer.build(
            repo: repo,
            playerId: profile['playerId']?.toString(),
            samePerson: other?.playerIds ?? const {},
            fallbackName: profile['name']?.toString() ?? app.userName,
          );

      final reader = LiveScoreReader(repo);
      final scores = <String, LiveScore>{};
      for (final match in matches) {
        if (match.status == MatchStatus.live) {
          final score = await reader.of(match);
          if (score != null) scores[match.id] = score;
        }
      }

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

  String get _name {
    final remote = _profile['name']?.toString() ?? '';
    if (remote.isNotEmpty) return remote;
    return AppScope.of(context).userName;
  }

  String get _username => _profile['username']?.toString() ?? '';

  String get _avatarUrl => _profile['avatarUrl']?.toString() ?? '';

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

  String get _profileLink {
    final handle = _username.isEmpty
        ? Uri.encodeComponent(_name.trim().toLowerCase())
        : _username;
    return publicLink('/p/$handle');
  }

  Future<void> _share() async {
    await Clipboard.setData(ClipboardData(text: _profileLink));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Profile link copied')));
  }

  Future<void> _showQr() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your profile link',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Share this link so scorers and teammates can find your profile.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(sheetContext).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SelectableText(
                  _profileLink,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: _profileLink));
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Profile link copied')),
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy link'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _changePhoto() async {
    if (await changeProfilePhoto(context) && mounted) await _load();
  }

  Future<void> _editProfile() async {
    final token = AppScope.of(context).session?.token;
    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to edit your profile.')),
      );
      return;
    }
    final name = TextEditingController(text: _name);
    final city = TextEditingController(text: _city);
    final bio = TextEditingController(text: _profile['bio']?.toString() ?? '');
    const roles = [
      'Batter',
      'Bowler',
      'All-rounder',
      'Wicket-keeper batter',
      'Wicket-keeper',
    ];
    const battingStyles = ['Right-handed', 'Left-handed'];
    const bowlingStyles = [
      'Right-arm fast',
      'Right-arm medium',
      'Right-arm off-spin',
      'Right-arm leg-spin',
      'Left-arm fast',
      'Left-arm medium',
      'Left-arm orthodox',
      'Left-arm wrist-spin',
      'None',
    ];
    var role = roles.contains(_role) ? _role : '';
    var batting = battingStyles.contains(_battingStyle) ? _battingStyle : '';
    var bowling = bowlingStyles.contains(_bowlingStyle) ? _bowlingStyle : '';
    var playerId = _profile['playerId']?.toString() ?? '';
    final players = _players.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: DisposeOnClose(
          notifiers: [name, city, bio],
          child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: StatefulBuilder(
            builder: (sheetContext, setSheetState) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Edit cricket profile',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Display name'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: city,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Location'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: role.isEmpty ? null : role,
                    decoration: const InputDecoration(labelText: 'Playing role'),
                    items: [
                      for (final value in roles)
                        DropdownMenuItem(value: value, child: Text(value)),
                    ],
                    onChanged: (value) => setSheetState(() => role = value ?? ''),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: batting.isEmpty ? null : batting,
                    decoration: const InputDecoration(labelText: 'Batting style'),
                    items: [
                      for (final value in battingStyles)
                        DropdownMenuItem(value: value, child: Text(value)),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => batting = value ?? ''),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: bowling.isEmpty ? null : bowling,
                    decoration: const InputDecoration(labelText: 'Bowling style'),
                    items: [
                      for (final value in bowlingStyles)
                        DropdownMenuItem(value: value, child: Text(value)),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => bowling = value ?? ''),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: playerId.isEmpty ? null : playerId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Scorer player',
                      helperText: 'Links match scorecards to your account',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Not linked'),
                      ),
                      for (final player in players)
                        DropdownMenuItem(
                          value: player.id,
                          child: Text(
                            player.teamId == null
                                ? player.name
                                : '${player.name} · ${_teams[player.teamId]?.shortName ?? ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => playerId = value ?? ''),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bio,
                    maxLines: 2,
                    maxLength: 280,
                    decoration: const InputDecoration(labelText: 'Cricket bio'),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(sheetContext, true),
                          child: const Text('Save'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      ),
    );

    if (saved == true) {
      try {
        await _api.updateCricketProfile(token, {
          'name': name.text.trim(),
          'city': city.text.trim(),
          'bio': bio.text.trim(),
          'playingRole': role,
          'battingStyle': batting,
          'bowlingStyle': bowling,
          'playerId': playerId,
        });
        if (mounted) {
          await _load();
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Profile updated')));
          }
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                error is DiscoveryApiException
                    ? error.message
                    : 'Could not save your profile.',
              ),
            ),
          );
        }
      }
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
    });
    try {
      if (wasFollowing) {
        await _api.unfollow(token, user.id);
      } else {
        await _api.follow(token, user.id);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _following[index] = user);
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
              expandedHeight: _own ? 208 : 300,
              backgroundColor: AppTheme.bg,
              title: _own || !innerScrolled
                  ? null
                  : Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis),
              leading: _own
                  ? IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    )
                  : Center(
                      child: PhotoButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
              actions: [
                if (_own) ...[
                  IconButton(
                    tooltip: 'Edit profile',
                    onPressed: _editProfile,
                    icon: const Icon(Icons.photo_camera_outlined),
                  ),
                  IconButton(
                    tooltip: 'Profile link',
                    onPressed: _showQr,
                    icon: const Icon(Icons.qr_code_2_rounded),
                  ),
                  IconButton(
                    tooltip: 'Share profile',
                    onPressed: _share,
                    icon: const Icon(Icons.ios_share_rounded),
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
                collapseMode: CollapseMode.parallax,
                background: _own
                    ? const _CoverBanner()
                    : PlayerPhoto(name: _name, url: _avatarUrl),
              ),
            ),
            SliverToBoxAdapter(
              child: _own ? _identity(context) : _playerIdentity(),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabBarDelegate(
                TabBar(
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
                height: 46,
              ),
            ),
          ],
          body: TabBarView(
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
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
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
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              InkWell(
                customBorder: const CircleBorder(),
                onTap: _own ? _changePhoto : null,
                child: Stack(
                  children: [
                    _avatar(radius: 38),
                    if (_own)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColors.neon,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.iosBg,
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.photo_camera_rounded,
                            size: 12,
                            color: AppColors.onNeon,
                            semanticLabel: 'Change profile picture',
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
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _name.isEmpty ? 'Your name' : _name,
                            maxLines: 2,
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
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (skills.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final skill in skills) _MetaPill(text: skill)],
            ),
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
                  onPressed: () => _open(const PlayerPerformanceScreen()),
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

  Widget _avatar({required double radius}) => PersonAvatar(
    name: _name,
    url: _avatarUrl,
    radius: radius,
    animate: true,
  );

  // ---------------------------------------------------------------- matches
  Widget _matchesTab(BuildContext context) {
    final matches = _myMatches;
    final filtered = matches.where((match) {
      return switch (_matchFilter) {
        1 => match.status == MatchStatus.live,
        2 => match.status == MatchStatus.completed,
        _ => true,
      };
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _FilterRow(
          labels: const ['All', 'Live', 'Results'],
          selected: _matchFilter,
          onSelected: (value) => setState(() => _matchFilter = value),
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
                    onPressed: _editProfile,
                    icon: const Icon(Icons.link_rounded),
                    label: Text(
                      _career.isLinked ? 'Edit profile' : 'Link player',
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
          for (final match in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ProfileMatchCard(
                match: match,
                teamA: _teams[match.teamAId],
                teamB: _teams[match.teamBId],
                score: _scores[match.id],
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
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        if (_own) ...[_insightCard(scheme), const SizedBox(height: 12)],
        _FilterRow(
          labels: const ['All innings', 'Won', 'Lost'],
          selected: _inningsFilter,
          onSelected: (value) => setState(() => _inningsFilter = value),
        ),
        const SizedBox(height: 14),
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
                        highlight: rows[j].$1 == 'Runs',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        const SectionHeader(title: 'Recent innings'),
        const SizedBox(height: 6),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              career.isLinked
                  ? 'No innings recorded yet.'
                  : 'Link a scorer player to build your innings list.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          )
        else
          for (final item in filtered.take(12))
            _InningsRow(
              item: item,
              onTap: () {
                _open(MatchCenterScreen(matchId: item.matchId));
              },
            ),
      ],
    );
  }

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
    final bestInnings = [..._career.recent]
      ..removeWhere((item) => item.runs < 25);
    bestInnings.sort((a, b) => b.runs.compareTo(a.runs));
    final scheme = Theme.of(context).colorScheme;
    const titles = ['Best innings', 'Second best', 'Third best'];

    if (bestInnings.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          EmptyState(
            icon: Icons.emoji_events_outlined,
            title: 'No trophies yet',
            body: _own
                ? 'Score 25 or more in an innings and the knock is framed here.'
                : 'Innings of 25 runs or more are framed here.',
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        for (var i = 0; i < math.min(3, bestInnings.length); i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _AwardCard(
              title: titles[i],
              innings: bestInnings[i],
              accent: switch (i) {
                0 => AppColors.teal,
                1 => AppColors.red,
                _ => AppColors.amber,
              },
              onTap: () =>
                  _open(MatchCenterScreen(matchId: bestInnings[i].matchId)),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          'Trophies are the three best knocks the ball log can verify. '
          'Team awards come from the scorer, not votes.',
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
          action: _own
              ? TextButton(
                  onPressed: _editProfile,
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
    moments.sort((a, b) {
      final w = b.weight.compareTo(a.weight);
      if (w != 0) return w;
      return (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0));
    });

    if (moments.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: const [
          EmptyState(
            icon: Icons.movie_filter_outlined,
            title: 'No highlights yet',
            body: 'Fifties, hundreds and big hits from the scorecards collect here.',
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      itemCount: moments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final moment = moments[index];
        final scheme = Theme.of(context).colorScheme;
        return Material(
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
      ],
    );
  }

  Future<void> _toggleFollowBack(DiscoveryUser user) async {
    final token = AppScope.of(context).session?.token;
    if (token == null) return;
    final wasFollowing = user.isFollowing;
    final updated = user.copyWith(isFollowing: !wasFollowing);
    setState(() {
      _followers = [
        for (final item in _followers)
          if (item.id == user.id) updated else item,
      ];
      _following = wasFollowing
          ? _following.where((item) => item.id != user.id).toList()
          : [updated, ..._following];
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
        _following.removeWhere((item) => item.id == user.id);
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
    final years =
        _career.recent
            .map((item) => item.date?.year)
            .whereType<int>()
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));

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
              _DetailRow(label: 'Location', value: _city),
              _DetailRow(label: 'Playing role', value: _role),
              _DetailRow(label: 'Batting style', value: _battingStyle),
              _DetailRow(
                label: 'Bowling style',
                value: _bowlingStyle,
                last: !_own,
              ),
              if (_own)
                _DetailRow(
                  label: 'Scorer player',
                  value: _career.linkedPlayerName,
                  last: true,
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeader(title: 'Innings of'),
        const SizedBox(height: 8),
        if (years.isEmpty)
          Text(
            'No innings recorded yet.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final year in years)
                Chip(
                  label: Text('$year'),
                  avatar: const Icon(Icons.calendar_today_outlined, size: 13),
                ),
            ],
          ),
        const SizedBox(height: 20),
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
                    ? 'Match photos appear here after uploads are enabled.'
                    : 'Player match media not found.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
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

class _CoverBanner extends StatelessWidget {
  const _CoverBanner();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: Appearance.palette.isDark
                  ? [
                      Color.lerp(const Color(0xFF101512), AppColors.neon, 0.14)!,
                      const Color(0xFF0F1512),
                      const Color(0xFF1D1D1D),
                    ]
                  : [
                      Color.lerp(AppColors.iosCard, AppColors.neon, 0.38)!,
                      Color.lerp(AppColors.iosCard, AppColors.neon, 0.2)!,
                      AppColors.iosCardElevated,
                    ],
            ),
          ),
        ),
        CustomPaint(painter: _PitchPainter()),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                AppTheme.bg,
                AppTheme.bg.withValues(alpha: 0.5),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Quiet pitch geometry instead of a stock cricket photo.
class _PitchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final fill = Paint()..color = Colors.white.withValues(alpha: 0.035);

    final centre = Offset(size.width * 0.78, size.height * 0.32);
    canvas.drawCircle(centre, size.height * 0.32, line);
    canvas.drawCircle(centre, size.height * 0.17, fill);
    canvas.drawCircle(
      Offset(size.width * 0.12, size.height * 0.72),
      size.height * 0.26,
      line,
    );
    final crease = Path()
      ..moveTo(size.width * 0.42, size.height)
      ..lineTo(size.width * 0.52, size.height * 0.4);
    canvas.drawPath(crease, line);
    final crease2 = Path()
      ..moveTo(size.width * 0.58, size.height)
      ..lineTo(size.width * 0.66, size.height * 0.45);
    canvas.drawPath(crease2, line);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  _TabBarDelegate(this.tabBar, {required this.height});

  final TabBar tabBar;
  final double height;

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
      color: AppTheme.bg,
      child: Align(alignment: Alignment.centerLeft, child: tabBar),
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarDelegate oldDelegate) =>
      oldDelegate.height != height;
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
        const SizedBox(width: 8),
        Icon(Icons.tune_rounded, size: 16, color: scheme.onSurfaceVariant),
      ],
    );
  }
}

class _ProfileMatchCard extends StatelessWidget {
  const _ProfileMatchCard({
    required this.match,
    required this.teamA,
    required this.teamB,
    required this.score,
    required this.matchLabel,
    required this.onTap,
  });

  final Match match;
  final Team? teamA;
  final Team? teamB;
  final LiveScore? score;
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
              _teamLine(
                context,
                teamA,
                score != null && score!.battingTeamId == teamA?.id
                    ? score!.text
                    : null,
              ),
              const SizedBox(height: 6),
              _teamLine(
                context,
                teamB,
                score != null && score!.battingTeamId == teamB?.id
                    ? score!.text
                    : null,
              ),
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

  Widget _teamLine(BuildContext context, Team? team, String? scoreText) {
    final scheme = Theme.of(context).colorScheme;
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
        if (scoreText != null)
          Text(
            scoreText,
            style: TextStyle(
              fontSize: 12.5,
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

class _AwardCard extends StatelessWidget {
  const _AwardCard({
    required this.title,
    required this.innings,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final CareerInnings innings;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                  Icon(Icons.share_outlined, size: 15, color: accent),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Batting',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    '${innings.runs}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    ' (${innings.balls})',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  _figure(context, '${innings.fours}', '4s'),
                  const SizedBox(width: 10),
                  _figure(context, '${innings.sixes}', '6s'),
                  const SizedBox(width: 10),
                  _figure(context, innings.strikeRateText, 'SR'),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '${innings.teamName} vs ${innings.opponentName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                [
                  if (innings.tournament.isNotEmpty) innings.tournament,
                  if (innings.date != null) _date(innings.date!),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _figure(BuildContext context, String value, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(fontSize: 9, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  String _date(DateTime date) {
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
    return '${local.day} ${months[local.month - 1]} ${local.year}';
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
  });

  final String label;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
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
                  value.isEmpty ? 'Not set' : value,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: value.isEmpty
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                  ),
                ),
              ),
            ],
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
