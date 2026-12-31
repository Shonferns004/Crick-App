import 'package:flutter/material.dart';

import '../domain/scoring_engine.dart';
import 'theme.dart';
import 'widgets.dart';

/// Every stand of an innings: who batted, what each of them made and how the
/// runs were split. Sizes itself to its content, so it can sit in any list.
class PartnershipSection extends StatelessWidget {
  const PartnershipSection({
    super.key,
    required this.partnerships,
    required this.nameOf,
    this.title = 'Partnerships',
  });

  final List<Partnership> partnerships;
  final String Function(String playerId) nameOf;
  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var best = 0;
    for (final stand in partnerships) {
      if (stand.runs > best) best = stand.runs;
    }
    // Only the first of equal stands gets the badge, and never a lone one.
    final bestIndex = partnerships.length < 2 || best == 0
        ? -1
        : partnerships.indexWhere((stand) => stand.runs == best);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        if (partnerships.isEmpty)
          Text(
            'Partnerships appear once a ball is bowled.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          )
        else
          for (var i = 0; i < partnerships.length; i++) ...[
            if (i > 0) Divider(height: 22, color: scheme.outlineVariant),
            _PartnershipRow(
              partnership: partnerships[i],
              nameOf: nameOf,
              isBest: i == bestIndex,
            ),
          ],
      ],
    );
  }
}

class _PartnershipRow extends StatelessWidget {
  const _PartnershipRow({
    required this.partnership,
    required this.nameOf,
    required this.isBest,
  });

  final Partnership partnership;
  final String Function(String playerId) nameOf;
  final bool isBest;

  static String _ordinal(int n) {
    if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
    if (n % 10 == 1) return '${n}st';
    if (n % 10 == 2) return '${n}nd';
    if (n % 10 == 3) return '${n}rd';
    return '${n}th';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant);
    final ids = partnership.batterIds;
    final first = ids.isEmpty ? '' : ids.first;
    final second = ids.length < 2 ? '' : ids[1];
    final firstRuns = partnership.batterRuns[first] ?? 0;
    final secondRuns = partnership.batterRuns[second] ?? 0;
    final extras = partnership.extras;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${_ordinal(partnership.wicket)} wicket', style: muted),
                  if (!partnership.isBroken)
                    Pill(text: 'NOT OUT', color: AppColors.teal),
                  if (isBest) Pill(text: 'BEST', color: AppColors.amber),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${partnership.runs} (${partnership.balls})',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 6,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (firstRuns > 0) _share(firstRuns, AppColors.teal),
                if (extras > 0) _share(extras, scheme.outline),
                if (secondRuns > 0) _share(secondRuns, AppColors.amber),
                if (partnership.runs <= 0)
                  _share(1, scheme.surfaceContainerHighest),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _batter(first, AppColors.teal, muted)),
            const SizedBox(width: 12),
            Expanded(
              child: _batter(second, AppColors.amber, muted, alignEnd: true),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'RR ${partnership.runRate.toStringAsFixed(2)}'
          '${extras > 0 ? ' · Extras $extras' : ''}',
          style: muted,
        ),
      ],
    );
  }

  Widget _share(int runs, Color color) =>
      Expanded(flex: runs, child: ColoredBox(color: color));

  Widget _batter(
    String id,
    Color color,
    TextStyle muted, {
    bool alignEnd = false,
  }) {
    final runs = partnership.batterRuns[id] ?? 0;
    final balls = partnership.batterBalls[id] ?? 0;
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          id.isEmpty ? '—' : nameOf(id),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text('$runs ($balls)', style: muted.copyWith(color: color)),
      ],
    );
  }
}
