import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/scoring_lock.dart';
import '../state/app_state.dart';
import 'match_page.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'widgets.dart';

class MatchesScreen extends StatefulWidget {
  const MatchesScreen({super.key});

  @override
  State<MatchesScreen> createState() => _MatchesScreenState();
}

class _MatchesScreenState extends State<MatchesScreen> {
  List<Match> _matches = [];
  List<Team> _teams = [];
  MatchStatus? _filter;
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  /// Pulled down: what others did since is only on the server.
  Future<void> _pull() async {
    await AppScope.of(context).repository.refresh();
    if (mounted) await _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    unawaited(ScoringLock.refreshMine(repo.client));
    final matches = await repo.getMatches();
    final teams = await repo.getTeams();
    if (!mounted) return;
    setState(() {
      _matches = matches;
      _teams = teams;
      _loading = false;
    });
  }

  Team? _team(String id) => _teams.where((t) => t.id == id).firstOrNull;

  Future<void> _open(Match m) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => matchPage(m)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filter == null
        ? _matches
        : _filter == MatchStatus.completed
        ? _matches.where((m) => m.isOver).toList()
        : _matches.where((m) => m.status == _filter).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Matches')),
      body: Column(
        children: [
          StaggeredEntrance(
            index: 0,
            child: SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _filterChip('All', null),
                  const SizedBox(width: 8),
                  _filterChip('Live', MatchStatus.live),
                  const SizedBox(width: 8),
                  _filterChip('Completed', MatchStatus.completed),
                  const SizedBox(width: 8),
                  _filterChip('Scheduled', MatchStatus.setup),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const MatchListSkeleton()
                : filtered.isEmpty
                ? const EmptyState(
                    icon: Icons.calendar_month_outlined,
                    title: 'Nothing here',
                    body: 'Matches you start will appear in this list.',
                  )
                : RefreshIndicator(
                    onRefresh: _pull,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final m = filtered[i];
                        return StaggeredEntrance(
                          index: i,
                          child: MatchCard(
                            match: m,
                            teamA: _team(m.teamAId),
                            teamB: _team(m.teamBId),
                            onTap: () => _open(m),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, MatchStatus? status) {
    final selected = _filter == status;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = status),
    );
  }
}
