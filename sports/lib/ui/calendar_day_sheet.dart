import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/cricket_calendar.dart';
import '../data/models.dart';
import '../data/mvp_api.dart';
import 'achievement_badge.dart';
import 'flow_widgets.dart';
import 'match_page.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// What happened on [day]: the matches, what the player did, and the badges.
Future<void> showCalendarDay(
  BuildContext context,
  CalendarDay day, {
  required Map<String, Team> teams,
  Set<String> playerIds = const {},
}) => showFlowSheet<void>(
  context,
  builder: (_) => _DaySheet(day: day, teams: teams, playerIds: playerIds),
);

class _DaySheet extends StatefulWidget {
  const _DaySheet({
    required this.day,
    required this.teams,
    required this.playerIds,
  });

  final CalendarDay day;
  final Map<String, Team> teams;
  final Set<String> playerIds;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet>
    with SingleTickerProviderStateMixin {
  late final _party = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  );

  /// The player's points by match, as they come in.
  final Map<String, double> _points = {};

  CalendarDay get _day => widget.day;

  @override
  void initState() {
    super.initState();
    _loadPoints();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_day.matches.any((match) => match.won == true) &&
        !_party.isAnimating &&
        _party.value == 0 &&
        !MediaQuery.disableAnimationsOf(context)) {
      _party.forward();
    }
  }

  @override
  void dispose() {
    _party.dispose();
    super.dispose();
  }

  Future<void> _loadPoints() async {
    for (final match in _day.matches.take(4)) {
      try {
        final result = await MvpApi().forMatch(match.match.id);
        final mine = result.players
            .where((player) => widget.playerIds.contains(player.playerId))
            .firstOrNull;
        if (mounted && mine != null) {
          setState(() => _points[match.match.id] = mine.total);
        }
      } catch (_) {
        // The rest of the sheet does without them.
      }
    }
  }

  String _team(String id) => widget.teams[id]?.name ?? 'Team';

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    DateFormat('EEEE, d MMM y').format(_day.date),
                    style: TextStyle(fontSize: 13.5, color: flowMuted),
                  ),
                ),
                FlowCircleButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  size: 36,
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 16),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, match) in _day.matches.indexed) ...[
                      if (i > 0)
                        Divider(height: 44, thickness: 1, color: flowLine),
                      ..._match(match),
                    ],
                    if (_day.badges.isNotEmpty) ..._badges(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _party,
            builder: (_, _) => _party.isAnimating
                ? CustomPaint(
                    painter: _Confetti(_party.value, [
                      AppColors.neon,
                      AppColors.liveRed,
                      AppColors.amber,
                      AppColors.resultTeal,
                      flowText,
                    ]),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    ],
  );

  List<Widget> _match(CalendarMatch it) {
    final match = it.match;
    final mine = _team(it.teamId);
    final points = _points[match.id];
    final facts = [
      if (it.runs != null) ('Batting', it.battingText),
      if (it.wickets != null) ('Bowling', it.bowlingText),
      if (points != null) ('MVP points', points.toStringAsFixed(2)),
    ];
    final live = match.status == MatchStatus.live;
    return [
      Align(
        alignment: Alignment.centerLeft,
        child: _Tag(
          icon: Icons.sports_cricket_outlined,
          text: live
              ? 'Match in progress'
              : match.status == MatchStatus.abandoned
              ? 'Match abandoned'
              : 'Match played',
          color: AppColors.liveRed,
        ),
      ),
      const SizedBox(height: 11),
      Text(
        '$mine vs ${_team(it.opponentId)}',
        style: const TextStyle(
          fontSize: 19,
          height: 1.25,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        match.tournament.isEmpty ? 'Individual match' : match.tournament,
        style: TextStyle(fontSize: 13, color: flowMuted),
      ),
      if (it.won == true) ...[
        const SizedBox(height: 11),
        Align(
          alignment: Alignment.centerLeft,
          child: _Tag(
            icon: Icons.celebration_rounded,
            text: 'Great win!',
            color: flowTeal,
          ),
        ),
      ],
      const SizedBox(height: 15),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
        decoration: BoxDecoration(
          color: flowSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: flowLine),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _side(it.teamId, 'Your team')),
            Padding(
              padding: const EdgeInsets.only(top: 17),
              child: Text(
                'VS',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: flowMuted,
                ),
              ),
            ),
            Expanded(child: _side(it.opponentId, 'Opponent')),
          ],
        ),
      ),
      if (match.resultText.isNotEmpty) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: it.won == true ? AppColors.neonSoft : flowSurfaceHigh,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                it.won == true ? Icons.check_rounded : Icons.flag_outlined,
                size: 18,
                color: it.won == true ? flowTeal : flowMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Result: ${match.resultText}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      if (facts.isNotEmpty) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 30,
          runSpacing: 12,
          children: [
            for (final (label, value) in facts)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 12, color: flowMuted)),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
      const SizedBox(height: 18),
      SizedBox(
        height: 50,
        child: FilledButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => matchPage(match)),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('View scorecard'),
              SizedBox(width: 9),
              Icon(Icons.arrow_forward_rounded, size: 19),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _side(String id, String what) => Column(
    children: [
      if (widget.teams[id] case final team?)
        FlowTeamAvatar(team: team, size: 50)
      else
        CircleAvatar(
          radius: 25,
          backgroundColor: flowSurfaceHigh,
          child: Icon(Icons.shield_outlined, color: flowMuted),
        ),
      const SizedBox(height: 10),
      Text(
        _team(id),
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 13,
          height: 1.25,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 4),
      Text(what, style: TextStyle(fontSize: 12, color: flowMuted)),
    ],
  );

  List<Widget> _badges() => [
    SizedBox(height: _day.matches.isEmpty ? 4 : 26),
    FlowSectionTitle(
      _day.badges.length == 1 ? 'Badge earned' : 'Badges earned',
    ),
    const SizedBox(height: 12),
    for (final badge in _day.badges)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            AchievementBadge(
              icon: badge.icon,
              color: badge.color,
              imageUrl: badge.imageUrl,
              size: 46,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    badge.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (badge.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      badge.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: flowMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
  ];
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 6, 13, 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.45)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Paper, dots and stars that burst out above the two teams and fall.
class _Confetti extends CustomPainter {
  _Confetti(this.time, this.colors);

  /// 0 to 1.
  final double time;
  final List<Color> colors;

  static const _pieces = 64;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(11);
    final from = Offset(size.width / 2, math.min(size.height * 0.42, 260));
    final paint = Paint();
    for (var i = 0; i < _pieces; i++) {
      final angle = -math.pi / 2 + (random.nextDouble() - 0.5) * 2.5;
      final speed = 150 + random.nextDouble() * 330;
      final spin = random.nextDouble() * 12 - 6;
      final start = random.nextDouble() * 0.12;
      final large = 4 + random.nextDouble() * 5;
      final t = ((time - start) / (1 - start)).clamp(0.0, 1.0);
      if (t == 0) continue;
      // Quick at first, then slowed by the air, and falling all the time.
      final way = speed * (1 - math.pow(1 - t, 2.4)) * 0.9;
      final at =
          from +
          Offset(math.cos(angle) * way, math.sin(angle) * way + 430 * t * t);
      paint.color = colors[i % colors.length].withValues(
        alpha: (1 - Curves.easeInQuad.transform(t)).clamp(0, 1),
      );
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(spin * t);
      switch (i % 3) {
        case 0:
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset.zero,
              width: large,
              // A piece of paper turns while it falls.
              height: large * 1.7 * (0.3 + 0.7 * math.cos(spin * t * 2).abs()),
            ),
            paint,
          );
        case 1:
          canvas.drawCircle(Offset.zero, large * 0.5, paint);
        default:
          canvas.drawPath(_star(large), paint);
      }
      canvas.restore();
    }
  }

  static Path _star(double size) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? size : size * 0.45;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final x = math.cos(angle) * radius, y = math.sin(angle) * radius;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_Confetti old) => old.time != time;
}
