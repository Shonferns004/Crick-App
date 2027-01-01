import 'package:flutter/material.dart';

import '../data/models.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';

/// Captain, wicket keeper and 12th man of one side, each on its own page of a
/// slider. All three can be left open.
class CaptainKeeperScreen extends StatefulWidget {
  const CaptainKeeperScreen({
    super.key,
    required this.draft,
    required this.team,
    required this.playing,
  });

  final StartMatchDraft draft;
  final Team team;

  /// The chosen squad; the 12th man is one of the others.
  final Set<String> playing;

  @override
  State<CaptainKeeperScreen> createState() => _CaptainKeeperScreenState();
}

class _CaptainKeeperScreenState extends State<CaptainKeeperScreen> {
  static const _titles = ['Captain', 'Wicket keeper', '12th man'];

  final _pages = PageController();
  int _page = 0;

  late final List<Player> _team =
      widget.draft.squads[widget.team.id] ?? const [];
  late final _squad = [
    for (final player in _team)
      if (widget.playing.contains(player.id)) player,
  ];
  late final _rest = [
    for (final player in _team)
      if (!widget.playing.contains(player.id)) player,
  ];

  /// Player ids, in the order of [_titles]. Only the captain the team has is
  /// chosen from the start; keeper and 12th man are different in every match.
  late final List<String?> _chosen = [
    _in(_squad, widget.draft.captains[widget.team.id] ?? widget.team.captainId),
    _in(_squad, widget.draft.keepers[widget.team.id]),
    _in(_rest, widget.draft.twelfthMen[widget.team.id]),
  ];

  String? _in(List<Player> players, String? id) =>
      players.any((player) => player.id == id) ? id : null;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(int page) => _pages.animateToPage(
    page,
    duration: const Duration(milliseconds: 380),
    curve: Curves.easeInOut,
  );

  void _done() {
    final id = widget.team.id;
    final draft = widget.draft;
    for (final (i, people) in [
      draft.captains,
      draft.keepers,
      draft.twelfthMen,
    ].indexed) {
      final chosen = _chosen[i];
      chosen == null ? people.remove(id) : people[id] = chosen;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: const FlowAppBar(title: 'Captain, WK, 12th man'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: FlowSlider(
              labels: _titles,
              controller: _pages,
              page: _page,
              onTap: _show,
            ),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (page) => setState(() => _page = page),
              children: [
                for (var i = 0; i < _titles.length; i++)
                  _People(
                    key: PageStorageKey(_titles[i]),
                    players: i == 2 ? _rest : _squad,
                    chosen: _chosen[i],
                    // The captain is found at a glance.
                    search: i > 0,
                    empty: 'Everybody of the team is in the squad.',
                    onTap: (id) => setState(
                      () => _chosen[i] = _chosen[i] == id ? null : id,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: FlowSplitBar(label: 'Done', onPressed: _done),
    ),
  );
}

/// One page of the slider.
class _People extends StatefulWidget {
  const _People({
    super.key,
    required this.players,
    required this.chosen,
    required this.search,
    required this.empty,
    required this.onTap,
  });

  final List<Player> players;
  final String? chosen;
  final bool search;
  final String empty;
  final ValueChanged<String> onTap;

  @override
  State<_People> createState() => _PeopleState();
}

class _PeopleState extends State<_People> with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final words = _search.text.trim().toLowerCase();
    final shown = [
      for (final player in widget.players)
        if (player.name.toLowerCase().contains(words)) player,
    ];
    return Column(
      children: [
        if (widget.search && widget.players.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: FlowSearchField(
              controller: _search,
              onChanged: (_) => setState(() {}),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              for (final player in shown)
                FlowPlayerRow(
                  key: Key('person-${player.id}'),
                  id: player.id,
                  name: player.name,
                  selected: widget.chosen == player.id,
                  onTap: () => widget.onTap(player.id),
                ),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: FlowSmallPrint(
                    words.isEmpty ? widget.empty : 'No player has this name.',
                    align: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
