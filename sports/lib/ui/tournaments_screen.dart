import 'package:flutter/material.dart';

import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'open_link_dialog.dart';
import 'public_tournament_screen.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';
import 'tournament_form_screen.dart';
import 'widgets.dart';

class TournamentsScreen extends StatefulWidget {
  const TournamentsScreen({super.key, this.api});

  final TournamentApi? api;

  @override
  State<TournamentsScreen> createState() => _TournamentsScreenState();
}

class _TournamentsScreenState extends State<TournamentsScreen> {
  late final TournamentApi _api = widget.api ?? TournamentApi();
  List<Tournament> _items = [];
  List<Tournament> _takingEntries = [];
  bool _loading = true;
  bool _onTop = false;
  String? _error;

  String? get _token => AppScope.of(context).session?.token;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also when the person comes back, for example after an invitation that
    // was opened from a link.
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    if (onTop && !_onTop) _load();
    _onTop = onTop;
  }

  Future<void> _load() async {
    _loadOpen();
    final token = _token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in to manage tournaments.';
      });
      return;
    }
    try {
      final items = await withV1AuthRetry(
        AppScope.of(context),
        (t) => _api.list(t),
      );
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

  /// Other organisers' tournaments a captain can enter. The page works without
  /// this list, so a failure is not shown.
  Future<void> _loadOpen() async {
    try {
      final items = await _api.openForEntries();
      if (mounted) setState(() => _takingEntries = items);
    } catch (_) {}
  }

  Future<void> _enter(Tournament tournament) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PublicTournamentScreen(tournamentId: tournament.id),
      ),
    );
  }

  Future<void> _create() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const TournamentFormScreen()));
  }

  Future<void> _open(Tournament tournament) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TournamentDetailScreen(tournament: tournament),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The user's own tournaments are listed once, under "Your tournaments".
    final takingEntries = _takingEntries
        .where((open) => !_items.any((mine) => mine.id == open.id))
        .toList();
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
                                  color: AppColors.neonSoft,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  Icons.emoji_events_rounded,
                                  color: AppColors.limeVolt,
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
                                backgroundColor: AppColors.neon,
                                foregroundColor: AppColors.onNeon,
                              ),
                              onPressed: _create,
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add a tournament / series'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => openSharedLink(context),
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: const Text('Have a link? Open it here'),
                      ),
                    ),
                    if (takingEntries.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      const SectionHeader(title: 'Open for team entries'),
                      const SizedBox(height: 4),
                      for (final tournament in takingEntries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _tournamentCard(
                            scheme,
                            tournament,
                            onTap: () => _enter(tournament),
                          ),
                        ),
                    ],
                    const SizedBox(height: 10),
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

  Widget _tournamentCard(
    ColorScheme scheme,
    Tournament tournament, {
    VoidCallback? onTap,
  }) {
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => _open(tournament),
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
                      Container(height: 54, color: AppColors.hero[1]),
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
                        color: AppColors.neonSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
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
                      const SizedBox(height: 4),
                      Pill(
                        text: tournament.isDraft
                            ? 'DRAFT'
                            : tournament.isCancelled
                            ? 'CANCELLED'
                            : tournament.isCompleted
                            ? 'COMPLETED'
                            : tournament.registrationOpen
                            ? 'REG OPEN'
                            : 'PUBLISHED',
                        color: tournament.isDraft
                            ? AppColors.grey
                            : tournament.isCancelled
                            ? AppColors.red
                            : AppColors.green,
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
