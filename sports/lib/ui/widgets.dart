import 'package:flutter/material.dart';

import '../data/models.dart';
import '../domain/live_score.dart';
import 'theme.dart';

class TeamBadge extends StatelessWidget {
  const TeamBadge({super.key, required this.team, this.size = 40});

  final Team team;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = team.shortName.isNotEmpty
        ? team.shortName
        : (team.name.isEmpty ? '?' : team.name.substring(0, 1));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: team.color,
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      child: Text(
        initials.toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.34,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: 30, color: scheme.primary),
            ),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(body,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.4)),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.accent = false});

  final String label;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent ? scheme.primary : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: accent ? null : Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: accent ? Colors.white : scheme.onSurface,
                letterSpacing: -0.4,
              )),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: accent ? Colors.white.withValues(alpha: 0.85) : scheme.onSurfaceVariant,
              )),
        ],
      ),
    );
  }
}

/// Status pill, the small uppercase label the reference app puts on every card.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.text, required this.color, this.dot = false});

  final String text;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            PulseDot(color: color),
            const SizedBox(width: 5),
          ],
          Text(text,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: color)),
        ],
      ),
    );
  }
}

/// Gently breathing dot for anything live.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color = const Color(0xFFE21C28), this.size = 6});

  final Color color;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.85, end: 1.15).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// Score that rolls to the new value instead of snapping.
class AnimatedScore extends StatelessWidget {
  const AnimatedScore({super.key, required this.value, this.style, this.suffix});

  final int value;
  final TextStyle? style;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.18, end: 1).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack)),
          child: child,
        ),
      ),
      child: Text(
        '$value${suffix ?? ''}',
        key: ValueKey(value),
        style: style,
      ),
    );
  }
}

class MatchCard extends StatelessWidget {
  const MatchCard({super.key, required this.match, required this.teamA, required this.teamB, this.onTap, this.score});

  final Match match;
  final Team? teamA;
  final Team? teamB;
  final VoidCallback? onTap;
  final LiveScore? score;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (match.status == MatchStatus.live)
                    const Pill(text: 'LIVE', color: AppColors.red, dot: true)
                  else if (match.status == MatchStatus.completed)
                    const Pill(text: 'RESULT', color: AppColors.teal)
                  else
                    Pill(text: match.status.name.toUpperCase(), color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      match.venue.isEmpty ? '${match.overs} overs' : '${match.venue} · ${match.overs} overs',
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 12),
              _teamRow(context, teamA, 'Team A', end: false),
              const SizedBox(height: 8),
              _teamRow(context, teamB, 'Team B', end: false),
              if (score != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '${_team(score!.battingTeamId)?.shortName ?? ''} ',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
                    ),
                    Text(score!.text,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: scheme.onSurface)),
                    Text('  (${score!.overs})',
                        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ],
              if (match.resultText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(match.resultText,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSecondaryContainer)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Team? _team(String id) => teamA?.id == id ? teamA : (teamB?.id == id ? teamB : null);

  Widget _teamRow(BuildContext context, Team? team, String fallback, {required bool end}) {
    return Row(
      children: [
        if (team != null) TeamBadge(team: team, size: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Text(team?.name ?? fallback,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

class LiveMatchCard extends StatelessWidget {
  const LiveMatchCard({super.key, required this.match, required this.teamA, required this.teamB, this.onTap, this.score});

  final Match match;
  final Team? teamA;
  final Team? teamB;
  final VoidCallback? onTap;
  final LiveScore? score;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 268,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Pill(text: 'LIVE', color: AppColors.red, dot: true),
                    Spacer(),
                    Icon(Icons.bolt, size: 16, color: AppColors.amber),
                  ],
                ),
                const SizedBox(height: 12),
                Row(children: [
                  if (teamA != null) TeamBadge(team: teamA!, size: 28),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(teamA?.shortName ?? 'A',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  if (teamB != null) TeamBadge(team: teamB!, size: 28),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(teamB?.shortName ?? 'B',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                ]),
                const SizedBox(height: 8),
                if (score != null)
                  Row(
                    children: [
                      Text(score!.text,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(width: 6),
                      Text('(${score!.overs})',
                          style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  )
                else
                  Text('Tap to continue scoring',
                      style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class QuickActionTile extends StatelessWidget {
  const QuickActionTile({super.key, required this.icon, required this.label, required this.onTap, this.color = AppColors.teal});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 8),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
