import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/scoring_lock.dart';
import '../domain/live_score.dart';
import 'theme.dart';

/// The screen's width in real pixels: the size to decode a full-width picture
/// at, so a big upload does not fill the phone's memory.
int screenPixelWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context))
        .round();

/// False while the phone shows another app, so nothing is polled for a screen
/// nobody sees.
bool appInFront() {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

class TeamBadge extends StatelessWidget {
  const TeamBadge({super.key, required this.team, this.size = 40});

  final Team team;
  final double size;

  @override
  Widget build(BuildContext context) => team.logoUrl.isEmpty
      ? _initials()
      : ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.375),
          child: Image.network(
            team.logoUrl,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _initials(),
          ),
        );

  Widget _initials() {
    final initials = team.shortName.isNotEmpty
        ? team.shortName
        : (team.name.isEmpty ? '?' : team.name.substring(0, 1));
    final brightness =
        0.299 * team.color.r + 0.587 * team.color.g + 0.114 * team.color.b;
    final onBadge = brightness > 0.55 ? const Color(0xFF0B0B0D) : Colors.white;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: team.color,
        borderRadius: BorderRadius.circular(size * 0.375),
      ),
      padding: EdgeInsets.all(size * 0.08),
      // A four-letter name shrinks to one line instead of breaking in two.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          initials.toUpperCase(),
          maxLines: 1,
          style: TextStyle(
            fontFamily: AppFonts.body,
            color: onBadge,
            fontWeight: FontWeight.w600,
            fontSize: size * 0.34,
            letterSpacing: 0.3,
          ),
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
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AppText.headlineMd.copyWith(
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
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: scheme.primary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.accent = false,
  });

  final String label;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent ? AppColors.neon : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: accent ? AppColors.onNeon : scheme.onSurface,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: accent
                  ? AppColors.onNeon.withValues(alpha: 0.85)
                  : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Status pill, the small uppercase label the reference app puts on every card.
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.text,
    required this.color,
    this.dot = false,
  });

  final String text;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final background = color == AppColors.red
        ? AppColors.liveRedContainer
        : color == AppColors.teal
        ? AppColors.neonSoft
        : color.withValues(alpha: 0.12);
    final foreground = color == AppColors.red
        ? AppColors.onLiveRedContainer
        : color == AppColors.teal
        ? AppColors.limeVolt
        : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[PulseDot(color: color), const SizedBox(width: 5)],
          Text(
            text,
            style: AppText.labelSm.copyWith(
              letterSpacing: 0.3,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

/// Gently breathing dot for anything live.
class PulseDot extends StatefulWidget {
  const PulseDot({
    super.key,
    this.color = const Color(0xFFE21C28),
    this.size = 6,
  });

  final Color color;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.35,
        end: 1,
      ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
      child: ScaleTransition(
        scale: Tween<double>(
          begin: 0.85,
          end: 1.15,
        ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// Score that rolls to the new value instead of snapping.
class AnimatedScore extends StatelessWidget {
  const AnimatedScore({
    super.key,
    required this.value,
    this.style,
    this.suffix,
  });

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
          scale: Tween<double>(begin: 1.18, end: 1).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
          ),
          child: child,
        ),
      ),
      child: Text('$value${suffix ?? ''}', key: ValueKey(value), style: style),
    );
  }
}

class MatchCard extends StatelessWidget {
  const MatchCard({
    super.key,
    required this.match,
    required this.teamA,
    required this.teamB,
    this.onTap,
    this.score,
    this.scores,
  });

  final Match match;
  final Team? teamA;
  final Team? teamB;
  final VoidCallback? onTap;
  final LiveScore? score;
  final Map<String, LiveScore>? scores;

  LiveScore? _scoreFor(Team? team) {
    if (team == null) return null;
    return scores?[team.id] ?? (score?.battingTeamId == team.id ? score : null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final live = match.status == MatchStatus.live;
    final completed = match.status == MatchStatus.completed;
    final over = match.isOver;
    final meta = [
      if (match.venue.isNotEmpty) match.venue,
      '${match.overs} overs',
    ].join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Row(
                children: [
                  if (live)
                    Pill(text: match.liveLabel, color: AppColors.red, dot: true)
                  else if (completed)
                    Pill(text: 'RESULT', color: AppColors.teal)
                  else if (match.status == MatchStatus.setup)
                    Pill(text: 'SCHEDULED', color: AppColors.amber)
                  else
                    Pill(
                      text: match.status.name.toUpperCase(),
                      color: scheme.onSurfaceVariant,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      meta,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  _teamRow(context, teamA, 'Team A'),
                  const SizedBox(height: 10),
                  _teamRow(context, teamB, 'Team B'),
                ],
              ),
            ),
            if (match.resultText.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.emoji_events_rounded,
                      size: 13,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        match.resultText,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
              child: Row(
                children: [
                  Icon(
                    live || match.status == MatchStatus.setup
                        ? Icons.play_circle_outline_rounded
                        : Icons.receipt_long_outlined,
                    size: 15,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  ValueListenableBuilder(
                    valueListenable: ScoringLock.mine,
                    builder: (context, mine, _) => Text(
                      over
                          ? 'View scorecard'
                          : (mine?.contains(match.id) ?? false)
                          ? (live ? 'Continue scoring' : 'Start scoring')
                          : (live ? 'View live score' : 'View match'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _teamRow(BuildContext context, Team? team, String fallback) {
    final scheme = Theme.of(context).colorScheme;
    final teamScore = _scoreFor(team);
    final isWinner =
        team != null &&
        match.resultText.toLowerCase().contains(team.name.toLowerCase());

    return Row(
      children: [
        if (team != null)
          TeamBadge(team: team, size: 34)
        else
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.shield_outlined,
              size: 17,
              color: scheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      team?.name ?? fallback,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  if (isWinner) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.emoji_events_rounded,
                      size: 13,
                      color: AppColors.amber,
                    ),
                  ],
                ],
              ),
              if (team != null)
                Text(
                  team.shortName,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        if (teamScore != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                teamScore.text,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                '${teamScore.overs} ov',
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ],
          )
        else
          Text(
            match.status == MatchStatus.setup ? 'Yet to bat' : '—',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }
}

class LiveMatchCard extends StatelessWidget {
  const LiveMatchCard({
    super.key,
    required this.match,
    required this.teamA,
    required this.teamB,
    this.onTap,
    this.score,
    this.scores,
  });

  final Match match;
  final Team? teamA;
  final Team? teamB;
  final VoidCallback? onTap;
  final LiveScore? score;
  final Map<String, LiveScore>? scores;

  double _overValue(String overs) {
    final parts = overs.split('.');
    final whole = int.tryParse(parts.first) ?? 0;
    final balls = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return whole + balls / 6;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final innings =
        scores?.values.toList() ?? (score == null ? <LiveScore>[] : [score!]);
    final current = innings.isEmpty ? null : innings.last;
    final batting = current == null
        ? teamA
        : (teamA?.id == current.battingTeamId
              ? teamA
              : (teamB?.id == current.battingTeamId ? teamB : teamA));
    final other = batting?.id == teamA?.id ? teamB : teamA;
    final overs = current == null ? 0.0 : _overValue(current.overs);
    final runRate = current == null || overs <= 0 ? 0.0 : current.runs / overs;
    final format = match.overs == 20 ? 'T20' : '${match.overs} ov';

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Appearance.palette.isDark ? Colors.black : AppColors.iosCard,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.red,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const PulseDot(color: Colors.white, size: 5),
                          const SizedBox(width: 4),
                          Text(
                            match.liveLabel,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        match.venue.isEmpty ? 'Local ground' : match.venue,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      format,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            batting?.name ?? 'Team',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onSurface,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            other?.name ?? 'Opponent',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          current?.text ?? '—',
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.6,
                            height: 1,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          current == null ? '' : '(${current.overs} ov)',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    Text(
                      'RR ${runRate.toStringAsFixed(1)}',
                      style: TextStyle(
                        color: scheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    Material(
                      color: AppColors.neon,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: onTap,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Text(
                            'View match',
                            style: TextStyle(
                              color: AppColors.onNeon,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class QuickActionTile extends StatelessWidget {
  const QuickActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? AppColors.teal;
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
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Human-friendly label for player role codes stored by the app/API.
String playerRoleLabel(Object? rawRole) {
  final role = (rawRole ?? '').toString().trim();
  if (role.isEmpty) return 'Player';
  switch (role.toLowerCase().replaceAll('_', '').replaceAll('-', '')) {
    case 'batter':
    case 'batsman':
      return 'Batter';
    case 'bowler':
      return 'Bowler';
    case 'allrounder':
      return 'All-rounder';
    case 'wicketkeeper':
    case 'keeper':
      return 'Wicket-keeper';
    default:
      return role[0].toUpperCase() + role.substring(1);
  }
}

/// A tab whose text gets a little smaller instead of being cut off on a narrow
/// phone.
class WholeTab extends StatelessWidget {
  const WholeTab(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Tab(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1, softWrap: false),
    ),
  );
}
