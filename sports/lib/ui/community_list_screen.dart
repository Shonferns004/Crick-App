import 'dart:async';

import 'package:flutter/material.dart';

import '../data/community_api.dart';
import '../data/friendly_error.dart';
import '../state/app_state.dart';
import 'community_cards.dart';
import 'community_filter_sheet.dart';
import 'community_forms.dart';
import 'community_profile_screen.dart';
import 'contact_players_screen.dart' show openOutside;
import 'organiser_profile_screen.dart';
import 'skeletons.dart';
import 'theme.dart';
import 'widgets.dart';

export 'community_cards.dart' show CommunityCategory;

/// One list of the Community: search by name, by city, in several orders.
class CommunityListScreen extends StatefulWidget {
  const CommunityListScreen({
    super.key,
    required this.category,
    this.api = const CommunityApi(),
    this.openLink = openOutside,
  });

  final CommunityCategory category;
  final CommunityApi api;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<CommunityListScreen> createState() => _CommunityListScreenState();
}

class _CommunityListScreenState extends State<CommunityListScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  String _query = '';
  List<String> _cities = const [];
  late CommunitySort _sort = _category.sorts.first;

  /// This person's own listing, for the button at the bottom.
  CommunityPerson? _own;
  bool _asked = false;

  List<Object> _items = [];
  int? _next;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  /// Counts the searches, so that a late answer of an old one is dropped.
  int _round = 0;

  CommunityCategory get _category => widget.category;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    unawaited(_loadOwn());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadOwn() async {
    if (_category.role == null || !AppScope.of(context).isLoggedIn) return;
    try {
      final mine = await widget.api.mine();
      if (mounted) setState(() => _own = mine.person);
    } catch (_) {
      // The button then opens the form, which tries again.
    }
  }

  Future<CommunityPage<Object>> _fetch(int offset) {
    if (_category.role case final role?) {
      return widget.api.people(
        role,
        cities: _cities,
        query: _query,
        sort: _sort,
        offset: offset,
      );
    }
    if (_category.kind case final kind?) {
      return widget.api.places(
        kind,
        cities: _cities,
        query: _query,
        sort: _sort,
        offset: offset,
      );
    }
    return _category == CommunityCategory.grounds
        ? widget.api.grounds(cities: _cities, query: _query)
        : widget.api.organisers(
            cities: _cities,
            query: _query,
            sort: _sort,
            offset: offset,
          );
  }

  /// A list that came in one piece is put in order here: the grounds always
  /// come like that, and a server older than this app knows no other order.
  List<Object> _inOrder(CommunityPage<Object> page) {
    if (page.next != null || _sort == _category.sorts.first) return page.items;
    String name(Object item) => switch (item) {
      CommunityPerson(:final name) ||
      CommunityOrganiser(:final name) ||
      CommunityPlace(:final name) => name.toLowerCase(),
      final CommunityGround ground => ground.name.toLowerCase(),
      _ => '',
    };
    double rating(Object item) =>
        item is CommunityOrganiser ? item.rating ?? 0 : 0;
    return [...page.items]..sort(
      (a, b) => switch (_sort) {
        CommunitySort.nameDown => name(b).compareTo(name(a)),
        CommunitySort.rating when rating(a) != rating(b) => rating(
          b,
        ).compareTo(rating(a)),
        _ => name(a).compareTo(name(b)),
      },
    );
  }

  Future<void> _load({bool keep = false}) async {
    final round = ++_round;
    setState(() {
      _loading = !keep;
      _error = null;
    });
    try {
      final page = await _fetch(0);
      if (!mounted || round != _round) return;
      setState(() {
        _items = _inOrder(page);
        _next = page.next;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || round != _round) return;
      setState(() {
        _items = [];
        _next = null;
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final next = _next;
    if (next == null || _loadingMore || _loading) return;
    _loadingMore = true;
    final round = _round;
    try {
      final page = await _fetch(next);
      if (!mounted || round != _round) return;
      setState(() {
        _items = [..._items, ...page.items];
        _next = page.next;
      });
    } catch (_) {
      // Scrolling again tries again.
    } finally {
      _loadingMore = false;
    }
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || value.trim() == _query) return;
      _query = value.trim();
      _load();
    });
  }

  void _closeSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() => _searching = false);
    if (_query.isEmpty) return;
    _query = '';
    _load();
  }

  Future<void> _pickCities() async {
    final cities = await pickCommunityCities(
      context,
      title: 'Filter ${_category.title.toLowerCase()}',
      chosen: _cities,
    );
    if (cities == null || !mounted) return;
    _cities = cities;
    await _load();
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _addMine() async {
    if (!mayWrite(context, 'add a listing')) return;
    await _open(switch (_category) {
      CommunityCategory(:final role?) => switch (_own) {
        final own? when own.roles.contains(role) => PersonListingScreen(
          person: own,
          role: role,
          api: widget.api,
        ),
        _ => PersonForm(first: role, api: widget.api),
      },
      CommunityCategory(:final kind?) => PlaceForm(kind: kind, api: widget.api),
      CommunityCategory.organisers => OrganiserProfileScreen(userId: _me),
      _ => const GroundForm(),
    });
    if (!mounted) return;
    unawaited(_loadOwn());
    await _load(keep: true);
  }

  String get _me => AppScope.of(context).userId;

  /// The button at the bottom: this person's own page, or a way into the list.
  (IconData, String)? get _addLabel => switch (_category) {
    CommunityCategory(:final role?) when _own?.roles.contains(role) ?? false =>
      (Icons.account_circle_outlined, 'Your profile'),
    // Whoever publishes a tournament is in this list.
    CommunityCategory.organisers =>
      _items.any((item) => item is CommunityOrganiser && item.id == _me)
          ? (Icons.account_circle_outlined, 'Your profile')
          : null,
    _ => (Icons.add_rounded, 'Register'),
  };

  void _explainOrder() => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(_category.title),
      content: Text(
        _category == CommunityCategory.grounds
            ? 'The grounds with the most matches in ActiScore come first.'
            : 'Whoever has ${_category.role!.did} the most matches in '
                  'ActiScore comes first. Only finished matches count, and the '
                  'numbers are updated once a day.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final add = _loading || _error != null ? null : _addLabel;
    return Scaffold(
      appBar: _searching ? _searchBar() : _titleBar(),
      floatingActionButton: add == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _addMine,
              icon: Icon(add.$1),
              label: Text(add.$2),
            ),
      body: Column(
        children: [
          _filters(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  AppBar _titleBar() => AppBar(
    title: Text(_category.title),
    actions: [
      if (_category.role != null || _category == CommunityCategory.grounds)
        IconButton(
          tooltip: 'About this list',
          onPressed: _explainOrder,
          icon: const Icon(Icons.info_outline_rounded),
        ),
      IconButton(
        tooltip: 'Search',
        onPressed: () => setState(() => _searching = true),
        icon: const Icon(Icons.search_rounded),
      ),
      const SizedBox(width: 4),
    ],
  );

  AppBar _searchBar() => AppBar(
    leading: IconButton(
      tooltip: 'Close search',
      onPressed: _closeSearch,
      icon: const Icon(Icons.arrow_back_rounded),
    ),
    titleSpacing: 0,
    title: Padding(
      padding: const EdgeInsets.only(right: 16),
      child: TextField(
        controller: _search,
        autofocus: true,
        onChanged: _onSearch,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search by name',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 11,
          ),
          border: _pillBorder,
          enabledBorder: _pillBorder,
          focusedBorder: _pillBorder,
        ),
      ),
    ),
  );

  static final _pillBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide.none,
  );

  Widget _filters() => SizedBox(
    width: double.infinity,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        spacing: 8,
        children: [
          _FilterChip(
            icon: Icons.filter_alt_outlined,
            label: _cities.isEmpty ? 'Filters' : 'Filters (${_cities.length})',
            end: Icons.expand_more_rounded,
            on: _cities.isNotEmpty,
            onTap: _pickCities,
          ),
          for (final city in _cities)
            _FilterChip(
              label: city,
              end: Icons.close_rounded,
              hint: 'Remove $city',
              on: true,
              onTap: () {
                _cities = [
                  for (final other in _cities)
                    if (other != city) other,
                ];
                _load();
              },
            ),
          MenuAnchor(
            menuChildren: [
              for (final sort in _category.sorts)
                MenuItemButton(
                  trailingIcon: sort == _sort
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onPressed: () {
                    if (sort == _sort) return;
                    _sort = sort;
                    _load();
                  },
                  child: Text(_category.sortLabel(sort)),
                ),
            ],
            builder: (context, menu, _) => _FilterChip(
              label: _sort == _category.sorts.first
                  ? 'Sort by'
                  : _category.sortLabel(_sort),
              end: Icons.expand_more_rounded,
              on: _sort != _category.sorts.first,
              onTap: () => menu.isOpen ? menu.close() : menu.open(),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _body() {
    if (_loading) return const TeamListSkeleton();
    return RefreshIndicator(
      onRefresh: () => _load(keep: true),
      child: _items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 24),
              children: [_nothing()],
            )
          : NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.metrics.axis == Axis.vertical &&
                    notification.metrics.extentAfter < 400) {
                  _loadMore();
                }
                return false;
              },
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                // The last card stays clear of the button.
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                itemCount: _items.length + (_next == null ? 0 : 1),
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) => i < _items.length
                    ? _card(_items[i], i + 1)
                    : const Padding(
                        padding: EdgeInsets.all(12),
                        child: Center(child: CircularProgressIndicator()),
                      ),
              ),
            ),
    );
  }

  Widget _nothing() {
    if (_error case final error?) {
      return communityMissing(error)
          ? EmptyState(
              icon: _category.icon,
              title: 'Coming soon',
              body: 'This list opens with the next update of the ActiScore server.',
            )
          : EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load this list',
              body: friendlyError(error, 'Please try again.'),
              action: FilledButton(
                onPressed: _load,
                child: const Text('Retry'),
              ),
            );
    }
    final filtered = _cities.isNotEmpty || _query.isNotEmpty;
    return EmptyState(
      icon: _category.icon,
      title: filtered
          ? 'Nobody found'
          : _category == CommunityCategory.organisers
          ? 'No organisers yet'
          : 'Be the first here',
      body: filtered
          ? 'Try another name or city.'
          : switch (_category) {
              CommunityCategory.grounds =>
                'Grounds appear here when matches are played on them.',
              CommunityCategory.organisers =>
                'Whoever creates a tournament appears here.',
              CommunityCategory(:final role?) =>
                'Do you work as ${role.oneOf}? List yourself, so that teams can ask you.',
              _ => 'Do you run one? Add it, so that players can find it.',
            },
      action: filtered
          ? OutlinedButton(
              onPressed: () {
                _search.clear();
                _searching = false;
                _query = '';
                _cities = const [];
                _load();
              },
              child: const Text('Show all'),
            )
          : null,
    );
  }

  /// The place counts from 1; it is shown where the order is by matches.
  Widget _card(Object item, int place) => CommunityCard(
    item: item,
    category: _category,
    place: _sort == CommunitySort.most && _query.isEmpty ? place : null,
    api: widget.api,
    openLink: widget.openLink,
  );
}

/// One of the small buttons above a list.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.end,
    required this.on,
    required this.onTap,
    this.icon,
    this.hint,
  });

  final IconData? icon;
  final String label;
  final IconData end;

  /// Changes what is in the list.
  final bool on;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chip = Material(
      color: on ? AppColors.tealSoft : AppColors.iosCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: on
              ? AppColors.teal.withValues(alpha: 0.45)
              : AppColors.iosHairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              Icon(end, size: 17),
            ],
          ),
        ),
      ),
    );
    return hint == null ? chip : Tooltip(message: hint, child: chip);
  }
}
