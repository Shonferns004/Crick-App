import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'ball_icon.dart';
import 'city_picker_screen.dart';
import 'go_live_chooser.dart';
import 'open_link_dialog.dart';
import 'public_tournament_screen.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';
import 'tournament_form_screen.dart';
import 'widgets.dart';

/// The Tournaments tab of "Your cricket": filter chips (Filters, Your,
/// Following, Join, Near me) over one list of tournament cards that loads
/// more as you scroll.
class YourTournamentsTab extends StatefulWidget {
  const YourTournamentsTab({super.key, this.api});

  final TournamentApi? api;

  @override
  State<YourTournamentsTab> createState() => _YourTournamentsTabState();
}

class _YourTournamentsTabState extends State<YourTournamentsTab>
    with AutomaticKeepAliveClientMixin {
  static const _cityKey = 'tournaments_near_city';
  static const _ballTypes = ['Tennis', 'Leather', 'Other'];
  static const _categories = ['OPEN', 'CORPORATE', 'COMMUNITY', 'SCHOOL', 'COLLEGE'];

  late final TournamentApi _api = widget.api ?? TournamentApi();
  final _scroll = ScrollController();

  /// all, your, following, join or near.
  String _filter = 'all';
  String _status = '';
  String _ballType = '';
  String _category = '';
  String _nearCity = '';

  List<BrowseTournament> _items = [];
  int? _nextOffset;
  bool _loading = true;
  bool _loadingMore = false;
  bool _followSupported = true;
  String? _error;
  int _request = 0;
  final Set<String> _following = {};

  @override
  bool get wantKeepAlive => true;

  String? get _token {
    final state = AppScope.of(context);
    final token = state.accessToken.isNotEmpty
        ? state.accessToken
        : (state.session?.token ?? '');
    return token.isEmpty ? null : token;
  }

  int get _extraFilters =>
      (_status.isEmpty ? 0 : 1) +
      (_ballType.isEmpty ? 0 : 1) +
      (_category.isEmpty ? 0 : 1);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    SharedPreferences.getInstance().then((prefs) {
      final city = prefs.getString(_cityKey) ?? '';
      if (mounted && city.isNotEmpty) setState(() => _nearCity = city);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loadingMore || _nextOffset == null) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
      _loadMore();
    }
  }

  Future<BrowsePage> _fetch(int offset) {
    Future<BrowsePage> call(String? token) => _api.browse(
      token: token,
      filter: _filter,
      status: _status,
      city: _filter == 'near' ? _nearCity : '',
      ballType: _ballType,
      category: _category,
      offset: offset,
    );
    if (_token == null) return call(null);
    return withV1AuthRetry(AppScope.of(context), call);
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
    });
    try {
      final page = await _fetch(0);
      if (!mounted || request != _request) return;
      setState(() {
        _items = page.items;
        _nextOffset = page.nextOffset;
        _followSupported = page.followSupported;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = _messageOf(error);
      });
    }
  }

  /// Fetches the list again while it stays on screen: for pull to refresh, and
  /// after coming back from a page. [keepRest] keeps the pages already
  /// scrolled past, so the list does not jump.
  Future<void> _refresh({bool keepRest = false}) async {
    if (_items.isEmpty) return _load();
    final request = ++_request;
    _loadingMore = false;
    try {
      final page = await _fetch(0);
      if (!mounted || request != _request) return;
      final fresh = page.items.map((i) => i.tournament.id).toSet();
      final rest = keepRest && page.nextOffset != null
          ? _items
                .skip(page.items.length)
                .where((i) => !fresh.contains(i.tournament.id))
                .toList()
          : const <BrowseTournament>[];
      setState(() {
        _items = [...page.items, ...rest];
        if (rest.isEmpty) _nextOffset = page.nextOffset;
        _followSupported = page.followSupported;
      });
    } catch (error) {
      if (mounted && request == _request && !keepRest) _snack(_messageOf(error));
    }
  }

  String _messageOf(Object error) => error is TournamentApiException
      ? error.message
      : 'Could not load tournaments.';

  Future<void> _loadMore() async {
    final offset = _nextOffset;
    if (offset == null) return;
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await _fetch(offset);
      if (!mounted || request != _request) return;
      setState(() {
        final known = _items.map((i) => i.tournament.id).toSet();
        _items = [
          ..._items,
          for (final item in page.items)
            if (!known.contains(item.tournament.id)) item,
        ];
        _nextOffset = page.nextOffset;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted && request == _request) setState(() => _loadingMore = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _choose(String filter) async {
    if (filter == _filter) {
      // Tapping the chosen chip again goes back to every tournament.
      setState(() => _filter = 'all');
      await _load();
      return;
    }
    if ((filter == 'your' || filter == 'following') && _token == null) {
      _snack('Log in to see your tournaments.');
      return;
    }
    if (filter == 'near' && _nearCity.isEmpty) {
      final picked = await _pickCity();
      if (picked == null) return;
    }
    setState(() => _filter = filter);
    await _load();
  }

  Future<String?> _pickCity() async {
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CityPickerScreen(
          selected: _nearCity.isEmpty ? null : _nearCity,
        ),
      ),
    );
    if (city == null || city.trim().isEmpty || !mounted) return null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cityKey, city.trim());
    if (mounted) setState(() => _nearCity = city.trim());
    return city.trim();
  }

  Future<void> _toggleFollow(BrowseTournament item) async {
    final token = _token;
    if (token == null) {
      _snack('Log in to follow tournaments.');
      return;
    }
    if (!_followSupported) {
      _snack('Following tournaments comes with the next server update.');
      return;
    }
    final id = item.tournament.id;
    if (!_following.add(id)) return;
    final follow = !item.isFollowing;
    // Show the change at once; put it back if the server says no.
    _replace(id, (i) => i.copyWith(
      isFollowing: follow,
      followerCount: follow
          ? i.followerCount + 1
          : (i.followerCount > 0 ? i.followerCount - 1 : 0),
    ));
    try {
      final result = await withV1AuthRetry(
        AppScope.of(context),
        (t) => _api.setFollow(t, id, follow: follow),
      );
      _replace(id, (i) => i.copyWith(
        isFollowing: result.following,
        followerCount: result.followerCount,
      ));
      if (_filter == 'following' && !result.following) {
        setState(() => _items = _items.where((i) => i.tournament.id != id).toList());
      }
    } catch (error) {
      _replace(id, (_) => item);
      _snack(error is TournamentApiException ? error.message : 'Could not follow. Try again.');
    } finally {
      _following.remove(id);
    }
  }

  void _replace(String id, BrowseTournament Function(BrowseTournament) change) {
    if (!mounted) return;
    setState(() {
      _items = [
        for (final item in _items) item.tournament.id == id ? change(item) : item,
      ];
    });
  }

  Future<void> _open(BrowseTournament item) async {
    final page = _filter == 'join' && !item.canManage
        ? PublicTournamentScreen(tournamentId: item.tournament.id)
        : TournamentDetailScreen(tournament: item.tournament);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _refresh(keepRest: true);
  }

  Future<void> _create() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TournamentFormScreen()),
    );
    if (mounted) _refresh();
  }

  Future<void> _openFilters() async {
    var status = _status;
    var ballType = _ballType;
    var category = _category;
    final apply = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) {
          Widget group(
            String title,
            List<(String, String)> options,
            String value,
            void Function(String) onPick, {
            Widget Function(String key)? icon,
          }) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 8),
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (key, label) in options)
                      ChoiceChip(
                        avatar: key.isEmpty ? null : icon?.call(key),
                        label: Text(label),
                        selected: value == key,
                        onSelected: (_) => setSheet(() => onPick(key)),
                      ),
                  ],
                ),
              ],
            );
          }

          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Filters',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  group(
                    'Status',
                    const [('', 'Any'), ('ongoing', 'Ongoing'), ('upcoming', 'Upcoming'), ('past', 'Past')],
                    status,
                    (v) => status = v,
                  ),
                  group(
                    'Ball type',
                    [('', 'Any'), for (final b in _ballTypes) (b, b)],
                    ballType,
                    (v) => ballType = v,
                    icon: BallIcon.new,
                  ),
                  group(
                    'Category',
                    [('', 'Any'), for (final c in _categories) (c, c[0] + c.substring(1).toLowerCase())],
                    category,
                    (v) => category = v,
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.place_outlined),
                    title: const Text('City for Near me'),
                    subtitle: Text(_nearCity.isEmpty ? 'Not chosen' : _nearCity),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      await _pickCity();
                      setSheet(() {});
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => setSheet(() {
                            status = '';
                            ballType = '';
                            category = '';
                          }),
                          child: const Text('Clear'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(sheetContext, true),
                          child: const Text('Apply'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (apply != true || !mounted) return;
    setState(() {
      _status = status;
      _ballType = ballType;
      _category = category;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        _chips(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: _body(),
          ),
        ),
      ],
    );
  }

  Widget _chips() {
    final scheme = Theme.of(context).colorScheme;
    Widget chip(String key, String label) {
      final selected = _filter == key;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          selectedColor: AppColors.neonSoft,
          side: BorderSide(color: selected ? AppColors.teal : scheme.outlineVariant),
          onSelected: (_) => _choose(key),
        ),
      );
    }

    final extra = _extraFilters;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 2),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              avatar: const Icon(Icons.filter_list_rounded, size: 18),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(extra == 0 ? 'Filters' : 'Filters ($extra)'),
                  const Icon(Icons.expand_more_rounded, size: 18),
                ],
              ),
              side: BorderSide(color: extra == 0 ? scheme.outlineVariant : AppColors.teal),
              onPressed: _openFilters,
            ),
          ),
          chip('your', 'Your'),
          chip('following', 'Following'),
          chip('join', 'Join'),
          chip('near', _nearCity.isEmpty ? 'Near me' : 'Near $_nearCity'),
        ],
      ),
    );
  }

  Widget _body() {
    final scheme = Theme.of(context).colorScheme;
    final header = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Wrap(
        spacing: 4,
        children: [
          TextButton.icon(
            onPressed: _create,
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: const Text('Add a tournament / series'),
          ),
          TextButton.icon(
            onPressed: () => openSharedLink(context),
            icon: const Icon(Icons.link_rounded, size: 18),
            label: const Text('Have a link?'),
          ),
        ],
      ),
    );
    if (_loading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, AppLayout.navClearance),
        children: [
          header,
          const SizedBox(height: 60),
          const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, AppLayout.navClearance),
        children: [
          header,
          const SizedBox(height: 40),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Center(
            child: OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ),
        ],
      );
    }
    final empty = switch (_filter) {
      'your' => 'You do not run or help with a tournament yet.',
      'following' => _followSupported
          ? 'Follow a tournament to see it here.'
          : 'Following tournaments comes with the next server update.',
      'join' => 'No tournament is taking team entries right now.',
      'near' => 'No tournament in $_nearCity yet.',
      _ => 'No tournaments yet.',
    };
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, AppLayout.navClearance),
      itemCount: _items.isEmpty ? 2 : _items.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) return header;
        if (_items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(top: 50),
            child: Column(
              children: [
                Icon(
                  Icons.emoji_events_outlined,
                  size: 44,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 10),
                Text(
                  empty,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          );
        }
        if (index == _items.length + 1) {
          return _nextOffset == null
              ? const SizedBox(height: 8)
              : const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                );
        }
        final item = _items[index - 1];
        return TournamentBrowseCard(
          item: item,
          busy: _following.contains(item.tournament.id),
          onTap: () => _open(item),
          onFollow: () => _toggleFollow(item),
          onGoLive: () => showGoLive(context),
        );
      },
    );
  }
}

/// A tournament card with its banner, status badge, name, city, dates and a
/// Follow (or, for the organiser, Go live) button.
class TournamentBrowseCard extends StatelessWidget {
  const TournamentBrowseCard({
    super.key,
    required this.item,
    required this.onTap,
    this.onFollow,
    this.onGoLive,
    this.busy = false,
  });

  final BrowseTournament item;
  final VoidCallback onTap;

  /// Without these two the card has no button.
  final VoidCallback? onFollow;
  final VoidCallback? onGoLive;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = item.tournament;
    final (label, color) = switch (item.status) {
      'upcoming' => ('Upcoming', AppColors.teal),
      'past' => ('Past', AppColors.grey4),
      _ => ('Ongoing', AppColors.red),
    };
    final banner = t.bannerUrl.isNotEmpty ? t.bannerUrl : t.logoUrl;
    // The app's buttons are as wide as they can be; beside text in a row they
    // need a size of their own.
    final small = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 38),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      foregroundColor: item.isFollowing && !item.canManage ? AppColors.teal : null,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 7,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (banner.isNotEmpty)
                      Image.network(
                        banner,
                        fit: BoxFit.cover,
                        cacheWidth: screenPixelWidth(context),
                        errorBuilder: (_, _, _) => const _BannerPlaceholder(),
                      )
                    else
                      const _BannerPlaceholder(),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: AppColors.textOn(color),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.name.toUpperCase(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                          ),
                          if (t.city.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              t.city,
                              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                            ),
                          ],
                          const SizedBox(height: 2),
                          Text(
                            item.followerCount > 0
                                ? '${t.dateRange} · ${item.followerCount} follower${item.followerCount == 1 ? '' : 's'}'
                                : t.dateRange,
                            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (item.canManage && onGoLive != null)
                      OutlinedButton(
                        onPressed: onGoLive,
                        style: small,
                        child: const Text('Go live'),
                      )
                    else if (!item.canManage && onFollow != null)
                      OutlinedButton(
                        onPressed: busy ? null : onFollow,
                        style: small,
                        child: Text(item.isFollowing ? 'Following' : 'Follow'),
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
}

class _BannerPlaceholder extends StatelessWidget {
  const _BannerPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F3D2E), Color(0xFF1C1C1E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Icon(
        Icons.emoji_events_rounded,
        size: 48,
        color: Color(0xFFFFB020),
      ),
    );
  }
}
