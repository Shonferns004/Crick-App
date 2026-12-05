import 'package:flutter/material.dart';

import 'match_teams_screen.dart';
import 'start_match_shared.dart';

class MatchSetupScreen extends StatefulWidget {
  const MatchSetupScreen({super.key});

  @override
  State<MatchSetupScreen> createState() => _MatchSetupScreenState();
}

class _MatchSetupScreenState extends State<MatchSetupScreen> {
  StartMatchMode _mode = StartMatchMode.tournament;
  int _selectedTournament = 0;

  void _next() {
    final draft = StartMatchDraft(
      mode: _mode,
      tournamentName: _mode == StartMatchMode.tournament
          ? _tournaments[_selectedTournament].name
          : null,
    );
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => MatchTeamsScreen(draft: draft)));
  }

  @override
  Widget build(BuildContext context) {
    return FlowTheme(
      child: Scaffold(
        appBar: const FlowAppBar(),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 26),
          children: [
            const Text(
              'Start a match',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'What are you scoring?',
              style: TextStyle(fontSize: 13, color: flowMuted),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _ModeCard(
                    icon: Icons.emoji_events_rounded,
                    label: 'Tournament',
                    selected: _mode == StartMatchMode.tournament,
                    onTap: () =>
                        setState(() => _mode = StartMatchMode.tournament),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ModeCard(
                    icon: Icons.handshake_rounded,
                    label: 'Individual',
                    selected: _mode == StartMatchMode.individual,
                    onTap: () =>
                        setState(() => _mode = StartMatchMode.individual),
                  ),
                ),
              ],
            ),
            if (_mode == StartMatchMode.tournament) ...[
              const SizedBox(height: 26),
              const FlowSectionTitle('Your tournaments'),
              const SizedBox(height: 10),
              for (var i = 0; i < _tournaments.length; i++) ...[
                _TournamentTile(
                  tournament: _tournaments[i],
                  selected: _selectedTournament == i,
                  onTap: () => setState(() => _selectedTournament = i),
                ),
                if (i != _tournaments.length - 1) const SizedBox(height: 9),
              ],
            ],
          ],
        ),
        bottomNavigationBar: FlowBottomCta(label: 'Next', onPressed: _next),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? flowTeal.withValues(alpha: 0.10) : flowSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                color: selected
                    ? flowTeal.withValues(alpha: 0.22)
                    : flowSurfaceHigh,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                icon,
                size: 38,
                color: selected ? flowTeal : flowMuted,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? flowText : flowMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TournamentTile extends StatelessWidget {
  const _TournamentTile({
    required this.tournament,
    required this.selected,
    required this.onTap,
  });

  final _TournamentPreview tournament;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(9, 9, 12, 9),
        decoration: BoxDecoration(
          color: flowSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.3 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tournament.color,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              child: Text(
                tournament.mark,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tournament.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tournament.city,
                    style: const TextStyle(fontSize: 10.5, color: flowMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                color: selected ? flowTeal : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? flowTeal : flowMuted,
                  width: 1.3,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _TournamentPreview {
  const _TournamentPreview(this.name, this.city, this.mark, this.color);

  final String name;
  final String city;
  final String mark;
  final Color color;
}

const _tournaments = [
  _TournamentPreview(
    'TRIVAB BAPL 3.0 (WARMUP-UP MATCHES)',
    'Mumbai',
    'T20',
    Color(0xFF173A5A),
  ),
  _TournamentPreview('BAPL CORPORATE CUP', 'Mumbai', 'BAPL', Color(0xFF14315B)),
  _TournamentPreview('TRIVAB BAPL 3.0', 'Mumbai', 'TRIV', Color(0xFF6B1B24)),
  _TournamentPreview('BAPL CORPORATE CUP', 'Mumbai', 'BAPL', Color(0xFF1C2430)),
];
