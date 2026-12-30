import 'package:flutter/material.dart';

import '../data/fixture.dart';
import '../data/organiser_api.dart';
import '../data/shared_link.dart';
import '../data/tournament_api.dart';
import '../data/v1_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'contact_players_screen.dart';
import 'fixture_list.dart';
import 'message_organiser.dart';
import 'points_breakdown_sheet.dart';
import 'registration_status_screen.dart';
import 'share_sheet.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';
import 'widgets.dart';

/// Public tournament page opened from a shared link (`/t/<id>`): details,
/// team registration (verified accounts), published fixtures and standings.
class PublicTournamentScreen extends StatefulWidget {
  const PublicTournamentScreen({
    super.key,
    required this.tournamentId,
    this.v1Api,
    this.initialTab = 'info',
  });

  final String tournamentId;

  /// 'info', 'teams', 'fixtures', 'standings', 'rules' or 'announcements'.
  final String initialTab;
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
  Map<String, dynamic> _rules = const {};
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _publicTeams = [];
  List<Map<String, dynamic>> _myTeams = [];
  List<Map<String, dynamic>> _teamPlayers = [];

  /// Players of the team who do not play this tournament.
  final Set<String> _leftOut = {};
  String? _selectedTeamId;
  String _playerRole = 'batter';

  /// Current entry of each of the user's teams, by team id.
  Map<String, Map<String, dynamic>> _entries = const {};

  /// True once teams and entries are loaded, so no wrong form flashes up.
  bool _entriesReady = false;
  bool _loading = true;
  bool _regBusy = false;
  bool _alreadyRegistered = false;
  String? _error;
  String? _regError;

  /// There is an organiser to write to, and it is not this person.
  bool _canMessage = false;
  late String _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    countView(tournamentId: widget.tournamentId);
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
      await Future.wait([
        _loadFixtures(),
        _loadStandings(),
        _loadRules(),
        _loadTeams(),
        _loadAnnouncements(),
        _loadPublicTeams(),
        _loadSummary(),
      ]);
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

  Future<void> _loadRules() async {
    try {
      final rules = await _api.fetchTournamentRules(widget.tournamentId);
      if (mounted) setState(() => _rules = rules);
    } catch (_) {
      // Rules are optional; defaults apply when unavailable.
    }
  }

  Future<void> _loadAnnouncements() async {
    try {
      final items = await _api.fetchPublicTournamentAnnouncements(widget.tournamentId);
      if (mounted) setState(() => _announcements = items);
    } catch (_) {
      // Announcements are optional; the page still shows tournament details.
    }
  }

  Future<void> _loadSummary() async {
    try {
      final token = AppScope.of(context).session?.token;
      final summary = await TournamentApi().summary(token, widget.tournamentId);
      if (mounted) setState(() => _canMessage = summary?.canMessage ?? false);
    } catch (_) {
      // Only the Message button is missing.
    }
  }

  String get _name => _tournament?['name']?.toString() ?? 'Tournament';

  Future<void> _share() => showShareSheet(
    context,
    title: _name,
    lines: [_tournament?['city']?.toString() ?? '', _range(_tournament!)],
    link: publicLink('/t/${widget.tournamentId}'),
  );

  Future<void> _openFullPage() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          TournamentDetailScreen(tournament: Tournament.fromJson(_tournament!)),
    ),
  );

  Widget _fullPageLink() => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      onTap: _openFullPage,
      title: const Text(
        'Open the full tournament page',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      subtitle: const Text(
        'Scores, leaderboard, highlights and photos',
        style: TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
    ),
  );

  Future<void> _loadPublicTeams() async {
    try {
      final items = await _api.fetchPublicTournamentTeams(widget.tournamentId);
      if (mounted) setState(() => _publicTeams = items);
    } catch (_) {
      // Team list is optional.
    }
  }

  Future<void> _loadTeams() async {
    if (!mounted) return;
    final app = AppScope.of(context);
    if (app.accessToken.isEmpty) return;
    try {
      final entriesJob = _loadEntries();
      final teams = await withV1AuthRetry(
        app,
        (token) => _api.listMyTeams(token),
      );
      await entriesJob;
      if (!mounted) return;
      setState(() {
        _myTeams = teams;
        if (_selectedTeamId == null && teams.isNotEmpty) {
          _selectedTeamId = teams.first['id']?.toString();
        }
      });
      if (!_entries.containsKey(_selectedTeamId)) await _loadTeamPlayers();
    } catch (_) {
      // Signed out / session expired: registration panel explains what to do.
    } finally {
      if (mounted) setState(() => _entriesReady = true);
    }
  }

  /// A captain who comes back sees the entry, not an empty form.
  Future<void> _loadEntries() async {
    try {
      final items = await withV1AuthRetry(
        AppScope.of(context),
        (token) => _api.fetchMyEntries(token, widget.tournamentId),
      );
      if (!mounted) return;
      setState(() {
        _entries = {
          for (final entry in items)
            if (entry['canManage'] == true &&
                const [
                  'submitted',
                  'approved',
                  'waitlisted',
                ].contains(entry['status']))
              entry['teamId'].toString(): entry,
        };
        // Start with the team that has already entered.
        if (_entries.isNotEmpty && !_entries.containsKey(_selectedTeamId)) {
          _selectedTeamId = _entries.keys.first;
        }
      });
    } catch (_) {
      // Submitting again still reports an existing entry.
    }
  }

  Future<void> _openStatus() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            RegistrationStatusScreen(tournamentId: widget.tournamentId),
      ),
    );
    if (!mounted) return;
    await _loadEntries();
    if (mounted && !_entries.containsKey(_selectedTeamId)) {
      await _loadTeamPlayers();
    }
  }

  Future<void> _loadTeamPlayers() async {
    final teamId = _selectedTeamId;
    if (teamId == null) return;
    try {
      final team = await _api.fetchTeam(teamId);
      // Another team may have been chosen while this one was loading.
      if (!mounted || teamId != _selectedTeamId) return;
      final players = team['players'];
      setState(() {
        _teamPlayers = players is List
            ? players.whereType<Map>().map((p) => Map<String, dynamic>.from(p)).toList()
            : [];
      });
    } catch (_) {
      if (mounted && teamId == _selectedTeamId) {
        setState(() => _teamPlayers = []);
      }
    }
  }

  Future<void> _createTeam() async {
    final app = AppScope.of(context);
    final name = _teamName.text.trim();
    if (app.accessToken.isEmpty || name.length < 2) {
      setState(() => _regError = 'Enter a team name (at least 2 characters).');
      return;
    }
    setState(() {
      _regBusy = true;
      _regError = null;
    });
    try {
      final created = await withV1AuthRetry(
        app,
        (token) => _api.createTeam(
          accessToken: token,
          name: name,
          shortName: _teamShort.text.trim(),
        ),
      );
      if (!mounted) return;
      _teamName.clear();
      _teamShort.clear();
      final teams = await withV1AuthRetry(
        app,
        (token) => _api.listMyTeams(token),
      );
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
    final app = AppScope.of(context);
    final teamId = _selectedTeamId;
    final name = _playerName.text.trim();
    if (app.accessToken.isEmpty || teamId == null || name.isEmpty) {
      setState(() => _regError = 'Enter a player name.');
      return;
    }
    setState(() {
      _regBusy = true;
      _regError = null;
    });
    try {
      await withV1AuthRetry(
        app,
        (token) => _api.addTeamPlayer(
          accessToken: token,
          teamId: teamId,
          name: name,
          role: _playerRole,
        ),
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

  List<String> get _chosen => [
    for (final player in _teamPlayers)
      if (!_leftOut.contains(player['id'].toString())) player['id'].toString(),
  ];

  String get _squadHint {
    if (_teamPlayers.length < 2) return 'Add at least 2 players.';
    if (_chosen.length < 2) return 'Choose at least 2 players.';
    if (_chosen.length > 30) return 'Choose 30 players or fewer.';
    return 'Ready to register.';
  }

  Future<void> _addFromContacts() async {
    final teamId = _selectedTeamId;
    if (teamId == null) return;
    final team = _myTeams.firstWhere(
      (t) => t['id']?.toString() == teamId,
      orElse: () => const {},
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ContactPlayersScreen(
          teamId: teamId,
          teamName: team['name']?.toString() ?? 'your team',
          squad: {
            for (final player in _teamPlayers)
              player['id'].toString(): player['name']?.toString() ?? '',
          },
        ),
      ),
    );
    if (mounted) await _loadTeamPlayers();
  }

  Future<void> _submitRegistration() async {
    final app = AppScope.of(context);
    final teamId = _selectedTeamId;
    if (app.accessToken.isEmpty || teamId == null) return;
    setState(() {
      _regBusy = true;
      _regError = null;
    });
    try {
      final reg = await withV1AuthRetry(
        app,
        (token) => _api.submitTournamentRegistration(
          accessToken: token,
          tournamentId: widget.tournamentId,
          teamId: teamId,
          playerIds: _chosen,
        ),
      );
      if (!mounted) return;
      setState(() {
        _entries = {..._entries, teamId: reg};
        _regBusy = false;
      });
      await _loadStandings();
    } on V1ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _regBusy = false;
        _alreadyRegistered = error.code == 'ALREADY_REGISTERED';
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

  /// Tournament dates are whole days, so no clock time.
  String _day(Object? ms) => _date((ms as num?)?.toInt()).split(',').first;

  String _range(Map<String, dynamic> t) {
    final start = _day(t['startDate']);
    final end = _day(t['endDate']);
    if (start.isEmpty && end.isEmpty) return 'Dates to be announced';
    if (end.isEmpty || end == start) return start;
    return '$start – $end';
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
    // Screen minus page and card padding and the gap, split in two.
    final width = (MediaQuery.sizeOf(context).width - 32 - 34 - 10) / 2;
    return Container(
      width: width.clamp(120, 240).toDouble(),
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
              if (t['registrationClosesAt'] is num)
                _fact(
                  'Last date for entries',
                  formatLastDate(
                    DateTime.fromMillisecondsSinceEpoch(
                      (t['registrationClosesAt'] as num).toInt(),
                    ),
                  ),
                ),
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
    final tabs = [
      ('info', 'Info'),
      ('teams', 'Teams'),
      ('fixtures', 'Fixtures'),
      ('standings', 'Standings'),
      ('rules', 'Rules'),
      ('announcements', 'Announcements'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(entry.$2),
                selected: _tab == entry.$1,
                onSelected: (_) => setState(() => _tab = entry.$1),
              ),
            ),
        ],
      ),
    );
  }

  Widget _publicTeamsList() {
    if (_publicTeams.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'No approved teams yet. Teams appear here after the organiser approves their registration.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final entry in _publicTeams)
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
                        entry['team'] is Map
                            ? (entry['team']['name']?.toString() ?? 'Team')
                            : 'Team',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      '${(entry['roster'] as List?)?.length ?? 0} players',
                      style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final player in (entry['roster'] as List?) ?? const [])
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.iosCardElevated,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          player is Map
                              ? '${player['name'] ?? 'Player'}${(player['role']?.toString().isNotEmpty ?? false) ? ' · ${playerRoleLabel(player['role'])}' : ''}'
                              : '$player',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _announcementsList() {
    if (_announcements.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'No announcements published yet.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    String categoryLabel(String value) => value
        .split('_')
        .map((word) => word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
    return Column(
      children: [
        for (final item in _announcements)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: item['pinned'] == true
                    ? AppColors.teal.withValues(alpha: 0.6)
                    : scheme.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (item['pinned'] == true)
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.push_pin_rounded, size: 15, color: AppColors.teal),
                      ),
                    Expanded(
                      child: Text(
                        item['title']?.toString() ?? 'Announcement',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    categoryLabel(item['category']?.toString() ?? 'general'),
                    if ((item['publishedAt'] as num?) != null)
                      _date((item['publishedAt'] as num).toInt()),
                  ].join(' · '),
                  style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 8),
                Text(
                  item['message']?.toString() ?? '',
                  style: const TextStyle(fontSize: 12.5, height: 1.45),
                ),
                if ((item['imageUrl']?.toString().isNotEmpty ?? false)) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      item['imageUrl'].toString(),
                      height: 140,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  /// What happens next, in the words the captain needs.
  String _submittedText(Map<String, dynamic> reg) {
    final missing = pendingPlayers(reg).length;
    if (missing > 0) {
      return 'Your team is on the waiting list. $missing player${missing == 1 ? '' : 's'} still need${missing == 1 ? 's' : ''} to register on ActiScore. Send them their links, and your entry goes to the organiser once everyone has joined.';
    }
    if (reg['status'] == 'waitlisted') return registrationMessage(reg);
    if (reg['status'] == 'approved') return registrationMessage(reg);
    return 'Registration submitted · status: ${reg['status'] ?? 'submitted'}. The organiser will review your squad.';
  }

  Widget _statusButton(String label) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: OutlinedButton(
      onPressed: _openStatus,
      child: Text(label),
    ),
  );

  Widget _teamPicker() => DropdownButtonFormField<String>(
    initialValue: _myTeams.any((t) => t['id'] == _selectedTeamId)
        ? _selectedTeamId
        : _myTeams.first['id']?.toString(),
    isExpanded: true,
    items: [
      for (final team in _myTeams)
        DropdownMenuItem(
          value: team['id']?.toString(),
          child: Text(
            '${team['name']} (${team['shortName']})',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: _regBusy
        ? null
        : (value) async {
            setState(() {
              _selectedTeamId = value;
              _teamPlayers = [];
              _regError = null;
              _alreadyRegistered = false;
            });
            await _loadTeamPlayers();
          },
    decoration: const InputDecoration(labelText: 'Team'),
  );

  Widget _registrationCard() {
    final t = _tournament!;
    final scheme = Theme.of(context).colorScheme;
    final token = AppScope.of(context).accessToken;
    final open = t['registrationOpen'] == true;
    final children = <Widget>[
      const Text('Team registration', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
    ];

    final entry = _entries[_selectedTeamId];
    if (entry != null) {
      if (_myTeams.length > 1) {
        children.addAll([_teamPicker(), const SizedBox(height: 10)]);
      }
      children.add(
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.resultTealContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            _submittedText(entry),
            style: const TextStyle(fontSize: 12.5, color: AppColors.onResultTealContainer),
          ),
        ),
      );
      children.add(
        _statusButton(
          pendingPlayers(entry).isEmpty
              ? 'View registration'
              : 'Send links to players',
        ),
      );
    } else if (token.isNotEmpty && !_entriesReady) {
      children.add(
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(child: CircularProgressIndicator()),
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
          TextField(
            controller: _teamName,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Team name',
              counterText: '',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _teamShort,
                  maxLength: 6,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Short name, e.g. CSK',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(88, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: _regBusy ? null : _createTeam,
                child: const Text('Create'),
              ),
            ],
          ),
        ]);
      } else {
        children.addAll([
          _teamPicker(),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                _chosen.length == _teamPlayers.length
                    ? 'Squad (${_teamPlayers.length})'
                    : 'Squad (${_chosen.length} of ${_teamPlayers.length})',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _squadHint,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final player in _teamPlayers)
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                visualDensity: VisualDensity.compact,
                controlAffinity: ListTileControlAffinity.leading,
                value: !_leftOut.contains(player['id'].toString()),
                onChanged: _regBusy
                    ? null
                    : (plays) => setState(() {
                        final id = player['id'].toString();
                        plays == true ? _leftOut.remove(id) : _leftOut.add(id);
                      }),
                title: Text(player['name']?.toString() ?? 'Player'),
                secondary: Text(
                  playerRoleLabel(player['role']),
                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: _playerName,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Add player name',
              counterText: '',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: DropdownButton<String>(
                isExpanded: true,
                value: _playerRole,
                items: const [
                  DropdownMenuItem(value: 'batter', child: Text('Batter')),
                  DropdownMenuItem(value: 'bowler', child: Text('Bowler')),
                  DropdownMenuItem(value: 'allRounder', child: Text('All-rounder')),
                  DropdownMenuItem(value: 'wicketKeeper', child: Text('Keeper')),
                ],
                onChanged: _regBusy ? null : (v) => setState(() => _playerRole = v ?? 'batter'),
              )),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(88, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: _regBusy ? null : _addPlayer,
                child: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: _regBusy ? null : _addFromContacts,
            icon: const Icon(Icons.contacts_outlined, size: 18),
            label: const Text('Add from contacts'),
          ),
          const SizedBox(height: 6),
          const Text(
            'Every player needs their own ActiScore account. After you submit, you get a link for each player who has not registered yet.',
            style: TextStyle(fontSize: 11.5, height: 1.4, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: (_regBusy || _chosen.length < 2 || _chosen.length > 30 || _selectedTeamId == null)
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
        if (_alreadyRegistered) _statusButton('View registration'),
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
    return FixtureSections(
      fixtures: _fixtures.map(Fixture.fromJson).toList(),
      onTap: (fixture) => openFixtureScorecard(context, fixture),
    );
  }

  Widget _rulesCard() {
    if (_rules.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'Standard points rules apply: Win 2 pts · Tie 1 pt · No result 1 pt · Loss 0 pts.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final win = _rules['pointsWin'] ?? 2;
    final tie = _rules['pointsTie'] ?? 1;
    final noResult = _rules['pointsNoResult'] ?? 1;
    final loss = _rules['pointsLoss'] ?? 0;
    final order = (_rules['tieBreakOrder'] as List?)?.map((e) => '$e').toList() ?? const [];
    final bonusMatches = [
      for (final fixture in _fixtures.map(Fixture.fromJson))
        if (fixture.bonusEligible)
          '${fixture.sideName(first: true)} vs ${fixture.sideName(first: false)}',
    ];
    Widget fact(String label, String value) => Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.teal),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Points rules',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'Points awarded in the tournament points table.',
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  fact('Win', '$win pts'),
                  fact('Tie', '$tie pt${tie == 1 ? '' : 's'}'),
                  fact('No result', '$noResult pt${noResult == 1 ? '' : 's'}'),
                  fact('Loss', '$loss pt${loss == 1 ? '' : 's'}'),
                ],
              ),
              if (_rules['bonusEnabled'] == true) ...[
                const SizedBox(height: 12),
                Text(
                  'Bonus: the winner of a bonus match gets ${_rules['bonusPoints'] ?? 1} extra. '
                  'A tie or no result gives no bonus.',
                  style: const TextStyle(fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 4),
                Text(
                  bonusMatches.isEmpty
                      ? 'The organiser has not chosen a bonus match yet.'
                      : 'Bonus matches: ${bonusMatches.join(', ')}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ],
              if (order.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Tie-break order: ${order.map((e) => e.toString().replaceAll('_', ' ')).join(' → ')}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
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
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showPointsBreakdown(context, row),
              child: Padding(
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
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _tournament;
    return Scaffold(
      appBar: AppBar(
        title: Text(_name),
        actions: [
          if (_canMessage)
            IconButton(
              tooltip: 'Message the organiser',
              onPressed: () => messageOrganiser(
                context,
                tournamentId: widget.tournamentId,
                tournamentName: _name,
              ),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
            ),
          if (t != null)
            IconButton(
              tooltip: 'Share tournament',
              onPressed: _share,
              icon: const Icon(Icons.ios_share_rounded),
            ),
        ],
      ),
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
                    _fullPageLink(),
                    const SizedBox(height: 12),
                    _tabs(),
                    const SizedBox(height: 12),
                    if (_tab == 'info') _registrationCard(),
                    if (_tab == 'teams') _publicTeamsList(),
                    if (_tab == 'fixtures') _fixturesList(),
                    if (_tab == 'standings') _standingsTable(),
                    if (_tab == 'rules') _rulesCard(),
                    if (_tab == 'announcements') _announcementsList(),
                  ],
                ),
              ),
      ),
    );
  }
}
