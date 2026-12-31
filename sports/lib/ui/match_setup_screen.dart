import 'package:flutter/material.dart';

import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'match_teams_screen.dart';
import 'start_match_shared.dart';
import 'theme.dart';

class MatchSetupScreen extends StatefulWidget {
  const MatchSetupScreen({super.key});

  @override
  State<MatchSetupScreen> createState() => _MatchSetupScreenState();
}

class _MatchSetupScreenState extends State<MatchSetupScreen> {
  StartMatchMode _mode = StartMatchMode.tournament;
  int _selectedTournament = 0;
  List<_TournamentPreview> _tournaments = const [];
  bool _loading = true;
  bool _failed = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final app = AppScope.of(context);
    if (_failed || !_loading) {
      setState(() {
        _failed = false;
        _loading = true;
      });
    }
    var items = const <Tournament>[];
    var failed = false;
    if (app.session != null) {
      try {
        // A slow server should not leave the spinner turning for long.
        items = await withV1AuthRetry(
          app,
          (token) => TournamentApi().list(token),
        ).timeout(const Duration(seconds: 15));
      } catch (_) {
        failed = true;
      }
    }
    if (!mounted) return;
    setState(() {
      _tournaments = [
        for (final item in items)
          _TournamentPreview(item.id, item.name, item.city, flowShortName(item.name)),
      ];
      _failed = failed;
      _loading = false;
    });
  }

  void _next() {
    if (_mode == StartMatchMode.tournament && (_loading || _failed)) {
      // Without the list a tournament match would quietly become a single match.
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              _loading
                  ? 'Your tournaments are still loading.'
                  : 'Your tournaments could not be loaded. Tap Try again, or choose Individual.',
            ),
          ),
        );
      return;
    }
    final inTournament =
        _mode == StartMatchMode.tournament && _tournaments.isNotEmpty;
    final draft = StartMatchDraft(
      mode: inTournament ? StartMatchMode.tournament : StartMatchMode.individual,
      tournamentName: inTournament
          ? _tournaments[_selectedTournament].name
          : null,
    );
    if (inTournament) {
      final tournamentId = _tournaments[_selectedTournament].id;
      final app = AppScope.of(context);
      draft.tournamentMatch = (overs, venue) async {
        try {
          return await withV1AuthRetry(
            app,
            (token) => TournamentApi().tournamentMatchId(
              token,
              tournamentId,
              teamAId: draft.teamA!.id,
              teamBId: draft.teamB!.id,
              overs: overs,
              venue: venue,
            ),
          );
        } on TournamentApiException catch (error) {
          // Only the organiser side may add matches to the points table.
          if (error.statusCode == 403) return null;
          rethrow;
        }
      };
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => MatchTeamsScreen(draft: draft)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.iosBg,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                _header(context),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    children: [
                      _modeSelector(),
                      const SizedBox(height: 24),
                      if (_mode == StartMatchMode.tournament)
                        _tournamentsSection()
                      else
                        _individualInfo(),
                    ],
                  ),
                ),
                SafeArea(top: false, child: _footer(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: AppColors.iosHairline.withValues(alpha: 0.4))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => Navigator.of(context).maybePop(),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.chevron_left_rounded,
                        size: 24,
                        color: AppColors.limeVolt,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Home',
                        style: AppText.titleMd.copyWith(
                          color: AppColors.limeVolt,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              const SizedBox(width: 40),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Start a match',
            style: AppText.displayLgMobile.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'What are you scoring?',
            style: AppText.bodyMd.copyWith(color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _modeSelector() {
    return Row(
      children: [
        Expanded(
          child: _ModeCard(
            icon: Icons.emoji_events_rounded,
            label: 'Tournament',
            selected: _mode == StartMatchMode.tournament,
            onTap: () => setState(() => _mode = StartMatchMode.tournament),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _ModeCard(
            icon: Icons.handshake_rounded,
            label: 'Individual',
            selected: _mode == StartMatchMode.individual,
            onTap: () => setState(() => _mode = StartMatchMode.individual),
          ),
        ),
      ],
    );
  }

  Widget _tournamentsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Your tournaments',
              style: AppText.headlineMd.copyWith(color: AppColors.textPrimary),
            ),
            const Spacer(),
            if (_tournaments.isNotEmpty)
              Text(
                '${_tournaments.length}',
                style: AppText.labelMd.copyWith(color: AppColors.textMuted),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_failed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your tournaments could not be loaded. Check the connection and try again.',
                style: AppText.bodySm.copyWith(color: AppColors.textMuted),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
          )
        else if (_tournaments.isEmpty)
          Text(
            'You have no tournaments yet. Tap Next to score a single match, or create a tournament from Home.',
            style: AppText.bodySm.copyWith(color: AppColors.textMuted),
          ),
        for (var i = 0; i < _tournaments.length; i++) ...[
          _TournamentTile(
            tournament: _tournaments[i],
            selected: _selectedTournament == i,
            onTap: () => setState(() => _selectedTournament = i),
          ),
          if (i != _tournaments.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _individualInfo() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.iosHairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.neonSoft,
              borderRadius: BorderRadius.circular(AppRadii.lg),
              border: Border.all(
                color: AppColors.limeVolt.withValues(alpha: 0.3),
              ),
            ),
            child: Icon(
              Icons.sports_cricket_rounded,
              size: 20,
              color: AppColors.limeVolt,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quick individual match',
                  style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Set up a friendly or practice match directly with your teams and custom overs.',
                  style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      decoration: BoxDecoration(
        color: AppColors.iosBg,
        border: Border(top: BorderSide(color: AppColors.iosHairline.withValues(alpha: 0.4))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: AppColors.neon,
            borderRadius: BorderRadius.circular(AppRadii.full),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadii.full),
              onTap: _next,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Next',
                      style: AppText.titleMd.copyWith(
                        color: AppColors.onNeon,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 17,
                      color: AppColors.onNeon,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: 128,
            height: 6,
            decoration: BoxDecoration(
              color: AppColors.textPrimary.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(AppRadii.full),
            ),
          ),
        ],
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
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: selected ? AppColors.iosCardElevated : AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(
          color: selected ? AppColors.limeVolt : AppColors.iosHairline,
          width: selected ? 2 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.xl),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.neonSoft
                        : AppColors.iosCardElevated,
                    borderRadius: BorderRadius.circular(AppRadii.lg),
                    border: Border.all(
                      color: selected
                          ? AppColors.limeVolt.withValues(alpha: 0.3)
                          : AppColors.iosHairline,
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: 24,
                    color: selected ? AppColors.limeVolt : AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
                ),
              ],
            ),
          ),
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
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: selected ? AppColors.iosCardElevated : AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(
          color: selected ? AppColors.limeVolt : AppColors.iosHairline,
          width: selected ? 2 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.xl),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.teamBlue.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(AppRadii.lg),
                    border: Border.all(
                      color: AppColors.teamBlue.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    tournament.mark,
                    style: TextStyle(
                      fontFamily: AppFonts.mono,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tournament.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.titleMd.copyWith(
                          color: AppColors.textPrimary,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_rounded,
                            size: 13,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tournament.city,
                            style: AppText.bodySm.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: selected ? AppColors.neon : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? AppColors.limeVolt
                          : AppColors.iosHairline,
                      width: 2,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: AppColors.onNeon,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TournamentPreview {
  const _TournamentPreview(this.id, this.name, this.city, this.mark);

  final String id;
  final String name;
  final String city;
  final String mark;
}
