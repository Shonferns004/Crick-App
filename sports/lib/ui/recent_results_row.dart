import 'package:flutter/material.dart';

import '../data/models.dart';
import '../domain/live_score.dart';
import 'theme.dart';
import 'widgets.dart';

/// Short, human date used on result cards ("Today", "Yesterday", "4 Dec").
String resultDateLabel(DateTime? date) {
  if (date == null) return '';
  final local = date.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${local.day} ${months[local.month - 1]}';
}

/// Horizontally scrolling row of finished matches.
///
/// Height is driven by content rather than a fixed box, so the cards never
/// overflow when the device is narrow or the system text size is raised.
class RecentResultsRow extends StatelessWidget {
  const RecentResultsRow({
    super.key,
    required this.matches,
    required this.teamFor,
    required this.scoresFor,
    required this.onOpen,
  });

  final List<Match> matches;
  final Team? Function(String teamId) teamFor;
  final Map<String, LiveScore>? Function(String matchId) scoresFor;
  final void Function(Match match) onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Leave a slice of the next card visible as a scroll affordance, but
        // never let a card stretch: past ~330dp the row contents start to
        // spread out and the card looks empty on wide phones.
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        final cardWidth = (available - 26).clamp(240.0, 330.0);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < matches.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  SizedBox(
                    width: cardWidth,
                    child: RecentResultCard(
                      match: matches[i],
                      teamA: teamFor(matches[i].teamAId),
                      teamB: teamFor(matches[i].teamBId),
                      scores: scoresFor(matches[i].id),
                      onTap: () => onOpen(matches[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class RecentResultCard extends StatelessWidget {
  const RecentResultCard({
    super.key,
    required this.match,
    required this.teamA,
    required this.teamB,
    required this.scores,
    required this.onTap,
  });

  final Match match;
  final Team? teamA;
  final Team? teamB;
  final Map<String, LiveScore>? scores;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = [
      resultDateLabel(match.createdAt),
      '${match.overs} Ov',
    ].where((part) => part.isNotEmpty).join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Pill(text: 'RESULT', color: AppColors.teal),
                      const SizedBox(width: 8),
                      if (meta.isNotEmpty)
                        Expanded(
                          child: Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 10,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _teamRow(context, teamA),
                  const SizedBox(height: 8),
                  _teamRow(context, teamB),
                  if (match.resultText.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.emoji_events_rounded,
                            size: 12,
                            color: scheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              match.resultText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'View scorecard',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _teamRow(BuildContext context, Team? team) {
    final score = team == null ? null : scores?[team.id];
    return Row(
      children: [
        if (team != null) TeamBadge(team: team, size: 26),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            team?.name ?? 'Team',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
        ),
        const SizedBox(width: 6),
        if (score != null)
          Flexible(
            child: Text(
              score.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
            ),
          ),
      ],
    );
  }
}
