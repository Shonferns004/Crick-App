import 'dart:async';

import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'flow_widgets.dart';
import 'match_teams_screen.dart';
import 'rounds_screen.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// "Start a match": inside a tournament and one of its rounds, or a match of
/// its own.
class MatchSetupScreen extends StatefulWidget {
  const MatchSetupScreen({super.key, this.tournaments});

  final TournamentApi? tournaments;

  @override
  State<MatchSetupScreen> createState() => _MatchSetupScreenState();
}

class _MatchSetupScreenState extends State<MatchSetupScreen> {
  late final _api = widget.tournaments ?? TournamentApi();
  final _roundsKey = GlobalKey();

  bool _inTournament = true;
  List<Tournament> _tournaments = const [];

  /// Nothing is chosen for somebody: a match must not land in a tournament
  /// by accident.
  Tournament? _tournament;
  String? _round;
  bool _loading = true;
  bool _failed = false;
  bool _saving = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final app = AppScope.of(context);
    if (!_loading) {
      setState(() {
        _failed = false;
        _loading = true;
      });
    }
    var items = const <Tournament>[];
    var failed = false;
    if (app.session != null) {
      try {
        // A slow server should not leave the grey cards there for long.
        items = await withV1AuthRetry(
          app,
          (token) => _api.list(token),
        ).timeout(const Duration(seconds: 15));
      } catch (_) {
        failed = true;
      }
    }
    if (!mounted) return;
    setState(() {
      _tournaments = items;
      _failed = failed;
      _loading = false;
    });
  }

  void _choose(Tournament tournament) {
    if (_tournament?.id == tournament.id) return;
    setState(() {
      _tournament = tournament;
      _round = null;
    });
  }

  void _showRounds() {
    final rounds = _roundsKey.currentContext;
    if (rounds == null) return;
    unawaited(
      Scrollable.ensureVisible(
        rounds,
        alignment: 0.6,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      ),
    );
  }

  Future<void> _addRounds() async {
    final tournament = _tournament!;
    final added = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => RoundsScreen(there: tournament.rounds),
      ),
    );
    if (added == null || added.isEmpty || !mounted) return;
    setState(() => _saving = true);
    try {
      final saved = await withV1AuthRetry(
        AppScope.of(context),
        (token) => _api.update(token, tournament.id, {
          'rounds': [...tournament.rounds, ...added],
        }),
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _tournaments = [
          for (final one in _tournaments)
            if (one.id == saved.id) saved else one,
        ];
        if (_tournament?.id == saved.id) _tournament = saved;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _showRounds());
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      flowWarn(
        context,
        error is TournamentApiException && error.statusCode == 403
            ? 'Only the organiser of this tournament can add rounds.'
            : friendlyError(error, 'The rounds could not be saved.'),
      );
    }
  }

  Future<void> _next() async {
    final tournament = _inTournament ? _tournament : null;
    if (_inTournament && tournament == null) return;
    if (tournament != null) {
      if (tournament.rounds.isEmpty) {
        final goOn = await flowAsk(
          context,
          title: 'Add rounds',
          text:
              'You have not added rounds and groups. The points table will '
              'show all teams in one group.\n\n'
              '*For a semi final or final, add its round first.\n'
              '*A knockout tournament needs no points table.\n\n'
              'Do you want to continue?',
        );
        if (!mounted) return;
        if (!goOn) return _showRounds();
      } else if (_round == null) {
        await flowTell(context, 'Select tournament round to create a match.');
        if (mounted) _showRounds();
        return;
      }
    }
    final app = AppScope.of(context);
    final draft = StartMatchDraft(tournament: tournament, round: _round ?? '');
    if (tournament != null) {
      draft
        ..likeTournament(await app.repository.getMatches())
        ..tournamentMatch = (overs, venue) async {
          try {
            return await withV1AuthRetry(
              app,
              (token) => _api.tournamentMatchId(
                token,
                tournament.id,
                teamAId: draft.teamA!.id,
                teamBId: draft.teamB!.id,
                overs: overs,
                venue: venue,
                round: draft.round,
              ),
            );
          } on TournamentApiException catch (error) {
            // Only the organiser side may add matches to the points table.
            if (error.statusCode == 403) return null;
            rethrow;
          }
        };
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MatchTeamsScreen(draft: draft, tournaments: _api),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: const FlowAppBar(),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(
              16,
              4,
              16,
              FlowFloatingButton.room,
            ),
            children: [
              const Text(
                'Start a match',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                'What are you scoring?',
                style: TextStyle(fontSize: 14, color: flowMuted),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (final (i, (icon, label)) in const [
                    (Icons.emoji_events_outlined, 'Tournament'),
                    (Icons.handshake_outlined, 'Individual'),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(
                      child: FlowModeCard(
                        icon: icon,
                        label: label,
                        selected: _inTournament == (i == 0),
                        onTap: () => setState(() => _inTournament = i == 0),
                      ),
                    ),
                  ],
                ],
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                child: _inTournament
                    ? _tournamentPart()
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
          FlowFloatingButton(
            label: 'Next',
            loading: _saving,
            onPressed: _inTournament && _tournament == null ? null : _next,
          ),
        ],
      ),
    ),
  );

  Widget _tournamentPart() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 22),
      const FlowSectionTitle('Your tournaments'),
      const SizedBox(height: 12),
      if (_loading)
        const FlowWaitingCards()
      else if (_failed) ...[
        const FlowSmallPrint(
          'Your tournaments could not be loaded. Check the connection and try again.',
        ),
        TextButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Try again'),
        ),
      ] else if (_tournaments.isEmpty)
        const FlowSmallPrint(
          'You have no tournaments yet. Choose Individual to score a single '
          'match, or create a tournament from Home.',
        ),
      for (final tournament in _tournaments)
        FlowLogoCard(
          key: Key('tournament-${tournament.id}'),
          picture: FlowCupPicture(
            name: tournament.name,
            logoUrl: tournament.logoUrl,
          ),
          title: tournament.name,
          lines: [tournament.city],
          selected: _tournament?.id == tournament.id,
          onTap: () => _choose(tournament),
        ),
      if (_tournament case final tournament?) ...[
        const SizedBox(height: 12),
        Row(
          key: _roundsKey,
          children: [
            const Expanded(child: FlowSectionTitle('Select rounds')),
            Material(
              color: AppColors.neonSoft,
              shape: StadiumBorder(side: BorderSide(color: flowTeal)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _saving ? null : _addRounds,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 16, color: flowText),
                      const SizedBox(width: 4),
                      const Text(
                        'Add new round',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final text = MediaQuery.textScalerOf(context);
            final columns = box.maxWidth / text.scale(1) < 300 ? 2 : 3;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final round in tournament.rounds)
                  _RoundCard(
                    round: round,
                    // All equally large, in straight rows.
                    size: Size(
                      ((box.maxWidth - 10 * (columns - 1)) / columns)
                          .floorToDouble(),
                      26 + text.scale(36),
                    ),
                    selected: _round == round,
                    onTap: () => setState(() => _round = round),
                  ),
              ],
            );
          },
        ),
      ],
    ],
  );
}

class _RoundCard extends StatelessWidget {
  const _RoundCard({
    required this.round,
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final String round;
  final Size size;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: size.width,
        height: size.height,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.neonSoft : flowSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          round,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}
