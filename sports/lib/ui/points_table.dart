import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/match_details.dart';
import '../data/tournament_stats.dart';
import '../domain/net_run_rate.dart';
import 'theme.dart';

/// One team in the points table.
class PointsRow {
  const PointsRow({
    required this.name,
    this.played = 0,
    this.won = 0,
    this.lost = 0,
    this.tied = 0,
    this.noResult = 0,
    this.points = 0,
    this.basePoints = 0,
    this.bonusPoints = 0,
    this.nrrText = '',
    this.totals = const RunRateTotals(),
    this.matches = const [],
  });

  /// A row of the server's points table.
  factory PointsRow.fromJson(Map<String, dynamic> row) {
    int read(String key) => (row[key] as num?)?.toInt() ?? 0;
    return PointsRow(
      name: row['teamName']?.toString() ?? 'Team',
      played: read('played'),
      won: read('won'),
      lost: read('lost'),
      tied: read('tied'),
      noResult: read('noResult'),
      points: read('points'),
      basePoints: read('basePoints'),
      bonusPoints: read('bonusPoints'),
      nrrText: row['nrrText']?.toString() ?? '',
      totals: RunRateTotals(
        runsFor: read('runsFor'),
        ballsFor: read('ballsFor'),
        runsAgainst: read('runsAgainst'),
        ballsAgainst: read('ballsAgainst'),
      ),
      matches: [
        if (row['matches'] is List)
          for (final match in row['matches'] as List)
            if (match is Map) match,
      ],
    );
  }

  /// Worked out on this phone, for matches that are in no schedule.
  factory PointsRow.fromStanding(TeamStanding row) => PointsRow(
    name: row.teamName,
    played: row.played,
    won: row.won,
    lost: row.lost,
    tied: row.tied,
    points: row.points,
    nrrText: row.nrrText,
    totals: RunRateTotals(
      runsFor: row.runsFor,
      ballsFor: row.ballsFaced,
      runsAgainst: row.runsAgainst,
      ballsAgainst: row.ballsBowled,
    ),
  );

  final String name;
  final int played;
  final int won;
  final int lost;
  final int tied;
  final int noResult;
  final int points;
  final int basePoints;
  final int bonusPoints;
  final String nrrText;
  final RunRateTotals totals;

  /// What each match gave: opponentName, result, base and bonus.
  final List<Map<dynamic, dynamic>> matches;
}

/// The points table. A tap on a team shows where its points and net run rate
/// come from; below it are the NRR explanation and calculator.
class PointsTable extends StatefulWidget {
  const PointsTable({super.key, required this.rows});

  final List<PointsRow> rows;

  @override
  State<PointsTable> createState() => _PointsTableState();
}

class _PointsTableState extends State<PointsTable> {
  /// The open team, by name: the order changes after a match.
  String? _open;

  static const _columns = [
    ('M', 21.0),
    ('W', 21.0),
    ('L', 21.0),
    ('T', 21.0),
    ('NR', 23.0),
    ('Pts', 28.0),
    ('NRR', 48.0),
  ];

  Widget _cells(List<Widget> values, {required Widget team, Widget? end}) =>
      Row(
        children: [
          Expanded(child: team),
          const SizedBox(width: 4),
          for (final (i, value) in values.indexed)
            SizedBox(
              width: _columns[i].$2,
              child: FittedBox(fit: BoxFit.scaleDown, child: value),
            ),
          SizedBox(width: 20, child: end),
        ],
      );

  Widget _team(PointsRow row) {
    final scheme = Theme.of(context).colorScheme;
    final open = _open == row.name;
    Text number(int value, {bool strong = false}) => Text(
      '$value',
      style: TextStyle(
        fontSize: 13,
        fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            onTap: () => setState(() => _open = open ? null : row.name),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: _cells(
                team: Text(
                  row.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                end: Icon(
                  open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                [
                  number(row.played),
                  number(row.won),
                  number(row.lost),
                  number(row.tied),
                  number(row.noResult),
                  number(row.points, strong: true),
                  Text(
                    row.nrrText,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: row.nrrText.startsWith('-')
                          ? scheme.onSurfaceVariant
                          : AppColors.teal,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) _Breakdown(row: row),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 14, 12, 12),
                child: Text(
                  'League matches',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                color: scheme.onSurface.withValues(alpha: 0.05),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                  child: _cells([
                    for (final (label, _) in _columns) Text(label),
                  ], team: const Text('Team')),
                ),
              ),
              for (final (i, row) in widget.rows.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 12,
                    endIndent: 12,
                    color: scheme.outlineVariant,
                  ),
                _team(row),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: AppColors.tealSoft,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _explainNrr(context),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'How is NRR calculated?',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Know more',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.onResultTealContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.rows.length > 1) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                const Text(
                  'Can your team qualify?',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Find out how big your next win has to be to pass another '
                  'team on net run rate.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => _NrrCalculator(rows: widget.rows),
                  ),
                  child: const Text('NRR calculator'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Where the points and the net run rate of one team come from.
class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.row});

  final PointsRow row;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    int read(Map<dynamic, dynamic> match, String key) =>
        (match[key] as num?)?.toInt() ?? 0;
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          const SizedBox(width: 10),
          Text(
            value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
    final totals = row.totals;
    return Container(
      color: scheme.onSurface.withValues(alpha: 0.03),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            row.bonusPoints == 0
                ? (row.points == 1 ? '1 point' : '${row.points} points')
                : '${row.points == 1 ? '1 point' : '${row.points} points'}: '
                      '${row.basePoints} from results and '
                      '${row.bonusPoints} bonus',
            style: muted,
          ),
          const SizedBox(height: 4),
          if (totals.ballsFor > 0 || totals.ballsAgainst > 0) ...[
            line(
              'Runs scored',
              '${totals.runsFor} in ${oversText(totals.ballsFor)} ov',
            ),
            line(
              'Runs given',
              '${totals.runsAgainst} in ${oversText(totals.ballsAgainst)} ov',
            ),
          ],
          if (row.played == 0 && row.matches.isEmpty)
            Text('No league match has a result yet.', style: muted),
          for (final match in row.matches)
            line(
              '${switch (match['result']) {
                'won' => 'Won against',
                'lost' => 'Lost to',
                'tied' => 'Tied with',
                _ => 'No result against',
              }} ${match['opponentName'] ?? 'Team'}',
              read(match, 'bonus') == 0
                  ? '${read(match, 'base')} '
                        '${read(match, 'base') == 1 ? 'pt' : 'pts'}'
                  : '${read(match, 'base')} + ${read(match, 'bonus')} bonus',
            ),
        ],
      ),
    );
  }
}

Future<void> _explainNrr(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Net run rate (NRR)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 10),
          Text(
            'Runs scored per over, minus runs given per over, over all league '
            'matches with a result.',
            style: TextStyle(fontSize: 14, height: 1.45),
          ),
          SizedBox(height: 14),
          Text(
            'Example: 320 runs in 40 overs are 8.0 an over. 280 runs given in '
            '40 overs are 7.0 an over. The NRR is +1.000.',
            style: TextStyle(fontSize: 14, height: 1.45),
          ),
          SizedBox(height: 14),
          Text(
            'A team that is all out counts as having batted all its overs. '
            'Matches without a result do not count.',
            style: TextStyle(fontSize: 14, height: 1.45),
          ),
        ],
      ),
    ),
  ),
);

/// How big the next win has to be to pass another team on net run rate.
class _NrrCalculator extends StatefulWidget {
  const _NrrCalculator({required this.rows});

  final List<PointsRow> rows;

  @override
  State<_NrrCalculator> createState() => _NrrCalculatorState();
}

class _NrrCalculatorState extends State<_NrrCalculator> {
  // Most often a team just below looks at the one above it.
  int _team = 1;
  int _opponent = 0;
  int _rival = 0;
  bool _chasing = false;
  final _runs = TextEditingController(text: '160');
  final _overs = TextEditingController(text: '20');

  @override
  void dispose() {
    _runs.dispose();
    _overs.dispose();
    super.dispose();
  }

  Widget _choose(String label, int value, ValueChanged<int> onChanged) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<int>(
          key: ValueKey((label, value)),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final (i, row) in widget.rows.indexed)
              if (label == 'Your team' || i != _team)
                DropdownMenuItem(
                  value: i,
                  child: Text(row.name, overflow: TextOverflow.ellipsis),
                ),
          ],
          onChanged: (chosen) {
            if (chosen != null) setState(() => onChanged(chosen));
          },
        ),
      );

  Widget _number(String label, TextEditingController controller) => TextField(
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(3),
    ],
    decoration: InputDecoration(labelText: label),
    onChanged: (_) => setState(() {}),
  );

  String get _answer {
    final runs = int.tryParse(_runs.text) ?? 0;
    final overs = int.tryParse(_overs.text) ?? 0;
    if (runs < 1 || overs < 1 || overs > mostMatchOvers) {
      return 'Enter the runs and the overs of one innings.';
    }
    final team = widget.rows[_team].totals;
    final rival = widget.rows[_rival].totals;
    final rivalName = widget.rows[_rival].name;
    final opponentName = widget.rows[_opponent].name;
    final balls = overs * 6;
    if (_chasing) {
      final used = mostBallsToChase(
        team: team,
        rival: rival,
        rivalPlays: _rival == _opponent,
        target: runs,
        balls: balls,
      );
      if (used == null) {
        return 'Chasing $runs cannot bring you above $rivalName.';
      }
      if (used == balls) return 'Any win is enough to pass $rivalName.';
      return 'Reach $runs within ${oversText(used)} overs to pass $rivalName.';
    }
    final allowed = mostRunsToAllow(
      team: team,
      rival: rival,
      rivalPlays: _rival == _opponent,
      runs: runs,
      balls: balls,
    );
    if (allowed == null) {
      return '$runs runs are not enough to pass $rivalName. Try a higher score.';
    }
    if (allowed == runs - 1) return 'Any win is enough to pass $rivalName.';
    return 'Keep $opponentName to $allowed runs or fewer to pass $rivalName.';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'NRR calculator',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            _choose('Your team', _team, (chosen) {
              // Your team cannot play or pass itself.
              if (_opponent == chosen) _opponent = _team;
              if (_rival == chosen) _rival = _team;
              _team = chosen;
            }),
            _choose('Next match against', _opponent, (i) => _opponent = i),
            _choose('Team to pass', _rival, (i) => _rival = i),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Bat first')),
                ButtonSegment(value: true, label: Text('Chase')),
              ],
              selected: {_chasing},
              onSelectionChanged: (chosen) =>
                  setState(() => _chasing = chosen.first),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _number(_chasing ? 'Target' : 'Your runs', _runs),
                ),
                const SizedBox(width: 12),
                Expanded(child: _number('Overs a side', _overs)),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.tealSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _answer,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'This is about net run rate only. It usually decides when '
              'teams are level on points.',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
