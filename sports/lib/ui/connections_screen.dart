import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import 'discover_screen.dart';
import 'widgets.dart';

class ConnectionsScreen extends StatelessWidget {
  const ConnectionsScreen({
    super.key,
    required this.userId,
    required this.token,
    this.initialTab = 0,
  });

  final String userId;
  final String? token;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Connections'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Followers'),
              Tab(text: 'Following'),
              Tab(text: 'Mutual'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _ConnectionsList(
              kind: _ConnectionKind.followers,
              userId: userId,
              token: token,
            ),
            _ConnectionsList(
              kind: _ConnectionKind.following,
              userId: userId,
              token: token,
            ),
            _ConnectionsList(
              kind: _ConnectionKind.mutual,
              userId: userId,
              token: token,
            ),
          ],
        ),
      ),
    );
  }
}

enum _ConnectionKind { followers, following, mutual }

class _ConnectionsList extends StatefulWidget {
  const _ConnectionsList({
    required this.kind,
    required this.userId,
    required this.token,
  });

  final _ConnectionKind kind;
  final String userId;
  final String? token;

  @override
  State<_ConnectionsList> createState() => _ConnectionsListState();
}

class _ConnectionsListState extends State<_ConnectionsList> {
  final _api = DiscoveryApi();
  final _scroll = ScrollController();
  final Set<String> _busy = {};
  List<DiscoveryUser> _items = [];
  String? _cursor;
  bool _loading = true;
  bool _more = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients &&
          _scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
        _loadMore();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<DiscoveryPage> _fetch({String? cursor}) {
    final token = widget.token;
    if (token == null) throw const DiscoveryApiException('Sign in required');
    return switch (widget.kind) {
      _ConnectionKind.followers => _api.followers(
        token,
        widget.userId,
        cursor: cursor,
      ),
      _ConnectionKind.following => _api.following(
        token,
        widget.userId,
        cursor: cursor,
      ),
      _ConnectionKind.mutual => _api.mutualFollowers(token, widget.userId),
    };
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _fetch();
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is DiscoveryApiException
            ? error.message
            : 'Could not load connections.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_more || _cursor == null || _loading) return;
    setState(() => _more = true);
    try {
      final page = await _fetch(cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _cursor = page.nextCursor;
      });
    } catch (_) {
      // Leave the current page intact.
    } finally {
      if (mounted) setState(() => _more = false);
    }
  }

  Future<void> _toggle(DiscoveryUser user) async {
    final token = widget.token;
    if (token == null || _busy.contains(user.id)) return;
    final following = !user.isFollowing;
    _replace(
      user.copyWith(
        isFollowing: following,
        followerCount: user.followerCount + (following ? 1 : -1),
      ),
    );
    setState(() => _busy.add(user.id));
    try {
      final status = following
          ? await _api.follow(token, user.id)
          : await _api.unfollow(token, user.id);
      _replace(
        user.copyWith(
          isFollowing: status.isFollowing,
          followerCount: status.followerCount,
          followingCount: status.followingCount,
        ),
      );
    } catch (error) {
      _replace(user);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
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

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 50),
          EmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load connections',
            body: _error!,
            action: FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ),
        ],
      );
    }
    if (_items.isEmpty) {
      return const EmptyState(
        icon: Icons.people_outline_rounded,
        title: 'No connections yet',
        body: 'Follow cricketers from Discover and they will appear here.',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        itemCount: _items.length + (_more ? 1 : 0),
        itemBuilder: (context, index) {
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
            removing: false,
            onTap: () async {
              if (widget.token != null) {
                _api.recordEvent(
                  widget.token!,
                  'profile_opened',
                  targetUserId: user.id,
                  category: 'connections',
                );
              }
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DiscoveryProfileScreen(
                    initial: user,
                    token: widget.token,
                  ),
                ),
              );
              if (mounted) _load();
            },
            onFollow: () => _toggle(user),
          );
        },
      ),
    );
  }
}
