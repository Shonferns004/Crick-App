import 'package:flutter/material.dart';

import '../data/mvp_api.dart';
import 'theme.dart';

/// Explains how an MVP total was earned: every scoring line, its maths, and
/// the format rules behind it.
Future<void> showMvpBreakdownSheet(
  BuildContext context,
  MvpPlayer player, {
  String? subtitle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) =>
        _MvpBreakdownSheet(player: player, subtitle: subtitle),
  );
}

class _MvpBreakdownSheet extends StatelessWidget {
  const _MvpBreakdownSheet({required this.player, this.subtitle});

  final MvpPlayer player;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = _rows();

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        player.name,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (player.matches > 0)
                        Text(
                          '${player.matches} match${player.matches == 1 ? '' : 'es'} counted',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        player.totalText,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppColors.amber,
                        ),
                      ),
                      Text(
                        'MVP points',
                        style: TextStyle(
                          fontSize: 8.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _sectionSummary(scheme),
            const SizedBox(height: 16),
            if (rows.isEmpty)
              Text(
                'No MVP points were earned in this match.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              )
            else
              for (final section in _sections(rows)) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    section.key,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final row in section.value)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.label,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (row.detail.isNotEmpty)
                                Text(
                                  row.detail,
                                  style: TextStyle(
                                    fontSize: 10,
                                    height: 1.35,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '+${row.points.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 14,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'How MVP points work',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '10 runs = 1 point. Batters earn a strike-rate bonus or '
                    'penalty relative to the team, capped at 10% of their '
                    'batting points. Bowlers get the same on economy, capped at '
                    'one point. Each wicket is worth the format base runs '
                    'scaled by the dismissed batter\'s position, with extra '
                    'points for 3, 5 and 10 wickets. Maidens convert to '
                    'wickets using the format table. Catches and stumpings '
                    'give the fielder 20% of the wicket points, and a run out '
                    'is worth the full wicket.',
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionSummary(ColorScheme scheme) {
    final parts = <(String, double)>[
      ('Batting', player.batting),
      ('Bowling', player.bowling),
      ('Fielding', player.fielding),
    ].where((entry) => entry.$2 > 0).toList();
    if (parts.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  Text(
                    parts[i].$2.toStringAsFixed(2),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    parts[i].$1,
                    style: TextStyle(
                      fontSize: 9,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Per-match items when available, otherwise the aggregated components.
  List<_Row> _rows() {
    if (player.items.isNotEmpty) {
      return [
        for (final item in player.items)
          _Row(item.section, item.label, item.detail, item.points),
      ];
    }
    final b = player.breakdown;
    return [
      if (b.battingBase > 0)
        _Row('Batting', 'Runs', '${player.runs} runs Ã· 10', b.battingBase),
      if (b.battingSrBonus > 0)
        _Row('Batting', 'Strike-rate bonus', 'Team-relative', b.battingSrBonus),
      if (b.wicketBase > 0)
        _Row('Bowling', 'Wickets', 'Position-weighted base runs', b.wicketBase),
      if (b.milestoneBonus > 0)
        _Row(
          'Bowling',
          'Wicket milestone bonus',
          '3/5/10 wickets',
          b.milestoneBonus,
        ),
      if (b.maidenBonus > 0)
        _Row('Bowling', 'Maidens', 'Converted per format', b.maidenBonus),
      if (b.bowlingSrBonus > 0)
        _Row(
          'Bowling',
          'Economy bonus',
          'Conceded slower than the team',
          b.bowlingSrBonus,
        ),
      if (b.fieldingPoints > 0)
        _Row(
          'Fielding',
          'Catches / run outs',
          '${player.catches} contribution(s)',
          b.fieldingPoints,
        ),
    ];
  }

  List<MapEntry<String, List<_Row>>> _sections(List<_Row> rows) {
    final order = <String, List<_Row>>{};
    for (final row in rows) {
      order.putIfAbsent(row.section, () => []).add(row);
    }
    return order.entries.toList();
  }
}

class _Row {
  const _Row(this.section, this.label, this.detail, this.points);

  final String section;
  final String label;
  final String detail;
  final double points;
}
