import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/community_api.dart';
import '../data/friendly_error.dart';
import '../state/app_state.dart';
import 'chat_screen.dart';
import 'community_filter_sheet.dart';
import 'community_forms.dart';
import 'community_profile_screen.dart';
import 'contact_players_screen.dart' show openOutside;
import 'organiser_profile_screen.dart';
import 'skeletons.dart';
import 'theme.dart';
import 'widgets.dart';

/// The tiles of the Community page.
enum CommunityCategory {
  scorers('Scorers', Icons.scoreboard_outlined, role: CommunityRole.scorer),
  umpires('Umpires', Icons.sports_outlined, role: CommunityRole.umpire),
  commentators(
    'Commentators',
    Icons.mic_none_rounded,
    role: CommunityRole.commentator,
  ),
  streamers('Streamers', Icons.live_tv_rounded, role: CommunityRole.streamer),
  organisers('Organisers', Icons.emoji_events_outlined),
  academies('Academies', Icons.school_outlined, kind: PlaceKind.academy),
  grounds('Grounds', Icons.stadium_outlined),
  boxCricket(
    'Box Cricket & Nets',
    Icons.sports_cricket_outlined,
    kind: PlaceKind.boxCricket,
  );

  const CommunityCategory(this.title, this.icon, {this.role, this.kind});

  final String title;
  final IconData icon;

  /// For the lists of people.
  final CommunityRole? role;

  /// For the lists people add their place to.
  final PlaceKind? kind;

  /// The orders this list can have; it opens with the first one.
  List<CommunitySort> get sorts => [
    if (kind == null) CommunitySort.most,
    if (this == organisers) CommunitySort.rating,
    CommunitySort.name,
    CommunitySort.nameDown,
  ];

  String sortLabel(CommunitySort sort) => switch (sort) {
    CommunitySort.most =>
      this == organisers ? 'Most tournaments' : 'Most matches',
    CommunitySort.rating => 'Ratings: high to low',
    CommunitySort.name => 'Name: A to Z',
    CommunitySort.nameDown => 'Name: Z to A',
  };
}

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

  /// A chat is being looked up.
  bool _opening = false;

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

  /// One chat at a time, however often the button is tapped.
  Future<void> _message(Future<void> Function() open) async {
    if (_opening) return;
    _opening = true;
    try {
      await open();
    } finally {
      _opening = false;
    }
  }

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

  /// [place] counts from 1; it is shown where the order is by matches.
  Widget _card(Object item, int place) {
    final ranked = _sort == CommunitySort.most && _query.isEmpty;
    switch (item) {
      case CommunityPerson():
        final role = _category.role!;
        final matches = item.matches[role] ?? 0;
        return _ListingCard(
          leading: PersonAvatar(
            name: item.name,
            url: item.avatarUrl,
            radius: 28,
          ),
          title: item.name,
          verified: item.verified,
          rank: ranked && matches > 0 ? place : null,
          lines: [
            Text(item.city),
            matches > 0
                ? _Count('Matches ${role.did}', matches)
                : Text(workLine(item, role)),
          ],
          foot: item.fee.isEmpty ? 'Ask for the fee' : item.fee,
          button: item.id == _me ? null : 'Message',
          onButton: () => _message(
            () => messagePerson(context, item, role: role, api: widget.api),
          ),
          onTap: () => _open(
            PersonListingScreen(person: item, role: role, api: widget.api),
          ),
        );
      case CommunityOrganiser():
        return _ListingCard(
          leading: PersonAvatar(
            name: item.name,
            url: item.avatarUrl,
            radius: 32,
          ),
          title: item.name,
          lines: [
            if (item.city.isNotEmpty) Text(item.city),
            _Count('Tournaments organised', item.tournaments),
            if (item.reviewCount > 0)
              RatingLine(rating: item.rating, count: item.reviewCount),
          ],
          onTap: () => _open(OrganiserProfileScreen(userId: item.id)),
        );
      case CommunityPlace():
        return _ListingCard(
          leading: _PlaceIcon(_category.icon),
          title: item.name,
          lines: [Text(item.where)],
          foot: item.fee.isEmpty ? 'Ask for the fee' : item.fee,
          button: item.ownerId == _me ? null : 'Message',
          onButton: () =>
              _message(() => messagePlace(context, item, api: widget.api)),
          onTap: () => _open(PlaceListingScreen(place: item, api: widget.api)),
        );
      case final CommunityGround item:
        void map() => openMap(
          context,
          '${item.name}, ${item.city}',
          open: widget.openLink,
        );
        return _ListingCard(
          leading: _PlaceIcon(_category.icon),
          title: item.name,
          rank: ranked && item.matches > 0 ? place : null,
          lines: [
            Text(item.city),
            if (item.matches > 0) _Count('Matches played', item.matches),
          ],
          foot: item.pitch,
          button: 'Open in Maps',
          buttonIcon: Icons.directions_outlined,
          onButton: map,
          onTap: map,
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

/// "Matches scored: 128".
class _Count extends StatelessWidget {
  const _Count(this.what, this.count);

  final String what;
  final int count;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: '$what: ',
      children: [
        TextSpan(
          text: NumberFormat.decimalPattern('en_IN').format(count),
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: AppColors.teal,
          ),
        ),
      ],
    ),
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

class _PlaceIcon extends StatelessWidget {
  const _PlaceIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 64,
    height: 64,
    decoration: BoxDecoration(
      color: AppColors.tealSoft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, size: 30, color: AppColors.teal),
  );
}

class _ListingCard extends StatelessWidget {
  const _ListingCard({
    required this.leading,
    required this.title,
    required this.lines,
    required this.onTap,
    this.verified = false,
    this.rank,
    this.foot = '',
    this.button,
    this.buttonIcon = Icons.chat_outlined,
    this.onButton,
  });

  final Widget leading;
  final String title;
  final List<Widget> lines;
  final VoidCallback onTap;
  final bool verified;
  final int? rank;

  /// Under the line at the bottom, with [button] next to it.
  final String foot;
  final String? button;
  final IconData buttonIcon;
  final VoidCallback? onButton;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.iosCard,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: AppColors.iosHairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Column(
        children: [
          Padding(padding: const EdgeInsets.all(14), child: _top()),
          if (foot.isNotEmpty || button != null) ...[
            const Divider(indent: 14, endIndent: 14),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
              child: _bottom(),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _top() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      leading,
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (verified) ...[
                  const SizedBox(width: 5),
                  const VerifiedTick(),
                ],
              ],
            ),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  child: line,
                ),
              ),
          ],
        ),
      ),
      if (rank != null)
        Padding(
          padding: const EdgeInsets.only(left: 10),
          child: Text(
            '$rank',
            semanticsLabel: 'Number $rank',
            style: AppText.headlineMd,
          ),
        ),
    ],
  );

  Widget _bottom() => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 40),
    child: Row(
      children: [
        Expanded(
          child: Text(
            foot,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        if (button != null)
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: AppColors.iosCardElevated,
              foregroundColor: AppColors.textPrimary,
              textStyle: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: onButton,
            icon: Icon(buttonIcon, size: 17),
            label: Text(button!),
          ),
      ],
    ),
  );
}
