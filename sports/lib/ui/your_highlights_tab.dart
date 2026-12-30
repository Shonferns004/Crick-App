import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../data/highlight_api.dart';
import '../state/app_state.dart';
import 'highlight_screen.dart';
import 'highlight_widgets.dart';
import 'match_highlights_screen.dart';
import 'phone_go_live_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// The Highlights tab of "Your cricket": every highlight, narrowed by
/// tournament, team, player or match.
class HighlightsTab extends StatelessWidget {
  const HighlightsTab({super.key, this.api = const HighlightApi()});

  final HighlightApi api;

  @override
  Widget build(BuildContext context) => HighlightList(
    api: api,
    showFilters: true,
    bottomPadding: AppLayout.navClearance,
  );
}

/// A list of highlights that loads more as it is scrolled.
class HighlightList extends StatefulWidget {
  const HighlightList({
    super.key,
    this.api = const HighlightApi(),
    this.fixed = const {},
    this.showFilters = false,
    this.bottomPadding = 28,
  });

  final HighlightApi api;

  /// Always applied, such as the tournament on a tournament's own page.
  final Map<String, String> fixed;
  final bool showFilters;
  final double bottomPadding;

  @override
  State<HighlightList> createState() => _HighlightListState();
}

class _HighlightListState extends State<HighlightList>
    with AutomaticKeepAliveClientMixin {
  /// The name of a filter in the list's address, its kind and its chip.
  static const _filters = [
    ('tournament', 'tournaments', 'Tournament'),
    ('team', 'teams', 'Team'),
    ('player', 'players', 'Player'),
    ('match', 'matches', 'Match'),
  ];

  final Map<String, Named> _chosen = {};
  List<Highlight> _items = [];
  String? _next;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _request = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, String> get _filter => {
    ...widget.fixed,
    for (final entry in _chosen.entries) entry.key: entry.value.id,
  };

  /// [quiet] keeps the list on screen while it is fetched again.
  Future<void> _load({bool quiet = false}) async {
    final request = ++_request;
    setState(() {
      _loading = !quiet || _items.isEmpty;
      _loadingMore = false;
      _error = null;
    });
    try {
      final page = await widget.api.list(filter: _filter);
      if (!mounted || request != _request) return;
      setState(() {
        _items = page.items;
        _next = page.nextCursor;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        if (_items.isEmpty || !quiet) {
          _items = [];
          _error = friendlyError(error, 'Could not load the highlights.');
        }
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _next;
    if (cursor == null || _loadingMore || _loading) return;
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.api.list(filter: _filter, cursor: cursor);
      if (!mounted || request != _request) return;
      final known = {for (final item in _items) item.id};
      setState(() {
        _items = [
          ..._items,
          for (final item in page.items)
            if (!known.contains(item.id)) item,
        ];
        _next = page.nextCursor;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted && request == _request) setState(() => _loadingMore = false);
    }
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.vertical && metrics.extentAfter < 400) _loadMore();
    return false;
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _choose(String key, String kind, String title) async {
    final List<Named> options;
    try {
      options = (await widget.api.filters())[kind] ?? const [];
    } catch (error) {
      if (mounted) _toast(friendlyError(error));
      return;
    }
    if (!mounted) return;
    if (options.isEmpty) return _toast('There are no highlights yet.');
    final picked = await pickNamed(context, title: title, options: options);
    if (picked == null || !mounted) return;
    setState(() => _chosen[key] = picked);
    await _load();
  }

  Future<void> _open(Widget page) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => page),
    );
    if (mounted && changed == true) _load(quiet: true);
  }

  Future<void> _add() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhoneMatchPickerScreen(
          title: 'Add highlights',
          hint: 'Select the match',
          pageFor: (match) => MatchHighlightsScreen(
            matchId: match.matchId,
            title: '${match.teamAName} vs ${match.teamBName}',
            api: widget.api,
          ),
        ),
      ),
    );
    if (mounted) _load(quiet: true);
  }

  Widget _chips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 4, 8, 2),
    child: Row(
      children: [
        for (final (key, kind, title) in _filters)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  _chosen[key]?.name ?? title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              selected: _chosen.containsKey(key),
              showCheckmark: false,
              selectedColor: AppColors.teal.withValues(alpha: 0.22),
              onPressed: () => _choose(key, kind, title),
              onDeleted: _chosen.containsKey(key)
                  ? () {
                      setState(() => _chosen.remove(key));
                      _load();
                    }
                  : null,
            ),
          ),
      ],
    ),
  );

  /// Something in place of the list that can still be pulled to refresh.
  Widget _only(Widget child) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(16, 48, 16, widget.bottomPadding),
    children: [child],
  );

  Widget _body() {
    if (_loading) {
      return _only(const Center(child: CircularProgressIndicator()));
    }
    if (_error case final error?) {
      return _only(
        EmptyState(
          icon: Icons.cloud_off_rounded,
          title: 'Could not load the highlights',
          body: error,
          action: FilledButton(
            onPressed: _load,
            child: const Text('Try again'),
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return _only(
        EmptyState(
          icon: Icons.video_library_outlined,
          title: 'No highlights yet',
          body: _chosen.isEmpty
              ? 'Fours, sixes and wickets show here with their video, once '
                    'the organiser adds the YouTube link of a match and the '
                    'scorer marks them.'
              : 'Nothing is marked for this choice yet.',
        ),
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 8, 16, widget.bottomPadding),
      itemCount: _items.length + (_next == null ? 0 : 1),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return HighlightCard(
          highlight: _items[i],
          onTap: () => _open(
            HighlightScreen(
              matchId: _items[i].matchId,
              highlight: _items[i],
              api: widget.api,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final list = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: RefreshIndicator(
        onRefresh: () => _load(quiet: true),
        child: _body(),
      ),
    );
    if (!widget.showFilters) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _chips(),
        if (AppScope.of(context).accessToken.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                label: const Text('Add highlights'),
              ),
            ),
          ),
        Expanded(child: list),
      ],
    );
  }
}
