import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/models.dart';
import '../data/team_record.dart';
import '../state/app_state.dart';
import 'match_page.dart';
import 'start_match_shared.dart';
import 'widgets.dart';

/// "Team profile": results, best players and every match of a team.
class TeamProfileScreen extends StatefulWidget {
  const TeamProfileScreen({super.key, required this.team, this.players = 0});

  final Team team;
  final int players;

  @override
  State<TeamProfileScreen> createState() => _TeamProfileScreenState();
}

class _TeamProfileScreenState extends State<TeamProfileScreen> {
  Future<(TeamRecord, Map<String, Team>)>? _loading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loading ??= _load();
  }

  Future<(TeamRecord, Map<String, Team>)> _load() async {
    final repo = AppScope.of(context).repository;
    return (
      await TeamRecord.build(repo, widget.team.id),
      {for (final team in await repo.getTeams()) team.id: team},
    );
  }

  @override
  Widget build(BuildContext context) {
    final team = widget.team;
    final about = [
      if (team.city.isNotEmpty) team.city,
      '${widget.players} player${widget.players == 1 ? '' : 's'}',
      if (team.createdAt != null && team.createdAt!.millisecondsSinceEpoch > 0)
        'Since ${DateFormat('d MMM, y').format(team.createdAt!)}',
    ].join('  ·  ');
    return FlowTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text('Team profile')),
        body: FutureBuilder(
          future: _loading,
          builder: (context, answer) {
            final record = answer.data?.$1 ?? const TeamRecord();
            final teams = answer.data?.$2 ?? const <String, Team>{};
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Center(child: TeamBadge(team: team, size: 92)),
                const SizedBox(height: 12),
                Text(
                  team.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  about,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: flowMuted),
                ),
                const SizedBox(height: 18),
                if (answer.connectionState != ConnectionState.done)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  _row([
                    ('Played', '${record.played}'),
                    ('Won', '${record.won}'),
                    ('Lost', '${record.lost}'),
                  ]),
                  const SizedBox(height: 8),
                  _row([
                    ('Tied', '${record.tied}'),
                    ('Highest', '${record.highest ?? '-'}'),
                    ('Lowest', '${record.lowest ?? '-'}'),
                  ]),
                  if (record.topBatter case final best?)
                    _best(
                      Icons.sports_cricket_rounded,
                      'Most runs',
                      best.name,
                      best.count,
                    ),
                  if (record.topBowler case final best?)
                    _best(
                      Icons.sports_baseball_rounded,
                      'Most wickets',
                      best.name,
                      best.count,
                    ),
                  const SizedBox(height: 22),
                  FlowSectionTitle('Matches · ${record.matches.length}'),
                  const SizedBox(height: 10),
                  if (record.matches.isEmpty)
                    const EmptyState(
                      icon: Icons.sports_cricket_outlined,
                      title: 'No matches yet',
                      body: 'Matches of this team appear here.',
                    ),
                  for (final match in record.matches)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: MatchCard(
                        match: match,
                        teamA: teams[match.teamAId],
                        teamB: teams[match.teamBId],
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => matchPage(match),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _row(List<(String, String)> cells) => Row(
    children: [
      for (final (i, (label, value)) in cells.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            decoration: BoxDecoration(
              color: flowSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: flowLine),
            ),
            child: Column(
              children: [
                Text(
                  value,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: flowMuted),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  Widget _best(IconData icon, String label, String name, int count) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: flowSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: flowLine),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: flowTeal),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11.5, color: flowMuted),
                ),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          Text(
            '$count',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ),
  );
}
