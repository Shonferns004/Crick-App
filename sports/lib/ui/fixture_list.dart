import 'package:flutter/material.dart';

import '../data/fixture.dart';
import 'match_center_screen.dart';
import 'registration_status_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// The matches of a tournament, draw by draw and round by round.
class FixtureSections extends StatelessWidget {
  const FixtureSections({
    super.key,
    required this.fixtures,
    this.stages = const [],
    this.onTap,
    this.onDeleteStage,
  });

  final List<Fixture> fixtures;
  final List<FixtureStage> stages;
  final ValueChanged<Fixture>? onTap;

  /// Shown to the organiser for draws where nobody has played yet.
  final ValueChanged<FixtureStage>? onDeleteStage;

  @override
  Widget build(BuildContext context) {
    final known = {for (final stage in stages) stage.id};
    final groups = <(FixtureStage?, List<Fixture>)>[
      for (final stage in stages)
        (stage, fixtures.where((f) => f.stageId == stage.id).toList()),
      (null, fixtures.where((f) => !known.contains(f.stageId)).toList()),
    ].where((group) => group.$2.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (stage, items) in groups) ...[
          if (stage != null) _stageHeader(stage, items),
          ..._rounds(context, items..sort((a, b) => a.slot.compareTo(b.slot))),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _stageHeader(FixtureStage stage, List<Fixture> items) {
    final delete = onDeleteStage;
    final started = items.any((f) => f.live || f.finished);
    return Row(
      children: [
        Expanded(
          child: Text(
            stage.name,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        if (delete != null && !started)
          IconButton(
            tooltip: 'Delete ${stage.name}',
            onPressed: () => delete(stage),
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          ),
      ],
    );
  }

  List<Widget> _rounds(BuildContext context, List<Fixture> items) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final children = <Widget>[];
    String? round;
    for (final fixture in items) {
      if (fixture.round != round) {
        round = fixture.round;
        if (round.isNotEmpty) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Text(
                round,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted),
              ),
            ),
          );
        }
      }
      children.add(
        fixture.bye
            ? Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(
                  '${fixture.sideName(first: true)} has a bye, no match in this round.',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              )
            : FixtureCard(
                fixture: fixture,
                onTap: onTap == null ? null : () => onTap!(fixture),
              ),
      );
    }
    return children;
  }
}

class FixtureCard extends StatelessWidget {
  const FixtureCard({super.key, required this.fixture, this.onTap});

  final Fixture fixture;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final at = fixture.scheduledAt;
    final details = [
      if (at != null) formatLastDate(at),
      if (fixture.venue.isNotEmpty) fixture.venue,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        details.isEmpty ? 'Date and ground to be announced' : details,
                        style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Pill(
                      text: fixture.statusLabel,
                      color: switch (fixture.status) {
                        'live' => AppColors.red,
                        'completed' => AppColors.green,
                        'scheduled' => AppColors.teal,
                        _ => AppColors.grey,
                      },
                      dot: fixture.live,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _side(first: true),
                const SizedBox(height: 4),
                _side(first: false),
                if (fixture.outcome.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    fixture.outcome,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _side({required bool first}) {
    final team = first ? fixture.teamA : fixture.teamB;
    final won = team != null && team.id == fixture.winnerTeamId;
    return Row(
      children: [
        Flexible(
          child: Text(
            fixture.sideName(first: first),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: won ? FontWeight.w800 : FontWeight.w600,
              color: team == null ? AppColors.textMuted : null,
            ),
          ),
        ),
        if (won) ...[
          const SizedBox(width: 6),
          Icon(Icons.emoji_events_rounded, size: 15, color: AppColors.amber),
        ],
      ],
    );
  }
}

/// Opens the scorecard of a match that has started.
Future<void> openFixtureScorecard(BuildContext context, Fixture fixture) async {
  if (fixture.matchId.isEmpty || !(fixture.live || fixture.finished)) return;
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => MatchCenterScreen(matchId: fixture.matchId)),
  );
}
