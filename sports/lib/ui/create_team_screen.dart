import 'dart:async';

import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../data/tournament_api.dart';
import '../state/app_state.dart';
import 'contact_players_screen.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'team_detail_screen.dart';
import 'team_form.dart';

/// "Create your team": what the team is for, then its details. Ends on the
/// page of the new team.
class CreateTeamScreen extends StatefulWidget {
  const CreateTeamScreen({
    super.key,
    this.tournaments,
    this.pickContact = pickPhoneContact,
    this.openLink = openOutside,
  });

  final TournamentApi? tournaments;
  final Future<PickedContact?> Function() pickContact;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<CreateTeamScreen> createState() => _CreateTeamScreenState();
}

class _CreateTeamScreenState extends State<CreateTeamScreen> {
  late final _tournamentApi = widget.tournaments ?? TournamentApi();

  /// Null until the server has answered.
  List<Tournament>? _tournaments;
  String? _tournamentsError;
  bool _started = false;

  /// The form, once it was opened; it keeps what was typed after Back.
  bool _details = false;
  bool _opened = false;
  bool _forTournament = true;
  Tournament? _tournament;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_loadTournaments());
  }

  Future<void> _loadTournaments() async {
    final token = AppScope.of(context).session?.token;
    setState(() {
      _tournaments = null;
      _tournamentsError = null;
    });
    var found = <Tournament>[];
    String? error;
    try {
      if (token != null) {
        found = [
          for (final tournament in await _tournamentApi.list(token))
            if (tournament.canAddTeams) tournament,
        ];
      }
    } catch (failure) {
      error = friendlyError(failure, 'Your tournaments could not be loaded.');
    }
    if (!mounted) return;
    setState(() {
      _tournaments = found;
      _tournamentsError = error;
      // Nothing to choose from: most people are here for a team of their own.
      if (found.isEmpty && error == null) _forTournament = false;
      if (found.length == 1) _tournament = found.single;
    });
  }

  void _next() => setState(() => _details = _opened = true);

  void _back() {
    if (_saving) return;
    if (_details) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _details = false);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: PopScope(
      canPop: !_details && !_saving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 0,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _back,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: const Text(
            'Create your team',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        body: IndexedStack(
          index: _details ? 1 : 0,
          children: [
            _types(),
            if (_opened)
              NewTeamForm(
                tournaments: _tournamentApi,
                tournament: _forTournament ? _tournament : null,
                pickContact: widget.pickContact,
                openLink: widget.openLink,
                onBusy: (busy) => setState(() => _saving = busy),
                onDone: (team) => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => TeamDetailScreen(team: team),
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: _details
            ? null
            : FlowBottomCta(
                label: 'Next',
                onPressed: _forTournament && _tournament == null ? null : _next,
              ),
      ),
    ),
  );

  // ------------------------------------------------------ what the team is for
  Widget _types() {
    final tournaments = _tournaments;
    return ListView(
      key: const PageStorageKey('types'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      children: [
        const FlowSectionTitle('Select type of match'),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FlowModeCard(
                icon: Icons.emoji_events_outlined,
                label: 'Tournament',
                selected: _forTournament,
                onTap: () => setState(() => _forTournament = true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FlowModeCard(
                icon: Icons.handshake_outlined,
                label: 'Individual',
                selected: !_forTournament,
                onTap: () => setState(() => _forTournament = false),
              ),
            ),
          ],
        ),
        if (_forTournament) ...[
          const SizedBox(height: 22),
          const FlowSectionTitle('Select tournament'),
          const SizedBox(height: 10),
          if (tournaments == null)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_tournamentsError != null) ...[
            Text(
              _tournamentsError!,
              style: TextStyle(color: flowMuted, fontSize: 13),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _loadTournaments,
                child: const Text('Try again'),
              ),
            ),
          ] else if (tournaments.isEmpty)
            Text(
              'You do not organise a running tournament. Choose Individual to '
              'create a team of your own.',
              style: TextStyle(color: flowMuted, fontSize: 13, height: 1.45),
            )
          else
            for (final tournament in tournaments)
              FlowLogoCard(
                picture: FlowCupPicture(
                  name: tournament.name,
                  logoUrl: tournament.logoUrl,
                ),
                title: tournament.name,
                lines: [tournament.city],
                selected: tournament.id == _tournament?.id,
                onTap: () => setState(() => _tournament = tournament),
              ),
        ],
      ],
    );
  }

}
