import 'package:flutter/material.dart';

import '../data/repository.dart';
import '../state/app_state.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'theme.dart';
import 'widgets.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, this.title = 'Stats', this.embedded = false});

  final String title;

  /// Shown as a tab of "Your cricket", without its own title bar.
  final bool embedded;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  List<PlayerAggregate> _rows = [];
  int _matches = 0;
  bool _loading = true;
  bool _started = false;
  int _mode = 0; // 0 runs, 1 wickets, 2 sixes

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    final rows = await state.repository.leaderboard();
    final matches = await state.repository.getMatches();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _matches = matches.length;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sorted = [..._rows];
    sorted.sort(
      (a, b) => switch (_mode) {
        1 => b.wickets.compareTo(a.wickets),
        2 => b.sixes.compareTo(a.sixes),
        _ => b.runs.compareTo(a.runs),
      },
    );
    final value = (PlayerAggregate r) => switch (_mode) {
      1 => '${r.wickets} wkts',
      2 => '${r.sixes} sixes',
      _ => '${r.runs} runs',
    };

    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: Text(widget.title)),
      body: _loading
          ? const StatsSkeleton()
          : ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                widget.embedded ? AppLayout.navClearance : 24,
              ),
              children: [
                StaggeredEntrance(
                  index: 0,
                  child: Row(
                    children: [
                      Expanded(
                        child: StatTile(
                          label: 'Matches scored',
                          value: '$_matches',
                          accent: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatTile(
                          label: 'Players tracked',
                          value: '${_rows.length}',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                StaggeredEntrance(
                  index: 1,
                  child: Row(
                    children: [
                      const Expanded(
                        child: SectionHeader(title: 'Leaderboard'),
                      ),
                      SegmentedButton<int>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const [
                          ButtonSegment(value: 0, label: Text('Runs')),
                          ButtonSegment(value: 1, label: Text('Wkts')),
                          ButtonSegment(value: 2, label: Text('Sixes')),
                        ],
                        selected: {_mode},
                        onSelectionChanged: (s) =>
                            setState(() => _mode = s.first),
                      ),
                    ],
                  ),
                ),
                if (sorted.isEmpty)
                  const EmptyState(
                    icon: Icons.leaderboard_outlined,
                    title: 'No stats yet',
                    body: 'Score a match and the leaderboard builds itself from ball-by-ball data.',
                  )
                else
                  ...sorted.asMap().entries.map((entry) {
                    final i = entry.key;
                    final r = entry.value;
                    return StaggeredEntrance(
                      index: 2 + i,
                      child: Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: i == 0
                                ? scheme.secondaryContainer
                                : scheme.surfaceContainerHighest,
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          title: Text(
                            r.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${r.runs} runs · ${r.wickets} wkts · ${r.fours}×4 · ${r.sixes}×6',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: Text(
                            value(r),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
