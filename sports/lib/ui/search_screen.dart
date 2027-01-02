import 'dart:async';

import 'package:flutter/material.dart';

import '../data/community_api.dart';
import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/player_api.dart';
import '../data/search_api.dart';
import '../data/tournament_api.dart';
import '../domain/live_score.dart';
import '../state/app_state.dart';
import 'community_cards.dart';
import 'community_list_screen.dart';
import 'community_screen.dart';
import 'cricket_screen.dart';
import 'discover_screen.dart';
import 'looking_screen.dart';
import 'match_page.dart';
import 'matches_screen.dart';
import 'person_avatar.dart';
import 'player_card.dart';
import 'skeletons.dart';
import 'stats_screen.dart';
import 'team_detail_screen.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';
import 'widgets.dart';
import 'your_tournaments_tab.dart' show TournamentBrowseCard;

/// Where the search looks, in the order of its tabs.
enum SearchTab {
  players('Players'),
  teams('Teams'),
  tournaments('Tournaments'),
  matches('Matches'),
  grounds('Grounds', CommunityCategory.grounds),
  scorers('Scorers', CommunityCategory.scorers),
  umpires('Umpires', CommunityCategory.umpires),
  commentators('Commentators', CommunityCategory.commentators),
  organisers('Organisers', CommunityCategory.organisers),
  academies('Academies', CommunityCategory.academies),
  clubs('Clubs', CommunityCategory.clubs),
  associations('Associations', CommunityCategory.associations),
  streamers('Streamers', CommunityCategory.streamers),
  boxCricket('Box cricket', CommunityCategory.boxCricket);

  const SearchTab(this.label, [this.category]);

  final String label;

  /// The list of the Community this tab searches.
  final CommunityCategory? category;
}

/// Lower case, and only the words: "Lions, XI" finds "lions xi".
List<String> _wordsOf(String text) => text
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true))
    .where((word) => word.isNotEmpty)
    .toList();

/// The [items] with every word of [query] in their [text]; names that begin
/// with it come first.
List<T> _found<T>(
  Iterable<T> items,
  String query,
  String Function(T item) text,
) {
  final words = _wordsOf(query);
  final start = words.join(' ');
  final first = <T>[];
  final rest = <T>[];
  for (final item in items) {
    final plain = text(item).toLowerCase();
    if (words.isEmpty || !words.every(plain.contains)) continue;
    (plain.startsWith(start) ? first : rest).add(item);
  }
  return [...first, ...rest];
}

/// Searches everything: first a place to look in is chosen ("ravi in:
/// Players"), then the results of all places are beside each other in tabs.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    this.api = const SearchApi(),
    this.community = const CommunityApi(),
    this.tournaments,
  });

  final SearchApi api;
  final CommunityApi community;
  final TournamentApi? tournaments;

  /// The page comes up softly in place of the one with the search field.
  static Route<void> route() => PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (_, _, _) => const SearchScreen(),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
  );

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  /// The results that are shown; null while somebody types.
  ({String query, SearchTab tab, int round})? _shown;
  int _round = 0;

  String get _query => _text.text.trim();

  @override
  void initState() {
    super.initState();
    unawaited(RecentSearches.load());
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Tapping into the text means: search for something else.
  void _onFocus() {
    if (_focus.hasFocus && _shown != null) setState(() => _shown = null);
  }

  void _search(String query, [SearchTab tab = SearchTab.players]) {
    final plain = query.trim();
    if (plain.isEmpty) return;
    _focus.unfocus();
    unawaited(RecentSearches.add(plain));
    setState(() {
      _text.text = plain;
      _shown = (query: plain, tab: tab, round: ++_round);
    });
  }

  void _clear() {
    _text.clear();
    setState(() => _shown = null);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _bar(),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: shown != null
                    ? _SearchResults(
                        key: ValueKey(shown.round),
                        query: shown.query,
                        first: shown.tab,
                        screen: widget,
                      )
                    : _query.isEmpty
                    ? _Idle(
                        key: const ValueKey('idle'),
                        onSearch: _search,
                      )
                    : _places(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar() => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: AppColors.iosCard,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: Row(
              children: [
                const SizedBox(width: 14),
                Icon(Icons.search_rounded, size: 21, color: AppColors.grey),
                const SizedBox(width: 10),
                Expanded(
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (_text.text.isEmpty) const _Hint(),
                      TextField(
                        controller: _text,
                        focusNode: _focus,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        maxLength: 60,
                        onChanged: (_) => setState(() => _shown = null),
                        onSubmitted: _search,
                        style: const TextStyle(fontSize: 15),
                        decoration: const InputDecoration(
                          counterText: '',
                          filled: false,
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_text.text.isEmpty)
                  const SizedBox(width: 14)
                else
                  IconButton(
                    tooltip: 'Clear',
                    onPressed: _clear,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  /// "ravi  in: Players", one row for each place to look in.
  Widget _places() => ListView.separated(
    key: const ValueKey('places'),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: const EdgeInsets.only(top: 4, bottom: 24),
    itemCount: SearchTab.values.length,
    separatorBuilder: (_, _) => Divider(
      height: 1,
      indent: 52,
      color: AppColors.iosHairline.withValues(alpha: 0.6),
    ),
    itemBuilder: (context, i) {
      final tab = SearchTab.values[i];
      return Semantics(
        button: true,
        label: 'Search $_query in ${tab.label}',
        excludeSemantics: true,
        onTap: () => _search(_query, tab),
        child: InkWell(
          onTap: () => _search(_query, tab),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 11, 16, 11),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 20, color: AppColors.grey),
                const SizedBox(width: 14),
                Flexible(
                  child: Text(
                    _query,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.iosCard,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.iosHairline),
                  ),
                  child: Text.rich(
                    TextSpan(
                      text: 'in: ',
                      style: TextStyle(color: AppColors.textMuted),
                      children: [
                        TextSpan(
                          text: tab.label,
                          style: TextStyle(
                            color: AppColors.teal,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13),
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

/// What can be searched, one after the other, in the empty field.
class _Hint extends StatefulWidget {
  const _Hint();

  @override
  State<_Hint> createState() => _HintState();
}

class _HintState extends State<_Hint> {
  static const _what = ['players', 'teams', 'tournaments', 'matches', 'grounds', 'umpires'];
  Timer? _timer;
  int _at = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) _timer?.cancel();
    if (still || (_timer?.isActive ?? false)) return;
    _timer = Timer.periodic(const Duration(milliseconds: 2600), (_) {
      if (mounted) setState(() => _at = (_at + 1) % _what.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Row(
      children: [
        Text(
          'Search for ',
          style: TextStyle(fontSize: 15, color: AppColors.textMuted),
        ),
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            layoutBuilder: (now, before) => Stack(
              alignment: Alignment.centerLeft,
              children: [...before, ?now],
            ),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.5),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: Text(
              _what[_at],
              key: ValueKey(_at),
              maxLines: 1,
              style: TextStyle(fontSize: 15, color: AppColors.textMuted),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Before anything is typed: the last searches, and the big lists.
class _Idle extends StatelessWidget {
  const _Idle({super.key, required this.onSearch});

  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context) {
    final rows = <(IconData, String, Widget)>[
      (Icons.groups_outlined, 'Teams', const TeamsScreen()),
      (Icons.sports_cricket_outlined, 'Matches', const MatchesScreen()),
      (
        Icons.emoji_events_outlined,
        'Tournaments',
        const CricketScreen(firstTab: 1),
      ),
      (Icons.leaderboard_outlined, 'Leaderboard', const StatsScreen()),
      (Icons.campaign_outlined, 'Looking for', const LookingScreen()),
      (Icons.diversity_3_outlined, 'Community', const CommunityScreen()),
    ];
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        ValueListenableBuilder(
          valueListenable: RecentSearches.all,
          builder: (context, recent, _) => recent.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: _Heading('Recent')),
                        const TextButton(
                          onPressed: RecentSearches.clear,
                          child: Text('Clear'),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final query in recent)
                          ActionChip(
                            avatar: Icon(
                              Icons.history_rounded,
                              size: 17,
                              color: AppColors.grey,
                            ),
                            label: Text(query),
                            onPressed: () => onSearch(query),
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                  ],
                ),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: _Heading('Go to'),
        ),
        Material(
          color: AppColors.iosCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: AppColors.iosHairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, (icon, label, page)) in rows.indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 54),
                ListTile(
                  dense: true,
                  leading: Icon(icon, size: 22, color: AppColors.teal),
                  title: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: AppColors.grey,
                  ),
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => page)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: AppText.titleMd);
}

/// Every place that was searched, as tabs beside each other.
class _SearchResults extends StatefulWidget {
  const _SearchResults({
    super.key,
    required this.query,
    required this.first,
    required this.screen,
  });

  final String query;
  final SearchTab first;
  final SearchScreen screen;

  @override
  State<_SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<_SearchResults> {
  /// For the matches and the members; read once for all tabs.
  Map<String, Team> _teams = const {};
  List<Player> _players = const [];
  Future<void>? _local;

  Future<void> _readLocal() => _local ??= () async {
    final repo = AppScope.of(context).repository;
    final (teams, players) = await (repo.getTeams(), repo.getPlayers()).wait;
    _teams = {for (final team in teams) team.id: team};
    _players = players;
  }();

  Future<CommunityPage<Object>> _load(SearchTab tab, int offset) async {
    final query = widget.query;
    final community = widget.screen.community;
    switch (tab) {
      case SearchTab.players:
        return _playersFrom(offset);
      case SearchTab.teams:
        await _readLocal();
        return (
          items: _found(
            _teams.values,
            query,
            (team) => '${team.name} ${team.shortName} ${team.city}',
          ),
          next: null,
        );
      case SearchTab.matches:
        final repo = AppScope.of(context).repository;
        await _readLocal();
        final matches = await repo.getMatches(limit: 1 << 20);
        String name(String id) => _teams[id]?.name ?? '';
        return (
          items: _found(
            matches,
            query,
            (match) =>
                '${name(match.teamAId)} ${name(match.teamBId)} '
                '${match.tournament} ${match.venue} ${match.id}',
          ),
          next: null,
        );
      case SearchTab.tournaments:
        final page = await (widget.screen.tournaments ?? TournamentApi())
            .browse(
              token: AppScope.of(context).session?.token,
              query: query,
              offset: offset,
            );
        return (items: page.items, next: page.nextOffset);
      default:
        final category = tab.category!;
        if (category.role case final role?) {
          return community.people(role, query: query, offset: offset);
        }
        if (category.kind case final kind?) {
          return community.places(kind, query: query, offset: offset);
        }
        return category == CommunityCategory.grounds
            ? community.grounds(query: query)
            : community.organisers(query: query, offset: offset);
    }
  }

  /// A server older than this app, or none at all: the squads on this phone.
  Future<CommunityPage<Object>> _playersFrom(int offset) async {
    try {
      return await widget.screen.api.players(widget.query, offset: offset);
    } catch (error) {
      if (offset > 0) rethrow;
      await _readLocal();
      final found = _found(_players, widget.query, (p) => p.name);
      if (found.isEmpty && !communityMissing(error)) rethrow;
      return (
        items: [
          for (final player in found)
            FoundPlayer(
              name: player.name,
              playerId: player.id,
              role: player.role.label,
              city: _teams[player.teamId]?.city ?? '',
              teams: [?_teams[player.teamId]],
            ),
        ],
        next: null,
      );
    }
  }

  void _open(Widget page) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => page));

  Widget _card(SearchTab tab, Object item) => switch (item) {
    final FoundPlayer player => _PlayerRow(player),
    final Team team => _TeamRow(team, _players),
    final Match match => _MatchRow(
      match: match,
      teamA: _teams[match.teamAId],
      teamB: _teams[match.teamBId],
    ),
    final BrowseTournament cup => TournamentBrowseCard(
      item: cup,
      onTap: () => _open(TournamentDetailScreen(tournament: cup.tournament)),
    ),
    _ => CommunityCard(
      item: item,
      category: tab.category!,
      api: widget.screen.community,
    ),
  };

  (String, Widget) _all(SearchTab tab) => switch (tab) {
    SearchTab.players => ('Find cricketers', const DiscoverScreen()),
    SearchTab.teams => ('All teams', const TeamsScreen()),
    SearchTab.matches => ('All matches', const MatchesScreen()),
    SearchTab.tournaments => (
      'All tournaments',
      const CricketScreen(firstTab: 1),
    ),
    _ => (
      'All ${tab.label.toLowerCase()}',
      CommunityListScreen(category: tab.category!, api: widget.screen.community),
    ),
  };

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: SearchTab.values.length,
    initialIndex: widget.first.index,
    child: Column(
      children: [
        TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tabs: [for (final tab in SearchTab.values) Tab(text: tab.label)],
        ),
        Expanded(
          child: TabBarView(
            children: [
              for (final tab in SearchTab.values)
                _ResultList(
                  tab: tab,
                  query: widget.query,
                  load: (offset) => _load(tab, offset),
                  card: (item) => _card(tab, item),
                  all: _all(tab),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// One tab of the results. It keeps what it has found.
class _ResultList extends StatefulWidget {
  const _ResultList({
    required this.tab,
    required this.query,
    required this.load,
    required this.card,
    required this.all,
  });

  final SearchTab tab;
  final String query;
  final Future<CommunityPage<Object>> Function(int offset) load;
  final Widget Function(Object item) card;

  /// The whole list, for when nothing was found.
  final (String, Widget) all;

  @override
  State<_ResultList> createState() => _ResultListState();
}

class _ResultListState extends State<_ResultList>
    with AutomaticKeepAliveClientMixin {
  List<Object> _items = const [];
  int? _next;
  bool _loading = true;
  bool _more = false;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      // The first frame of the page comes first.
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
      final page = await widget.load(0);
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _next = page.next;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _again() {
    setState(() {
      _loading = true;
      _error = null;
    });
    _load();
  }

  Future<void> _loadMore() async {
    final next = _next;
    if (next == null || _more) return;
    _more = true;
    try {
      final page = await widget.load(next);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _next = page.next;
      });
    } catch (_) {
      // Scrolling again tries again.
    } finally {
      _more = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      return widget.tab == SearchTab.matches ||
              widget.tab == SearchTab.tournaments
          ? const MatchListSkeleton()
          : const TeamListSkeleton();
    }
    if (_items.isEmpty) return _nothing();
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical &&
            notification.metrics.extentAfter < 500) {
          _loadMore();
        }
        return false;
      },
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        itemCount: _items.length + (_next == null ? 0 : 1),
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) => i < _items.length
            ? widget.card(_items[i])
            : const Padding(
                padding: EdgeInsets.all(12),
                child: Center(
                  child: SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _nothing() {
    final what = widget.tab.label.toLowerCase();
    final error = _error;
    if (error != null && !communityMissing(error)) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not search',
        body: friendlyError(error, 'Please try again.'),
        action: FilledButton(onPressed: _again, child: const Text('Retry')),
      );
    }
    final (label, page) = widget.all;
    return EmptyState(
      icon: Icons.search_off_rounded,
      title: 'No $what found',
      body: 'Nothing in $what matches “${widget.query}”. Check the spelling, or look in another tab.',
      action: CardPill(
        label: label,
        icon: Icons.arrow_forward_rounded,
        onPressed: () => Navigator.of(
          context,
        ).push<void>(MaterialPageRoute(builder: (_) => page)),
      ),
    );
  }
}

/// The card around one result.
class _Row extends StatelessWidget {
  const _Row({
    required this.leading,
    required this.title,
    required this.lines,
    required this.onTap,
    this.pill,
  });

  final Widget leading;
  final String title;
  final List<String> lines;
  final VoidCallback onTap;
  final Widget? pill;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.iosCard,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: AppColors.iosHairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final line in lines)
                    if (line.isNotEmpty)
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                ],
              ),
            ),
            if (pill != null) ...[const SizedBox(width: 8), pill!],
          ],
        ),
      ),
    ),
  );
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow(this.player);

  final FoundPlayer player;

  void _open(BuildContext context) {
    final id = player.playerId;
    if (id != null) {
      showPlayerCard(context, playerId: id, name: player.name);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DiscoveryProfileScreen(
          initial: DiscoveryUser.fromJson({
            'id': player.userId,
            'name': player.name,
            'username': player.username,
            'city': player.city,
            'avatarUrl': player.avatarUrl,
            'role': player.role,
          }),
          token: AppScope.of(context).session?.token,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final teams = player.teams;
    return _Row(
      leading: PersonAvatar(
        name: player.name,
        url: player.avatarUrl,
        radius: 23,
      ),
      title: player.name,
      lines: [
        [player.role, player.city].where((t) => t.isNotEmpty).join(' · '),
      ],
      onTap: () => _open(context),
      pill: teams.isEmpty
          ? null
          : CardPill(
              label: teams.length == 1 ? 'Team' : 'Teams',
              onPressed: () => teams.length == 1
                  ? Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => TeamDetailScreen(team: teams.single),
                      ),
                    )
                  : _showTeams(context),
            ),
    );
  }

  void _showTeams(BuildContext context) => _showRows(
    context,
    'Teams of ${player.name}',
    (sheetContext) => [
      for (final team in player.teams)
        ListTile(
          leading: TeamBadge(team: team, size: 42),
          title: Text(
            team.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: team.city.isEmpty ? null : Text(team.city),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () {
            Navigator.pop(sheetContext);
            Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => TeamDetailScreen(team: team)),
            );
          },
        ),
    ],
  );
}

class _TeamRow extends StatelessWidget {
  const _TeamRow(this.team, this.players);

  final Team team;

  /// Everybody on this phone.
  final List<Player> players;

  @override
  Widget build(BuildContext context) {
    final squad = [
      for (final player in players)
        if (player.teamId == team.id) player,
    ];
    final captain = squad.where((p) => p.id == team.captainId).firstOrNull;
    return _Row(
      leading: TeamBadge(team: team, size: 50),
      title: team.name,
      lines: [
        team.city,
        captain == null
            ? '${squad.length} player${squad.length == 1 ? '' : 's'}'
            : 'Captain - ${captain.name}',
      ],
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => TeamDetailScreen(team: team)),
      ),
      pill: squad.isEmpty
          ? null
          : CardPill(
              label: 'Members',
              onPressed: () => _showMembers(context, squad),
            ),
    );
  }

  void _showMembers(BuildContext context, List<Player> squad) {
    // Their photos come from the server; the names are here already.
    final photos = const PlayerApi()
        .squad(team.id)
        .then((found) => {for (final p in found) p.id: p.avatarUrl})
        .catchError((_) => <String, String>{});
    _showRows(
      context,
      team.name,
      (sheetContext) => [
        for (final player in squad)
          ListTile(
            leading: FutureBuilder(
              future: photos,
              builder: (_, answer) => PersonAvatar(
                name: player.name,
                url: answer.data?[player.id] ?? '',
                radius: 20,
              ),
            ),
            title: Text(
              player.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(player.role.label),
            trailing: player.id == team.captainId
                ? Pill(text: 'CAPTAIN', color: AppColors.teal)
                : null,
            onTap: () {
              Navigator.pop(sheetContext);
              showPlayerCard(context, playerId: player.id, name: player.name);
            },
          ),
      ],
    );
  }
}

/// A list that comes up from below: the teams of a player, or the members of
/// a team.
void _showRows(
  BuildContext context,
  String title,
  List<Widget> Function(BuildContext sheetContext) rows,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheetContext) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(title, style: AppText.headlineMd),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.only(
              bottom: 16 + MediaQuery.paddingOf(sheetContext).bottom,
            ),
            children: rows(sheetContext),
          ),
        ),
      ],
    ),
  ),
);

/// A match with the score of both sides, which is read when it is seen.
class _MatchRow extends StatefulWidget {
  const _MatchRow({
    required this.match,
    required this.teamA,
    required this.teamB,
  });

  final Match match;
  final Team? teamA;
  final Team? teamB;

  @override
  State<_MatchRow> createState() => _MatchRowState();
}

class _MatchRowState extends State<_MatchRow> {
  Map<String, LiveScore> _scores = const {};
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_read());
  }

  Future<void> _read() async {
    final repo = AppScope.of(context).repository;
    final scores = await LiveScoreReader(repo).all(widget.match);
    if (!mounted || scores.isEmpty) return;
    setState(
      () => _scores = {for (final score in scores) score.battingTeamId: score},
    );
  }

  @override
  Widget build(BuildContext context) => MatchCard(
    match: widget.match,
    teamA: widget.teamA,
    teamB: widget.teamB,
    scores: _scores,
    onTap: () => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => matchPage(widget.match))),
  );
}
