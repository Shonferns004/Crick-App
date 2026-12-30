import 'dart:async';

import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../data/phone_contacts.dart';
import '../data/shared_link.dart';
import '../state/app_state.dart';
import 'connections_screen.dart';
import 'discovery_settings_screen.dart';
import 'groups_screen.dart';
import 'share_sheet.dart';
import 'skeletons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Find cricketers: from the phone's contacts, by name, or by suggestion.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    this.startWithContacts = false,
    this.contacts = const PhoneContacts(),
  });

  final bool startWithContacts;
  final PhoneContacts contacts;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  static const _categories = <(String, String)>[
    ('for-you', 'For You'),
    ('people-you-may-know', 'May Know'),
    ('cricket-fans', 'Fans'),
    ('players', 'Players'),
    ('creators', 'Creators'),
    ('communities', 'Communities'),
    ('match-interest', 'Match Interest'),
    ('trending', 'Trending'),
  ];

  final _search = TextEditingController();
  final _api = DiscoveryApi();
  Timer? _debounce;
  String _query = '';
  int _refreshTick = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() => _query = value.trim());
    });
  }

  void _openProfile(String? token, DiscoveryUser user) {
    if (token != null) {
      _api.recordEvent(
        token,
        'profile_opened',
        targetUserId: user.id,
        category: 'discovery',
      );
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DiscoveryProfileScreen(initial: user, token: token),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final token = AppScope.of(context).session?.token;
    final searching = _query.isNotEmpty;
    final contacts = widget.contacts.supported;
    return DefaultTabController(
      length: _categories.length + (contacts ? 1 : 0),
      initialIndex: contacts && !widget.startWithContacts ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Find cricketers'),
          actions: [
            IconButton(
              tooltip: 'Cricket communities',
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const GroupsScreen())),
              icon: const Icon(Icons.groups_outlined),
            ),
            IconButton(
              tooltip: 'Refresh recommendations',
              onPressed: () {
                if (token != null) {
                  _api.refresh(token).catchError((_) {});
                }
                setState(() => _refreshTick++);
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: TextField(
                controller: _search,
                onChanged: _onSearch,
                decoration: InputDecoration(
                  hintText: 'Search players, teams, roles or city',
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
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _search.clear();
                            _onSearch('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            if (!searching)
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  if (contacts) const Tab(text: 'Contacts'),
                  for (final category in _categories) Tab(text: category.$2),
                ],
              ),
            Expanded(
              child: searching
                  ? _DiscoveryList(
                      key: ValueKey('search-$_query-$_refreshTick'),
                      token: token,
                      category: 'for-you',
                      searchQuery: _query,
                      api: _api,
                      onOpen: (user) => _openProfile(token, user),
                      emptyTitle: 'No players found',
                      emptyBody: 'Try a name, team, role or city.',
                    )
                  : TabBarView(
                      children: [
                        if (contacts)
                          _ContactsTab(
                            token: token,
                            api: _api,
                            contacts: widget.contacts,
                            onOpen: (user) => _openProfile(token, user),
                          ),
                        for (final category in _categories)
                          _DiscoveryList(
                            key: ValueKey('${category.$1}-$_refreshTick'),
                            token: token,
                            category: category.$1,
                            api: _api,
                            onOpen: (user) => _openProfile(token, user),
                            onSetup: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const DiscoverySettingsScreen(),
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

/// People from the phone's contact list. Nothing is read before the button is
/// tapped, and every visit asks again.
class _ContactsTab extends StatefulWidget {
  const _ContactsTab({
    required this.token,
    required this.api,
    required this.contacts,
    required this.onOpen,
  });

  final String? token;
  final DiscoveryApi api;
  final PhoneContacts contacts;
  final ValueChanged<DiscoveryUser> onOpen;

  @override
  State<_ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends State<_ContactsTab>
    with AutomaticKeepAliveClientMixin {
  /// Null until the person has agreed.
  List<String>? _numbers;
  ContactsProblem? _problem;
  bool _reading = false;

  @override
  bool get wantKeepAlive => _numbers != null;

  Future<void> _find() async {
    setState(() {
      _reading = true;
      _problem = null;
    });
    try {
      final numbers = await widget.contacts.numbers();
      if (!mounted) return;
      setState(() => _numbers = numbers);
      updateKeepAlive();
    } on ContactsProblem catch (problem) {
      if (mounted) setState(() => _problem = problem);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _invite() => shareWithPhone(
    'I am on ActiScore for live cricket scores, tournaments and stats. '
    'Join me: ${publicLink('/')}',
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final token = widget.token;
    if (_numbers case final numbers? when token != null) {
      return _DiscoveryList(
        token: token,
        category: 'contacts',
        api: widget.api,
        onOpen: widget.onOpen,
        load: () async => numbers.isEmpty
            ? const DiscoveryPage(items: [], nextCursor: null)
            : await widget.api.contacts(token, numbers),
        header: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: const Icon(Icons.share_rounded, color: AppColors.teal),
          title: const Text('Invite friends to ActiScore'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _invite,
        ),
        emptyTitle: 'None of your contacts yet',
        emptyBody:
            'Nobody in your contact list can be found on ActiScore. Invite the ones you play with.',
        emptyAction: FilledButton.icon(
          onPressed: _invite,
          icon: const Icon(Icons.share_rounded),
          label: const Text('Invite friends'),
        ),
      );
    }
    return EmptyState(
      icon: Icons.contacts_rounded,
      title: 'Cricketers you know',
      body: switch (_problem) {
        null when token == null => 'Log in to find people from your contacts.',
        null =>
          'See which of your contacts are on ActiScore and follow them. '
              'Their phone numbers are sent to ActiScore for this search only. '
              'We do not save them, and names stay on your phone.',
        ContactsProblem.failed => 'Your contacts could not be read. Please try again.',
        _ => 'ActiScore may not read your contacts. You can also search by name above.',
      },
      action: token == null
          ? null
          : _problem == ContactsProblem.blocked
          ? FilledButton(
              onPressed: widget.contacts.openSettings,
              child: const Text('Open settings'),
            )
          : FilledButton(
              onPressed: _reading ? null : _find,
              child: Text(_reading ? 'Searching…' : 'Find my contacts'),
            ),
    );
  }
}

class _DiscoveryList extends StatefulWidget {
  const _DiscoveryList({
    super.key,
    required this.token,
    required this.category,
    required this.api,
    required this.onOpen,
    this.searchQuery,
    this.load,
    this.header,
    this.emptyAction,
    this.onSetup,
    this.emptyTitle = 'No suggestions yet',
    this.emptyBody = 'Add your cricket profile, teams and interests, or follow a few players to unlock better suggestions.',
  });

  final String? token;
  final String category;
  final DiscoveryApi api;
  final ValueChanged<DiscoveryUser> onOpen;
  final String? searchQuery;

  /// The people, when they are neither suggestions nor search results. They
  /// have no "not interested" button.
  final Future<DiscoveryPage> Function()? load;
  final Widget? header;
  final Widget? emptyAction;
  final VoidCallback? onSetup;
  final String emptyTitle;
  final String emptyBody;

  @override
  State<_DiscoveryList> createState() => _DiscoveryListState();
}

class _DiscoveryListState extends State<_DiscoveryList> {
  final _scroll = ScrollController();
  final Set<String> _busy = {};
  final Set<String> _removing = {};
  List<DiscoveryUser> _items = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(refresh: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) {
      _loadMore();
    }
  }

  Future<void> _load({required bool refresh}) async {
    final token = widget.token;
    if (token == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = widget.load != null
          ? await widget.load!()
          : widget.searchQuery != null
          ? await widget.api.search(token, widget.searchQuery!)
          : await widget.api.suggestions(
              token,
              category: widget.category,
              limit: 20,
            );
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _cursor = page.nextCursor;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is! DiscoveryApiException
            ? 'Could not load this list.'
            : error.statusCode == 404 && widget.load != null
            ? 'This opens with the next update of the ActiScore server.'
            : error.message;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _cursor == null || widget.token == null) {
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final page = widget.searchQuery != null
          ? await widget.api.search(
              widget.token!,
              widget.searchQuery!,
              cursor: _cursor,
            )
          : await widget.api.suggestions(
              widget.token!,
              category: widget.category,
              cursor: _cursor,
            );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _cursor = page.nextCursor;
      });
    } catch (_) {
      // Keep the current list; the next scroll retries.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _toggleFollow(DiscoveryUser user) async {
    final token = widget.token;
    if (token == null || _busy.contains(user.id)) return;
    final following = !user.isFollowing;
    final previous = user;
    _replace(
      user.copyWith(
        isFollowing: following,
        followerCount: user.followerCount + (following ? 1 : -1),
      ),
    );
    setState(() => _busy.add(user.id));
    widget.api.recordEvent(
      token,
      'follow_clicked',
      targetUserId: user.id,
      category: widget.category,
    );
    try {
      final status = following
          ? await widget.api.follow(token, user.id)
          : await widget.api.unfollow(token, user.id);
      _replace(
        user.copyWith(
          isFollowing: status.isFollowing,
          followerCount: status.followerCount,
          followingCount: status.followingCount,
        ),
      );
    } catch (error) {
      _replace(previous);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                error is DiscoveryApiException
                    ? error.message
                    : 'Could not update follow state.',
              ),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(user.id));
    }
  }

  void _replace(DiscoveryUser user) {
    if (!mounted) return;
    setState(() {
      final index = _items.indexWhere((item) => item.id == user.id);
      if (index >= 0) _items[index] = user;
    });
  }

  Future<void> _dismiss(DiscoveryUser user) async {
    final token = widget.token;
    if (token == null || _removing.contains(user.id)) return;
    final index = _items.indexWhere((item) => item.id == user.id);
    setState(() => _removing.add(user.id));
    final future = widget.api.dismiss(token, user.id);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;
    setState(() {
      _items.removeWhere((item) => item.id == user.id);
      _removing.remove(user.id);
    });
    try {
      await future;
      widget.api.recordEvent(
        token,
        'dismissed',
        targetUserId: user.id,
        category: widget.category,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        final insertAt = index.clamp(0, _items.length);
        _items.insert(insertAt, user);
      });
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              error is DiscoveryApiException
                  ? error.message
                  : 'Could not dismiss this suggestion.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const _DiscoverySkeleton();
    if (_error != null && _items.isEmpty) {
      return _DiscoveryError(
        message: _error!,
        onRetry: () => _load(refresh: true),
      );
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 70),
            EmptyState(
              icon: Icons.person_search_outlined,
              title: widget.emptyTitle,
              body: widget.emptyBody,
              action: widget.emptyAction ?? Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => _load(refresh: true),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Refresh'),
                  ),
                  if (widget.onSetup != null)
                    OutlinedButton.icon(
                      onPressed: widget.onSetup,
                      icon: const Icon(Icons.tune_rounded),
                      label: const Text('Complete profile'),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        itemCount: _items.length + _headers + (_loadingMore ? 1 : 0),
        itemBuilder: (context, position) {
          if (position < _headers) return widget.header;
          final index = position - _headers;
          if (index >= _items.length) {
            return const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final user = _items[index];
          return DiscoveryUserCard(
            key: ValueKey(user.id),
            user: user,
            busy: _busy.contains(user.id),
            removing: _removing.contains(user.id),
            onTap: () => widget.onOpen(user),
            onFollow: () => _toggleFollow(user),
            onDismiss: widget.load == null ? () => _dismiss(user) : null,
          );
        },
      ),
    );
  }

  int get _headers => widget.header == null ? 0 : 1;
}

class DiscoveryUserCard extends StatelessWidget {
  const DiscoveryUserCard({
    super.key,
    required this.user,
    required this.busy,
    required this.removing,
    required this.onTap,
    required this.onFollow,
    this.onDismiss,
  });

  final DiscoveryUser user;
  final bool busy;
  final bool removing;
  final VoidCallback onTap;
  final VoidCallback onFollow;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = user.name.isEmpty
        ? '?'
        : user.name.substring(0, 1).toUpperCase();
    final meta = [
      if (user.role.isNotEmpty) user.role,
      if (user.teamName.isNotEmpty) user.teamName,
      if (user.city.isNotEmpty) user.city,
    ].join(' · ');
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeInOut,
      opacity: removing ? 0 : 1,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        scale: removing ? 0.96 : 1,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 25,
                          backgroundColor: scheme.primary.withValues(
                            alpha: 0.15,
                          ),
                          backgroundImage: user.avatarUrl.isEmpty
                              ? null
                              : NetworkImage(user.avatarUrl),
                          child: user.avatarUrl.isEmpty
                              ? Text(
                                  initial,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: scheme.primary,
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      user.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (user.accountType != 'player') ...[
                                    const SizedBox(width: 6),
                                    _MiniBadge(
                                      text: user.accountType.toUpperCase(),
                                      color: AppColors.teal,
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                meta.isEmpty ? '@${user.username}' : meta,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (onDismiss != null)
                          IconButton(
                            tooltip: 'Dismiss',
                            onPressed: busy ? null : onDismiss,
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    if (user.reason.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_outlined,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              user.reason,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: scheme.onSurfaceVariant,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            [
                              '${user.followerCount} follower${user.followerCount == 1 ? '' : 's'}',
                              if (user.mutualCount > 0)
                                '${user.mutualCount} mutual',
                              if (user.similarityReliable &&
                                  user.similarity != null)
                                '${user.similarity}% similar',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _FollowButton(
                          following: user.isFollowing,
                          busy: busy,
                          onPressed: onFollow,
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
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
          color: color,
        ),
      ),
    );
  }
}

class _FollowButton extends StatefulWidget {
  const _FollowButton({
    required this.following,
    required this.busy,
    required this.onPressed,
  });

  final bool following;
  final bool busy;
  final VoidCallback onPressed;

  @override
  State<_FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends State<_FollowButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween<double>(begin: 1, end: 0.9), weight: 35),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0.9,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 65,
    ),
  ]).animate(_controller);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _press() {
    if (widget.busy) return;
    _controller.forward(from: 0);
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final button = widget.following
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: widget.busy ? null : _press,
            child: widget.busy
                ? const _ButtonLoader()
                : const Text('Following'),
          )
        : FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: widget.busy ? null : _press,
            child: widget.busy ? const _ButtonLoader() : const Text('Follow'),
          );
    if (reduceMotion) return button;
    return ScaleTransition(scale: _scale, child: button);
  }
}

class _ButtonLoader extends StatelessWidget {
  const _ButtonLoader();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 14,
      height: 14,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }
}

class _DiscoverySkeleton extends StatelessWidget {
  const _DiscoverySkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          for (var i = 0; i < 6; i++)
            SkeletonCard(
              height: 126,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SkeletonCircle(size: 44),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonLine(width: 130, height: 12),
                            SizedBox(height: 7),
                            SkeletonLine(width: 180, height: 9),
                          ],
                        ),
                      ),
                      SkeletonBox(width: 62, height: 28, radius: 8),
                    ],
                  ),
                  const Spacer(),
                  const SkeletonLine(width: 210, height: 9),
                  const SizedBox(height: 7),
                  const SkeletonLine(width: 150, height: 9),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DiscoveryError extends StatelessWidget {
  const _DiscoveryError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 60),
        EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load discovery',
          body: message,
          action: FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ),
      ],
    );
  }
}

class DiscoveryProfileScreen extends StatefulWidget {
  const DiscoveryProfileScreen({
    super.key,
    required this.initial,
    required this.token,
  });

  final DiscoveryUser initial;
  final String? token;

  @override
  State<DiscoveryProfileScreen> createState() => _DiscoveryProfileScreenState();
}

class _DiscoveryProfileScreenState extends State<DiscoveryProfileScreen> {
  final _api = DiscoveryApi();
  late DiscoveryUser _user = widget.initial;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final token = widget.token;
    if (token == null) return;
    try {
      final fresh = await _api.profile(token, widget.initial.id);
      if (mounted) setState(() => _user = fresh);
    } catch (_) {
      // The card data is enough for a first paint.
    }
  }

  void _openConnections(int tab) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConnectionsScreen(
          userId: _user.id,
          token: widget.token,
          initialTab: tab,
        ),
      ),
    );
  }

  Future<void> _toggleBlock() async {
    final token = widget.token;
    if (token == null) return;
    final blocking = !_user.isBlocked;
    try {
      if (blocking) {
        await _api.block(token, _user.id);
      } else {
        await _api.unblock(token, _user.id);
      }
      if (!mounted) return;
      setState(() => _user = _user.copyWith(isBlocked: blocking));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(blocking ? 'Player blocked' : 'Player unblocked'),
        ),
      );
      if (blocking) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is DiscoveryApiException
                ? error.message
                : 'Could not update block state.',
          ),
        ),
      );
    }
  }

  Future<void> _toggleMute() async {
    final token = widget.token;
    if (token == null) return;
    final muting = !_user.isMuted;
    try {
      if (muting) {
        await _api.mute(token, _user.id);
      } else {
        await _api.unmute(token, _user.id);
      }
      if (!mounted) return;
      setState(() => _user = _user.copyWith(isMuted: muting));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(muting ? 'Player muted' : 'Player unmuted')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is DiscoveryApiException
                ? error.message
                : 'Could not update mute state.',
          ),
        ),
      );
    }
  }

  Future<void> _toggle() async {
    final token = widget.token;
    if (token == null || _busy) return;
    final following = !_user.isFollowing;
    setState(() {
      _busy = true;
      _user = _user.copyWith(
        isFollowing: following,
        followerCount: _user.followerCount + (following ? 1 : -1),
      );
    });
    try {
      final status = following
          ? await _api.follow(token, _user.id)
          : await _api.unfollow(token, _user.id);
      if (!mounted) return;
      setState(() {
        _user = _user.copyWith(
          isFollowing: status.isFollowing,
          followerCount: status.followerCount,
          followingCount: status.followingCount,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _user = _user.copyWith(
          isFollowing: !following,
          followerCount: _user.followerCount + (following ? -1 : 1),
        );
      });
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              error is DiscoveryApiException
                  ? error.message
                  : 'Could not update follow state.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = _user.name.isEmpty
        ? '?'
        : _user.name.substring(0, 1).toUpperCase();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Player profile'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'block') _toggleBlock();
              if (value == 'mute') _toggleMute();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'block',
                child: Text(_user.isBlocked ? 'Unblock' : 'Block'),
              ),
              PopupMenuItem(
                value: 'mute',
                child: Text(_user.isMuted ? 'Unmute' : 'Mute'),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: scheme.primary.withValues(alpha: 0.15),
                      backgroundImage: _user.avatarUrl.isEmpty
                          ? null
                          : NetworkImage(_user.avatarUrl),
                      child: _user.avatarUrl.isEmpty
                          ? Text(
                              initial,
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                color: scheme.primary,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _user.name,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '@${_user.username}',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              if (_user.role.isNotEmpty) _user.role,
                              if (_user.teamName.isNotEmpty) _user.teamName,
                              if (_user.city.isNotEmpty) _user.city,
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _FollowButton(
                      following: _user.isFollowing,
                      busy: _busy,
                      onPressed: _toggle,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _ProfileCount(
                      value: '${_user.followerCount}',
                      label: 'Followers',
                      onTap: () => _openConnections(0),
                    ),
                    _ProfileCount(
                      value: '${_user.followingCount}',
                      label: 'Following',
                      onTap: () => _openConnections(1),
                    ),
                    _ProfileCount(
                      value: '${_user.mutualCount}',
                      label: 'Mutual',
                      onTap: () => _openConnections(2),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_user.bio.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ProfileSection(
              title: 'About',
              child: Text(
                _user.bio,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          if (_user.favouriteTeams.isNotEmpty) ...[
            const SizedBox(height: 10),
            _ProfileSection(
              title: 'Favourite teams',
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final team in _user.favouriteTeams)
                    _Chip(text: team.name.isEmpty ? team.id : team.name),
                ],
              ),
            ),
          ],
          if (_user.interests.isNotEmpty) ...[
            const SizedBox(height: 10),
            _ProfileSection(
              title: 'Cricket interests',
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final interest in _user.interests) _Chip(text: interest),
                ],
              ),
            ),
          ],
          if (_user.tournaments.isNotEmpty) ...[
            const SizedBox(height: 10),
            _ProfileSection(
              title: 'Tournaments',
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tournament in _user.tournaments)
                    _Chip(text: tournament),
                ],
              ),
            ),
          ],
          if (_user.groups.isNotEmpty) ...[
            const SizedBox(height: 10),
            _ProfileSection(
              title: 'Cricket communities',
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final group in _user.groups)
                    _Chip(text: group.name.isEmpty ? group.id : group.name),
                ],
              ),
            ),
          ],
          if (_user.reasons.isNotEmpty) ...[
            const SizedBox(height: 10),
            _ProfileSection(
              title: 'Why this recommendation',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final reason in _user.reasons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_outlined,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              reason,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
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
}

class _ProfileCount extends StatelessWidget {
  const _ProfileCount({required this.value, required this.label, this.onTap});

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                label,
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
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
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
      ),
    );
  }
}
