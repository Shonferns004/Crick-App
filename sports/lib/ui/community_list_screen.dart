import 'dart:async';

import 'package:flutter/material.dart';

import '../data/community_api.dart';
import '../data/friendly_error.dart';
import 'chat_screen.dart';
import 'city_picker_screen.dart';
import 'community_forms.dart';
import 'community_profile_screen.dart';
import 'contact_players_screen.dart' show openOutside;
import 'organiser_profile_screen.dart';
import 'skeletons.dart';
import 'theme.dart';
import 'widgets.dart';

/// The tiles of the Community page.
enum CommunityCategory {
  scorers('Scorers', Icons.edit_note_rounded, role: CommunityRole.scorer),
  umpires('Umpires', Icons.sports_rounded, role: CommunityRole.umpire),
  commentators(
    'Commentators',
    Icons.mic_external_on_rounded,
    role: CommunityRole.commentator,
  ),
  streamers('Streamers', Icons.videocam_rounded, role: CommunityRole.streamer),
  organisers('Organisers', Icons.emoji_events_rounded),
  academies('Academies', Icons.school_rounded, kind: PlaceKind.academy),
  grounds('Grounds', Icons.stadium_rounded),
  boxCricket(
    'Box Cricket & Nets',
    Icons.fence_rounded,
    kind: PlaceKind.boxCricket,
  );

  const CommunityCategory(this.title, this.icon, {this.role, this.kind});

  final String title;
  final IconData icon;

  /// For the lists of people.
  final CommunityRole? role;

  /// For the lists people add their place to.
  final PlaceKind? kind;
}

/// One list of the Community: search by name, by city and by day.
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
  String _query = '';
  String _city = '';
  int? _day;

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
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<CommunityPage<Object>> _fetch(int offset) {
    if (_category.role case final role?) {
      return widget.api.people(
        role,
        city: _city,
        query: _query,
        day: _day,
        offset: offset,
      );
    }
    if (_category.kind case final kind?) {
      return widget.api.places(
        kind,
        city: _city,
        query: _query,
        offset: offset,
      );
    }
    return _category == CommunityCategory.grounds
        ? widget.api.grounds(city: _city, query: _query)
        : widget.api.organisers(city: _city, query: _query, offset: offset);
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
        _items = page.items;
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

  Future<void> _pickCity() async {
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            CityPickerScreen(selected: _city.isEmpty ? null : _city),
      ),
    );
    if (city == null || !mounted) return;
    _city = city;
    await _load();
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _addMine() async {
    if (!mayWrite(context, 'add a listing')) return;
    await _open(
      _category.role != null
          ? PersonForm(first: _category.role, api: widget.api)
          : PlaceForm(kind: _category.kind!, api: widget.api),
    );
    if (mounted) await _load(keep: true);
  }

  String? get _addLabel => switch (_category) {
    CommunityCategory(:final role?) =>
      'List yourself as ${role.oneOf}',
    CommunityCategory.academies => 'Add your academy',
    CommunityCategory.boxCricket => 'Add your box cricket or nets',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_category.title)),
      bottomNavigationBar: _addLabel == null || _loading || _error != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  onPressed: _addMine,
                  child: Text(_addLabel!, textAlign: TextAlign.center),
                ),
              ),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: _onSearch,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search by name',
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          _filters(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _filters() => Container(
    alignment: Alignment.centerLeft,
    child: _chips(),
  );

  Widget _chips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Row(
      spacing: 8,
      children: [
        InputChip(
          avatar: const Icon(Icons.place_outlined, size: 18),
          label: Text(_city.isEmpty ? 'All cities' : _city),
          onPressed: _pickCity,
          onDeleted: _city.isEmpty
              ? null
              : () {
                  _city = '';
                  _load();
                },
          deleteButtonTooltipMessage: 'All cities',
        ),
        if (_category.role != null)
          for (final (i, day) in weekDays.indexed)
            ChoiceChip(
              label: Text(day),
              selected: _day == i + 1,
              onSelected: (on) {
                _day = on ? i + 1 : null;
                _load();
              },
            ),
      ],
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                itemCount: _items.length + (_next == null ? 0 : 1),
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) => i < _items.length
                    ? _card(_items[i])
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
    final filtered = _city.isNotEmpty || _query.isNotEmpty || _day != null;
    return EmptyState(
      icon: _category.icon,
      title: filtered
          ? 'Nobody found'
          : _category == CommunityCategory.organisers
          ? 'No organisers yet'
          : 'Be the first here',
      body: filtered
          ? 'Try another name${_category.role != null ? ', city or day' : ' or city'}.'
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
                _query = _city = '';
                _day = null;
                _load();
              },
              child: const Text('Show all'),
            )
          : null,
    );
  }

  Widget _card(Object item) => switch (item) {
    CommunityPerson() => _ListingCard(
      leading: PersonAvatar(
        name: item.name,
        url: item.avatarUrl,
        radius: 24,
      ),
      title: item.name,
      verified: item.verified,
      lines: [item.city, workLine(item, _category.role!)],
      onTap: () => _open(
        PersonListingScreen(
          person: item,
          role: _category.role,
          api: widget.api,
        ),
      ),
    ),
    CommunityOrganiser() => _ListingCard(
      leading: PersonAvatar(
        name: item.name,
        url: item.avatarUrl,
        radius: 24,
      ),
      title: item.name,
      lines: [
        item.city,
        '${item.tournaments} ${item.tournaments == 1 ? 'tournament' : 'tournaments'}',
      ],
      extra: item.reviewCount == 0
          ? null
          : RatingLine(rating: item.rating, count: item.reviewCount),
      onTap: () => _open(OrganiserProfileScreen(userId: item.id)),
    ),
    CommunityPlace() => _ListingCard(
      leading: _PlaceIcon(_category.icon),
      title: item.name,
      lines: [item.address, item.city],
      onTap: () => _open(PlaceListingScreen(place: item, api: widget.api)),
    ),
    final CommunityGround item => _ListingCard(
      leading: _PlaceIcon(_category.icon),
      title: item.name,
      lines: [
        item.city,
        if (item.matches > 0)
          '${item.matches} ${item.matches == 1 ? 'match' : 'matches'} played here',
      ],
      trailing: Icons.directions_rounded,
      trailingLabel: 'Open in Maps',
      onTap: () => openMap(
        context,
        '${item.name}, ${item.city}',
        open: widget.openLink,
      ),
    ),
    _ => const SizedBox.shrink(),
  };
}

class _PlaceIcon extends StatelessWidget {
  const _PlaceIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      color: AppColors.iosCardElevated,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, color: AppColors.teal),
  );
}

class _ListingCard extends StatelessWidget {
  const _ListingCard({
    required this.leading,
    required this.title,
    required this.lines,
    required this.onTap,
    this.verified = false,
    this.extra,
    this.trailing = Icons.chevron_right_rounded,
    this.trailingLabel,
  });

  final Widget leading;
  final String title;
  final List<String> lines;
  final VoidCallback onTap;
  final bool verified;
  final Widget? extra;
  final IconData trailing;
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.iosCard,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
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
                    if (line.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          line,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                  if (extra != null) ...[const SizedBox(height: 4), extra!],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              trailing,
              color: AppColors.textMuted,
              semanticLabel: trailingLabel,
            ),
          ],
        ),
      ),
    ),
  );
}
