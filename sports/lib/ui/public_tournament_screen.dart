import 'package:flutter/material.dart';

import '../data/v1_api.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Public tournament page opened from a shared link (`/t/<id>`): details,
/// team registration (verified accounts), published fixtures and standings.
class PublicTournamentScreen extends StatefulWidget {
  const PublicTournamentScreen({super.key, required this.tournamentId, this.v1Api});

  final String tournamentId;
  final V1Api? v1Api;

  @override
  State<PublicTournamentScreen> createState() => _PublicTournamentScreenState();
}

class _PublicTournamentScreenState extends State<PublicTournamentScreen> {
  final _playerName = TextEditingController();
  final _teamName = TextEditingController();
  final _teamShort = TextEditingController();

  V1Api get _api => widget.v1Api ?? V1Api();

  Map<String, dynamic>? _tournament;
  List<Map<String, dynamic>> _fixtures = [];
  List<Map<String, dynamic>> _standings = [];
  List<Map<String, dynamic>> _myTeams = [];
  List<Map<String, dynamic>> _teamPlayers = [];
  String? _selectedTeamId;
  String _playerRole = 'batter';
  Map<String, dynamic>? _registration;
  bool _loading = true;
  bool _regBusy = false;
  String? _error;
  String? _regError;
  String _tab = 'info';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _playerName.dispose();
    _teamName.dispose();
    _teamShort.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.fetchPublicTournament(widget.tournamentId);
      if (!mounted) return;
      setState(() {
        _tournament = data;
        _loading = false;
      });
      await Future.wait([_loadFixtures(), _loadStandings(), _loadTeams()]);
    } on V1ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.code == 'NOT_FOUND'
            ? 'This tournament is not available.'
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load this tournament. Please try again.';
      });
    }
  }

  Future<void> _loadFixtures() async {
    try {
      final items = await _api.fetchFixtures(widget.tournamentId);
      if (mounted) setState(() => _fixtures = items);
    } catch (_) {
      // Fixtures are optional; the page still shows tournament details.
    }
  }

  Future<void> _loadStandings() async {
    try {
      final rows = await _api.fetchStandings(widget.tournamentId);
      if (mounted) setState(() => _standings = rows);
    } catch (_) {
      // Standings appear only after fixtures are published.
    }
  }

  Future<void> _loadTeams() async {
    if (!mounted) return;
    final token = AppScope.of(context).accessToken;
    if (token.isEmpty) return;
    try {
      final teams = await _api.listMyTeams(token);
      if (!mounted) return;
      setState(() {
        _myTeams = teams;
        if (_selectedTeamId == null && teams.isNotEmpty) {
          _selectedTeamId = teams.first['id']?.toString();
        }
      });
      if (_selectedTeamId != null) await _loadTeamPlayers();
    } catch (_) {
      // Signed out / session expired: registration panel explains what to do.
    }
  }

  Future<void> _loadTeamPlayers() async {
    final teamId = _selectedTeamId;
    if (teamId == null) return;
    try {
      final team = await _api.fetchTeam(teamId);
      if (!mounted) return;
      final players = team['players'];
      setState(() {
        _teamPlayers = players is List
            ? players.whereType<Map>().map((p) => Map<String, dynamic>.from(p)).toList()
            : [];
      });
    } catch (_) {
      if (mounted) setState(() => _teamPlayers = []);
    }
  }

  Future<void> _createTeam() async {
    final token = AppScope.of(context).accessToken;
    final name = _teamName.text.trim();
    if (token.isEmpty || name.length < 2) {
      setState(() => _regError = 'Enter a team name (at least 2 characters).');
      return;
    }
    setState(() {
      _regBusy = true;
      _regError = null;
    });
    try {
      final created = await _api.createTeam(
        accessToken: token,
        name: name,
        shortName: _teamShort.text.trim(),
      );
      if (!mounted) return;
      _teamName.clear();
      _teamShort.clear();
      final teams = await _api.listMyTeams(token);
      if (!mounted) return;
      setState(() {
        _myTeams = teams;
        _selectedTeamId = created['id']?.toString();
        _regBusy = false;
        _teamPlayers = [];
      });
      await _loadTeamPlayers();
    } on V1ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _regBusy = false;
        _regError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _regBusy = false;
        _regError = 'Could not create the team. Please try again.';
      });
    }
  }

  Future<void> _addPlayer() async {
    final token = AppScope.of(context).accessToken;
    final teamId = _selectedTeamId;
    final name = _playerName.text.trim();
    if (token.isEmpty || teamId == null || name.isEmpty) {
      setState(() => _regError = 'Enter a player name.');
      return;
    }
    setState(() {
      _regBusy = true;
      _regError = null;
    });
    try {
      await _api.addTeamPlayer(
        accessToken: token,
        teamId: teamId,
        name: name,
        role: _playerRole,
      );
      if (!mounted) return;
      _playerName.clear();
      await _loadTeamPlayers();
      if (mounted) setState(() => _regBusy = false);
    } on V1ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _regBusy = false;
        _regError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _regBusy = false;
        _regError = 'Could not add the player. Please try again.';
      });
    }
  }

  Future<void> _submitRegistration() async {
    final token = AppScope.of(context).accessToken;
    final teamId = _selectedTeamId;
    if (token.isEmpty || teamId == null) return;
    setState(() {
      _regBusy = true;
      _regError = null;
    });
    try {
      final reg = await _api.submitTournamentRegistration(
        accessToken: token,
        tournamentId: widget.tournamentId,
        teamId: teamId,
      );
      if (!mounted) return;
      setState(() {
        _registration = reg;
        _regBusy = false;
      });
      await _loadStandings();
    } on V1ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _regBusy = false;
        _regError = error.code == 'ALREADY_REGISTERED'
            ? 'This team already has an active registration.'
            : error.code == 'REGISTRATION_CLOSED'
            ? 'Registration is not open for this tournament.'
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _regBusy = false;
        _regError = 'Could not submit the registration. Please try again.';
      });
    }
  }

  String _date(int? ms) {
    if (ms == null || ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${months[d.month - 1]} ${d.year}, $hh:$mm';
  }

  String _range(Map<String, dynamic> t) {
    final start = _date((t['startDate'] as num?)?.toInt());
    final end = _date((t['endDate'] as num?)?.toInt());
    if (start.isEmpty && end.isEmpty) return 'Dates to be announced';
    if (end.isEmpty || end == start) return start;
    return '${_date((t['startDate'] as num?)?.toInt())} – $end';
  }

  String _teamLabel(dynamic team, String fallback) {
    if (team is Map) {
      final short = team['shortName']?.toString() ?? '';
      final name = team['name']?.toString() ?? '';
      return short.isNotEmpty ? short : (name.isNotEmpty ? name : fallback);
    }
    return fallback;
  }

  Widget _fact(String label, String value) {
    return Container(
      width: 150,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.iosHairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _headerCard() {
    final t = _tournament!;
    final cap = (t['capacity'] as num?)?.toInt() ?? 0;
    final target = (t['teamTarget'] as num?)?.toInt() ?? 0;
    final slots = t['slotsLeft'] != null
        ? '${t['slotsLeft']}${(cap > 0 || target > 0) ? ' of ${cap > 0 ? cap : target}' : ''}'
        : 'Open';
    final open = t['registrationOpen'] == true;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t['name']?.toString() ?? 'Tournament',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: open ? AppColors.resultTealContainer : AppColors.iosCardElevated,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  open ? 'Registration open' : 'Registration closed',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: open ? AppColors.onResultTealContainer : AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [t['city'], t['ground']].where((v) => v != null && v.toString().trim().isNotEmpty).join(' · '),
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _fact('Dates', _range(t)),
              _fact('Format', '${t['category'] ?? 'OPEN'} · ${t['ballType'] ?? ''}'),
              _fact('Pitch', t['pitchType']?.toString() ?? '—'),
              _fact('Approved / slots', '${t['approvedCount'] ?? 0} · $slots'),
            ],
          ),
          if (t['state'] == 'draft') ...[
            const SizedBox(height: 10),
            const Text('Draft — not visible publicly in production.', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ],
        ],
      ),
    );
  }

  Widget _tabs() {
    final tabs = [('info', 'Info'), ('fixtures', 'Fixtures'), ('standings', 'Standings')];
    return Row(
      children: [
        for (final entry in tabs)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: ChoiceChip(
                label: Text(entry.$2),
                selected: _tab == entry.$1,
                onSelected: (_) => setState(() => _tab = entry.$1),
              ),
            ),
          ),
      ],
    );
  }

  Widget _registrationCard() {
    final t = _tournament!;
    final scheme = Theme.of(context).colorScheme;
    final token = AppScope.of(context).accessToken;
    final open = t['registrationOpen'] == true;
    final children = <Widget>[
      const Text('Team registration', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
    ];

    if (_registration != null) {
      children.add(
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.resultTealContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'Registration submitted · status: ${_registration!['status'] ?? 'submitted'}. The organiser will review your squad.',
            style: const TextStyle(fontSize: 12.5, color: AppColors.onResultTealContainer),
          ),
        ),
      );
    } else if (!open) {
      children.add(
        Text(
          'Registration is not open right now. Follow the tournament and come back when entries open.',
          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
        ),
      );
    } else if (token.isEmpty) {
      children.add(
        Text(
          'Sign in with WhatsApp in the ActiScore app to register your team.',
          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
        ),
      );
    } else {
      if (_myTeams.isEmpty) {
        children.addAll([
          Text('No teams yet. Create one to register:', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _teamName,
                  decoration: const InputDecoration(labelText: 'Team name'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _teamShort,
                  maxLength: 6,
                  decoration: const InputDecoration(labelText: 'Short', counterText: ''),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(64, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _regBusy ? null : _createTeam,
                child: const Text('Create'),
              ),
            ],
          ),
        ]);
      } else {
        final selected = _myTeams.any((t) => t['id'] == _selectedTeamId)
            ? _selectedTeamId
            : _myTeams.first['id'];
        children.addAll([
          DropdownButtonFormField<String>(
            initialValue: selected,
            items: [
              for (final team in _myTeams)
                DropdownMenuItem(
                  value: team['id']?.toString(),
                  child: Text('${team['name']} (${team['shortName']})'),
                ),
            ],
            onChanged: _regBusy
                ? null
                : (value) async {
                    setState(() {
                      _selectedTeamId = value;
                      _teamPlayers = [];
                      _regError = null;
                    });
                    await _loadTeamPlayers();
                  },
            decoration: const InputDecoration(labelText: 'Team'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'Squad (${_teamPlayers.length})',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _teamPlayers.length < 2 ? 'Add at least 2 players.' : 'Ready to register.',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final player in _teamPlayers)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(child: Text(player['name']?.toString() ?? 'Player')),
                  Text(
                    player['role']?.toString() ?? '',
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _playerName,
                  decoration: const InputDecoration(labelText: 'Add player name'),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: _playerRole,
                items: const [
                  DropdownMenuItem(value: 'batter', child: Text('Batter')),
                  DropdownMenuItem(value: 'bowler', child: Text('Bowler')),
                  DropdownMenuItem(value: 'allRounder', child: Text('All-rounder')),
                  DropdownMenuItem(value: 'wicketKeeper', child: Text('Keeper')),
                ],
                onChanged: _regBusy ? null : (v) => setState(() => _playerRole = v ?? 'batter'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(56, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _regBusy ? null : _addPlayer,
                child: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: (_regBusy || _teamPlayers.length < 2 || _selectedTeamId == null)
                  ? null
                  : _submitRegistration,
              child: Text(_regBusy ? 'Working…' : 'Submit registration'),
            ),
          ),
        ]);
      }
    }
    if (_regError != null) {
      children.addAll([
        const SizedBox(height: 8),
        Text(_regError!, style: const TextStyle(fontSize: 12, color: AppColors.red)),
      ]);
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }

  Widget _fixturesList() {
    if (_fixtures.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'No fixtures published yet.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final fx in _fixtures)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        fx['round']?.toString() ?? 'Fixture',
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                      ),
                    ),
                    Text(
                      fx['status']?.toString() ?? '',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  fx['teamB'] == null
                      ? '${_teamLabel(fx['teamA'], 'TBD')} — ${(fx['placeholder']?.toString().isNotEmpty ?? false) ? fx['placeholder'] : 'BYE'}'
                      : '${_teamLabel(fx['teamA'], 'TBD')} vs ${_teamLabel(fx['teamB'], 'TBD')}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                if ((fx['scheduledAt'] as num?) != null || (fx['venue']?.toString().isNotEmpty ?? false)) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if ((fx['scheduledAt'] as num?) != null) _date((fx['scheduledAt'] as num).toInt()),
                      if (fx['venue']?.toString().isNotEmpty ?? false) fx['venue'].toString(),
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _standingsTable() {
    if (_standings.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'Standings appear once fixtures are published and played.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          const Row(
            children: [
              SizedBox(width: 26, child: Text('#', style: TextStyle(fontSize: 11, color: AppColors.textMuted))),
              Expanded(child: Text('Team', style: TextStyle(fontSize: 11, color: AppColors.textMuted))),
              SizedBox(width: 28, child: Text('P', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.textMuted))),
              SizedBox(width: 28, child: Text('W', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.textMuted))),
              SizedBox(width: 28, child: Text('L', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.textMuted))),
              SizedBox(width: 34, child: Text('Pts', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.textMuted))),
              SizedBox(width: 54, child: Text('NRR', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: AppColors.textMuted))),
            ],
          ),
          const Divider(height: 14),
          for (final row in _standings)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: Text(
                      '${row['position'] ?? ''}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _teamLabel(
                        {'name': row['teamName'], 'shortName': row['shortName']},
                        row['teamName']?.toString() ?? 'Team',
                      ),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: 28, child: Text('${row['played'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                  SizedBox(width: 28, child: Text('${row['won'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                  SizedBox(width: 28, child: Text('${row['lost'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                  SizedBox(width: 34, child: Text('${row['points'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                  SizedBox(
                    width: 54,
                    child: Text(
                      row['nrrText']?.toString() ?? '0.000',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 11.5, fontFamily: AppFonts.mono),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _tournament;
    return Scaffold(
      appBar: AppBar(title: Text(t?['name']?.toString() ?? 'Tournament')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                ),
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    _headerCard(),
                    const SizedBox(height: 12),
                    _tabs(),
                    const SizedBox(height: 12),
                    if (_tab == 'info') _registrationCard(),
                    if (_tab == 'fixtures') _fixturesList(),
                    if (_tab == 'standings') _standingsTable(),
                  ],
                ),
              ),
      ),
    );
  }
}
