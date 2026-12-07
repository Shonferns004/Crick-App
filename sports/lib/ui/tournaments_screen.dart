import 'package:flutter/material.dart';

import '../data/tournament_api.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';
import 'tournament_form_screen.dart';
import 'widgets.dart';

class TournamentsScreen extends StatefulWidget {
  const TournamentsScreen({super.key});

  @override
  State<TournamentsScreen> createState() => _TournamentsScreenState();
}

class _TournamentsScreenState extends State<TournamentsScreen> {
  final _api = TournamentApi();
  List<Tournament> _items = [];
  bool _loading = true;
  bool _started = false;
  String? _error;

  String? get _token => AppScope.of(context).session?.token;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final token = _token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in to manage tournaments.';
      });
      return;
    }
    try {
      final items = await _api.list(token);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is TournamentApiException
            ? error.message
            : 'Could not load tournaments.';
      });
    }
  }

  Future<void> _create() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const TournamentFormScreen()));
    if (mounted) _load();
  }

  Future<void> _open(Tournament tournament) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TournamentDetailScreen(tournament: tournament),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tournaments'),
        actions: [
          IconButton(
            tooltip: 'Add tournament',
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
                children: [
                  if (_error != null)
                    EmptyState(
                      icon: Icons.cloud_off_outlined,
                      title: 'Could not load tournaments',
                      body: _error!,
                      action: FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _loading = true;
                            _error = null;
                          });
                          _load();
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    )
                  else ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: AppColors.red.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.emoji_events_rounded,
                                  color: AppColors.red,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text(
                                  'Run your own league',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Create a series, add rounds and groups, and every '
                            'match you score with that name rolls into the '
                            'points table automatically.',
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.45,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 44,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.red,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: _create,
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add a tournament / series'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_items.isEmpty)
                      EmptyState(
                        icon: Icons.emoji_events_outlined,
                        title: 'No tournaments yet',
                        body:
                            'Create your first tournament to get a points '
                            'table, leaderboard and team page.',
                        action: FilledButton.icon(
                          onPressed: _create,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Create tournament'),
                        ),
                      )
                    else ...[
                      const SectionHeader(title: 'Your tournaments'),
                      const SizedBox(height: 4),
                      for (final tournament in _items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _tournamentCard(scheme, tournament),
                        ),
                    ],
                  ],
                ],
              ),
            ),
    );
  }

  Widget _tournamentCard(ColorScheme scheme, Tournament tournament) {
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(tournament),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tournament.bannerUrl.isNotEmpty)
              AspectRatio(
                aspectRatio: 3.2,
                child: Image.network(
                  tournament.bannerUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Container(height: 54, color: AppColors.redDark),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  if (tournament.logoUrl.isNotEmpty)
                    Container(
                      width: 40,
                      height: 40,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        image: DecorationImage(
                          image: NetworkImage(tournament.logoUrl),
                          fit: BoxFit.cover,
                        ),
                      ),
                    )
                  else
                    Container(
                      width: 40,
                      height: 40,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: AppColors.teal.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.emoji_events_rounded,
                        color: AppColors.teal,
                        size: 20,
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tournament.name,
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          [
                            tournament.dateRange,
                            if (tournament.city.isNotEmpty) tournament.city,
                          ].join(' · '),
                          maxLines: 2,
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Pill(
                        text: '${tournament.matchCount} MATCHES',
                        color: AppColors.teal,
                      ),
                      if (tournament.category.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          tournament.category,
                          style: TextStyle(
                            fontSize: 9,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
