import 'package:flutter/material.dart';

import 'flow_widgets.dart';
import 'start_match_shared.dart';

/// One player who can be chosen.
class PickablePlayer {
  const PickablePlayer(
    this.id,
    this.name, {
    this.note,
    this.blocked = false,
    this.badges = const [],
  });

  final String id;
  final String name;

  /// "2 of 4 overs", "Bowled the last over".
  final String? note;

  /// Shown, but cannot be chosen; [note] says why.
  final bool blocked;
  final List<String> badges;
}

/// A page to choose one player of a squad: the striker, the next batter, the
/// bowler of an over. Answers the player's id.
class PlayerPickerScreen extends StatefulWidget {
  const PlayerPickerScreen({
    super.key,
    required this.title,
    required this.load,
    this.selected,
    this.onAdd,
    this.foot,
    this.canLeave = true,
    this.heading = 'Playing squad',
    this.done = 'Done',
    this.confirm = false,
    this.search = false,
    this.actions = const [],
  });

  final String title;

  /// Called again after somebody was added.
  final List<PickablePlayer> Function() load;
  final String? selected;

  /// Adds players to the team; the button is hidden without it.
  final Future<void> Function()? onAdd;

  /// A line above the button: "PCC-Thakur: 11/0 at 0.3".
  final String? foot;

  /// Somebody has to be chosen here when it is false.
  final bool canLeave;

  /// Above the list, with the number of players.
  final String heading;
  final String done;

  /// A tap only chooses; the button goes on. Otherwise a tap is enough.
  final bool confirm;

  /// Always shows the search field.
  final bool search;
  final List<Widget> actions;

  @override
  State<PlayerPickerScreen> createState() => _PlayerPickerScreenState();
}

class _PlayerPickerScreenState extends State<PlayerPickerScreen> {
  late List<PickablePlayer> _players = widget.load();
  late String? _chosen = widget.selected;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    await widget.onAdd!();
    if (mounted) setState(() => _players = widget.load());
  }

  void _done() {
    if (_chosen == null) return flowWarn(context, 'Choose a player');
    Navigator.pop(context, _chosen);
  }

  @override
  Widget build(BuildContext context) {
    final words = _search.text.trim().toLowerCase();
    final shown = [
      for (final player in _players)
        if (player.name.toLowerCase().contains(words)) player,
    ];
    return FlowTheme(
      child: PopScope(
        canPop: widget.canLeave,
        child: Builder(
          builder: (context) => Scaffold(
            appBar: FlowAppBar(
              title: widget.title,
              showBack: widget.canLeave,
              actions: widget.actions,
            ),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${widget.heading} (${_players.length})',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (widget.onAdd != null)
                        FlowSmallButton(
                          label: 'Add player',
                          minWidth: 118,
                          onTap: _add,
                        ),
                    ],
                  ),
                ),
                // Nobody needs to search among six people.
                if (widget.search || _players.length > 8)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Quick search',
                        prefixIcon: Icon(Icons.search_rounded, size: 20),
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      for (final player in shown)
                        FlowPlayerRow(
                          key: Key('pick-${player.id}'),
                          id: player.id,
                          name: player.name,
                          note: player.note,
                          badges: player.badges,
                          selected: _chosen == player.id,
                          onTap: player.blocked
                              ? null
                              : () {
                                  setState(() => _chosen = player.id);
                                  if (!widget.confirm) {
                                    Navigator.pop(context, player.id);
                                  }
                                },
                        ),
                      if (shown.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(28),
                          child: FlowSmallPrint(
                            words.isEmpty
                                ? 'Nobody is left to choose. Add a player.'
                                : 'No player has this name.',
                            align: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.foot != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    child: Text(
                      widget.foot!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            bottomNavigationBar: FlowSplitBar(
              label: widget.done,
              onPressed: widget.confirm && _chosen == null ? null : _done,
            ),
          ),
        ),
      ),
    );
  }
}
