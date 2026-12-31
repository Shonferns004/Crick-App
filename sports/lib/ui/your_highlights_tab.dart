import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/friendly_error.dart';
import '../data/highlight_api.dart';
import '../data/saved_highlights.dart';
import '../state/app_state.dart';
import 'highlight_screen.dart';
import 'highlight_widgets.dart';
import 'highlights_guide_screen.dart';
import 'match_highlights_screen.dart';
import 'phone_go_live_screen.dart';
import 'share_sheet.dart';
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

  static const _events = [
    ('Sixes', 'six'),
    ('Fours', 'four'),
    ('Wickets', 'wicket,catch'),
    ('Milestones', 'milestone'),
  ];

  final Map<String, Named> _chosen = {};

  /// One of [_events]; null for every kind.
  String? _event;

  /// Only what this person keeps on the phone.
  bool _saved = false;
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
    if (widget.showFilters) SavedHighlights.load().ignore();
    _load();
  }

  Map<String, String> get _filter => {
    ...widget.fixed,
    'event': ?_event,
    if (_saved) 'ids': SavedHighlights.ids.value.join(','),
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
      if (_saved) await SavedHighlights.load();
      // Nothing is saved: an empty list would give everything.
      final page = _saved && SavedHighlights.ids.value.isEmpty
          ? (items: const <Highlight>[], nextCursor: null)
          : await widget.api.list(filter: _filter);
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

  Future<void> _open(Highlight highlight) async {
    final saved = SavedHighlights.ids.value;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => HighlightScreen(
          matchId: highlight.matchId,
          highlight: highlight,
          queue: _items,
          api: widget.api,
        ),
      ),
    );
    if (!mounted) return;
    final others = _saved && !listEquals(saved, SavedHighlights.ids.value);
    if (changed == true || others) _load(quiet: true);
  }

  Future<void> _share(Highlight highlight) async {
    if (await shareWithPhone(highlight.shareText)) return;
    await Clipboard.setData(ClipboardData(text: highlight.shareText));
    if (mounted) _toast('Highlight link copied');
  }

  void _pickKind({String? event, bool saved = false}) {
    if (_event == event && _saved == saved) return;
    setState(() {
      _event = event;
      _saved = saved;
    });
    _load();
  }

  /// All, saved, and the kinds of moments.
  Widget _kinds() {
    Widget chip(String label, bool selected, VoidCallback onTap, [IconData? icon]) =>
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            avatar: icon == null
                ? null
                : Icon(
                    icon,
                    size: 17,
                    color: selected ? AppColors.teal : AppColors.textMuted,
                  ),
            label: Text(label),
            selected: selected,
            showCheckmark: false,
            selectedColor: AppColors.neonSoft,
            side: BorderSide(
              color: selected ? AppColors.teal : AppColors.iosHairline,
            ),
            onSelected: (_) => onTap(),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
      child: Row(
        children: [
          chip('All', _event == null && !_saved, _pickKind),
          chip(
            'Saved',
            _saved,
            () => _pickKind(saved: true),
            Icons.bookmark_rounded,
          ),
          for (final (label, code) in _events)
            chip(label, _event == code, () => _pickKind(event: code)),
        ],
      ),
    );
  }

  void _howItWorks() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => HighlightsGuideScreen(
        onStart: AppScope.of(context).accessToken.isEmpty ? null : _add,
      ),
    ),
  );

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
              selectedColor: AppColors.neonSoft,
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

  bool get _canAdd =>
      widget.showFilters && AppScope.of(context).accessToken.isNotEmpty;

  /// Plays the whole list one after the other, or adds to it.
  Widget _listHead() => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_items.length > 1)
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
            onPressed: () => _open(_items.first),
            icon: const Icon(Icons.play_arrow_rounded, size: 21),
            label: const Text('Play all'),
          ),
        if (_canAdd)
          TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: const Text('Add highlights'),
          ),
        if (widget.showFilters)
          IconButton(
            tooltip: 'How it works',
            onPressed: _howItWorks,
            icon: const Icon(Icons.help_outline_rounded, size: 21),
          ),
      ],
    ),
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
          icon: _saved
              ? Icons.bookmark_border_rounded
              : Icons.video_library_outlined,
          title: _saved ? 'Nothing saved yet' : 'No highlights yet',
          body: _saved
              ? 'Tap the bookmark on a highlight to find it here again.'
              : _chosen.isEmpty && _event == null
              ? 'Fours, sixes and wickets show here with their video, once '
                    'the organiser adds the YouTube link of a match and the '
                    'scorer marks them.'
              : 'Nothing is marked for this choice yet.',
          action: _saved
              ? null
              : Column(
                  children: [
                    FilledButton(
                      onPressed: _howItWorks,
                      child: const Text('See how it works'),
                    ),
                    if (_canAdd)
                      TextButton.icon(
                        onPressed: _add,
                        icon: const Icon(
                          Icons.add_circle_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('Add highlights'),
                      ),
                  ],
                ),
        ),
      );
    }
    final head = widget.showFilters || _items.length > 1 ? 1 : 0;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 8, 16, widget.bottomPadding),
      itemCount: head + _items.length + (_next == null ? 0 : 1),
      itemBuilder: (context, row) {
        if (row < head) return _listHead();
        final i = row - head;
        if (i == _items.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final item = _items[i];
        return HighlightCard(
          highlight: item,
          compact: false,
          onTap: () => _open(item),
          onShare: () => _share(item),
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
        _kinds(),
        if (!_saved) _chips(),
        Expanded(child: list),
      ],
    );
  }
}
