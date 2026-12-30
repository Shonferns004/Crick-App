import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/fixture.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/mvp_api.dart';
import '../data/organiser_api.dart';
import '../data/shared_link.dart';
import '../data/support.dart';
import '../data/tournament_api.dart';
import '../data/tournament_stats.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'dispose_on_close.dart';
import 'fixture_create_screen.dart';
import 'fixture_list.dart';
import 'fixture_sheets.dart';
import 'gallery.dart';
import 'go_live_chooser.dart';
import 'match_center_screen.dart';
import 'match_details_screen.dart';
import 'manual_team_screen.dart';
import 'match_setup_screen.dart';
import 'message_organiser.dart';
import 'mvp_breakdown_sheet.dart';
import 'organiser_profile_screen.dart';
import 'points_breakdown_sheet.dart';
import 'points_rules_screen.dart';
import 'public_tournament_screen.dart';
import 'registration_status_screen.dart';
import 'scoring_screen.dart';
import 'share_sheet.dart';
import 'start_match_shared.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'tournament_collab_screens.dart';
import 'tournament_form_screen.dart';
import 'tournament_groups_screen.dart';
import 'tournament_insights_screen.dart';
import 'widgets.dart';
import 'your_highlights_tab.dart';

class TournamentDetailScreen extends StatefulWidget {
  const TournamentDetailScreen({
    super.key,
    required this.tournament,
    this.api,
    this.initialTab,
  });

  final Tournament tournament;
  final TournamentApi? api;

  /// Tab to start on, for example 'Registrations'.
  final String? initialTab;

  @override
  State<TournamentDetailScreen> createState() => _TournamentDetailScreenState();
}

class _TournamentDetailScreenState extends State<TournamentDetailScreen>
    with TickerProviderStateMixin {
  late final TournamentApi _api = widget.api ?? TournamentApi();
  late Tournament _tournament = widget.tournament;
  TournamentStats _stats = TournamentStats.empty;
  TournamentMvpResult _mvp = TournamentMvpResult.empty;
  List<Match> _matches = [];
  Map<String, Team> _teams = {};
  bool _loading = true;
  bool _started = false;
  int _matchFilter = 0;
  int _boardMode = 0; // 0 batting, 1 bowling

  Map<String, dynamic> _access = const {
    'role': 'viewer',
    'permissions': [],
    'owner': false,
    'authenticated': false,
    'canManageMembers': false,
    'canManageRegistrations': false,
    'canManageAnnouncements': false,
    'canApproveAnnouncements': false,
    'canSubmitAnnouncements': false,
    'canManageFixtures': false,
    'canManageRules': false,
    'canScoreMatches': false,
  };
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _approvedTeams = [];
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _invitations = [];
  List<Map<String, dynamic>> _registrations = [];
  bool _registrationsLoaded = false;

  /// Teams whose approval, rejection or fee is being saved right now. Only
  /// their own card waits; the organiser can go on with the other teams.
  final Set<String> _reviewing = {};
  int _reviewsDone = 0;
  FixtureList _schedule = const FixtureList();
  List<Map<String, dynamic>> _table = [];
  List<String> _permissionKeys = tournamentPermissionKeys;
  TabController? _tabController;
  bool _initialTabShown = false;

  /// False until the server has said what this person may do here.
  bool _accessKnown = false;

  /// Followers, organiser card and share link; null until loaded or on an
  /// older server.
  TournamentSummary? _summary;
  bool _followBusy = false;
  String _teamQuery = '';
  bool _collabBusy = false;

  String? get _token => AppScope.of(context).session?.token;

  Future<T> _authed<T>(Future<T> Function(String token) call) =>
      withV1AuthRetry(AppScope.of(context), call);

  bool get _canManageMembers => _access['canManageMembers'] == true;
  bool get _canManageRegistrations => _access['canManageRegistrations'] == true;
  bool get _canManageAnnouncements => _access['canManageAnnouncements'] == true;
  bool get _canApproveAnnouncements => _access['canApproveAnnouncements'] == true;
  bool get _canSubmitAnnouncements => _access['canSubmitAnnouncements'] == true;
  /// Buttons that change the tournament are only for its organiser.
  bool get _canEdit =>
      _isOwner ||
      ((_access['permissions'] as List?)?.contains('manage_tournament') ?? false);
  bool get _canManageRules => _access['canManageRules'] == true;
  bool get _canAddMatches => _canEdit || _access['canManageFixtures'] == true;
  bool get _isOwner => _access['role'] == 'owner' || _access['owner'] == true;
  bool get _isCaptainRole {
    final role = _access['role']?.toString() ?? '';
    return role == 'captain' || role == 'manager' || _canSubmitAnnouncements;
  }

  List<String> get _tabLabels => [
    'Matches',
    'Leaderboard',
    'Points Table',
    'Teams',
    'Stats',
    'Highlights',
    'Sponsors',
    'Heroes',
    'Profile',
    'Announcements',
    if (_canManageMembers) 'Members',
    if (_canManageRegistrations) 'Registrations',
  ];

  void _syncTabController() {
    final count = _tabLabels.length;
    final current = _tabController;
    if (current != null && current.length == count) return;
    var oldIndex = current?.index ?? 0;
    final wanted = _tabLabels.indexOf(widget.initialTab ?? '');
    if (!_initialTabShown && wanted >= 0) {
      _initialTabShown = true;
      oldIndex = wanted;
    }
    _tabController = TabController(
      length: count,
      vsync: this,
      initialIndex: oldIndex.clamp(0, count - 1),
    );
    current?.dispose();
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    countView(tournamentId: _tournament.id);
    _load();
  }

  Future<void> _refreshCollab() async {
    if (_token == null) return;
    final id = _tournament.id;
    Map<String, dynamic> access;
    try {
      access = await _authed((t) => _api.access(token: t, id: id));
    } catch (_) {
      // Collaboration data is optional; the rest of the detail screen works.
      if (mounted) setState(() => _accessKnown = true);
      return;
    }
    if (!mounted) return;
    setState(() {
      _access = access;
      _accessKnown = true;
    });

    final reviewsBefore = _reviewsDone;
    // Each part shows as soon as it arrives; a failed one keeps what it had.
    Future<void> part<T>(Future<T> Function() load, void Function(T) show) async {
      try {
        final value = await load();
        if (mounted) setState(() => show(value));
      } catch (_) {}
    }

    await Future.wait([
      part(() => _api.approvedTeams(id), (v) => _approvedTeams = v),
      part(
        () => _authed((t) => _api.announcements(token: t, id: id)),
        (v) => _announcements = v,
      ),
      if (_canManageMembers) ...[
        part(() => _authed((t) => _api.members(t, id)), (v) {
          _members = v.items;
          if (v.permissionKeys.isNotEmpty) _permissionKeys = v.permissionKeys;
        }),
        part(
          () => _authed((t) => _api.invitations(t, id)),
          (v) => _invitations = v,
        ),
      ],
      if (_canManageRegistrations)
        part(
          () => _authed((t) => _api.registrations(t, id)),
          (v) {
            // A list from before the last review would undo it on screen.
            if (reviewsBefore != _reviewsDone) return;
            _registrations = v;
            _registrationsLoaded = true;
          },
        ),
    ]);
  }

  Future<void> _loadFixtures() async {
    try {
      final schedule = await _api.fixtures(_tournament.id);
      if (!mounted) return;
      setState(() => _schedule = schedule);
      // Points come from league matches, so a pure knockout has no table.
      final league = schedule.items.any((f) => !schedule.isKnockout(f));
      final table = league
          ? await _api.standings(_tournament.id)
          : const <Map<String, dynamic>>[];
      if (mounted) setState(() => _table = table);
    } catch (_) {
      // The page still works; pulling to refresh tries again.
    }
  }

  Future<void> _createSchedule() async {
    final teams = [
      for (final entry in _approvedTeams)
        if (FixtureTeam.fromJson(entry['team']) case final team?) team,
    ];
    if (teams.length < 2) {
      _snack('Approve at least 2 teams first. Open the Registrations tab.');
      return;
    }
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FixtureCreateScreen(
          tournament: _tournament,
          teams: teams,
          api: widget.api,
        ),
      ),
    );
    if (published != true || !mounted) return;
    _snack('Schedule published. Captains have been informed.');
    await _loadFixtures();
  }

  /// Runs one change on the schedule and shows the fresh list.
  Future<void> _changeSchedule(
    Future<String> Function(String token) action,
  ) async {
    if (_collabBusy) return;
    setState(() => _collabBusy = true);
    try {
      final message = await _authed(action);
      if (mounted) _snack(message);
    } catch (error) {
      if (mounted) _snack(friendlyError(error, 'Could not update the match.'));
    } finally {
      if (mounted) setState(() => _collabBusy = false);
    }
    await _loadFixtures();
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deleteStage(FixtureStage stage) async {
    final sure = await _confirm(
      'Delete ${stage.name}?',
      'All matches of this schedule are removed. Teams stay in the tournament.',
      'Delete',
    );
    if (!sure || !mounted) return;
    await _changeSchedule((token) async {
      await _api.deleteFixtureStage(token, _tournament.id, stage.id);
      return 'Schedule deleted';
    });
  }

  Future<void> _openFixture(Fixture fixture) async {
    if (!_canAddMatches && _access['canScoreMatches'] != true) {
      return openFixtureScorecard(context, fixture);
    }
    final action = await showFixtureActions(
      context,
      fixture,
      canManage: _canAddMatches,
    );
    if (action == null || !mounted) return;
    final id = _tournament.id;
    switch (action) {
      case FixtureAction.score:
        await _scoreFixture(fixture);
      case FixtureAction.scorecard:
        await openFixtureScorecard(context, fixture);
      case FixtureAction.edit:
        final change = await showFixtureEditor(
          context,
          fixture,
          city: _tournament.city,
        );
        if (change == null || !mounted) return;
        await _changeSchedule((token) async {
          await _api.updateFixture(
            token,
            id,
            fixture.id,
            scheduledAt: change.at,
            venue: change.venue,
          );
          return 'Match details saved';
        });
      case FixtureAction.result:
        final result = await showFixtureResult(
          context,
          fixture,
          knockout: _schedule.isKnockout(fixture),
        );
        if (result == null || !mounted) return;
        await _changeSchedule((token) async {
          await _api.setFixtureResult(
            token,
            id,
            fixture.id,
            status: result.status,
            winnerTeamId: result.winnerTeamId,
          );
          return 'Result saved';
        });
      case FixtureAction.remind:
        await _changeSchedule((token) async {
          final count = await _api.remindFixture(token, id, fixture.id);
          return count == 0
              ? 'The captains already have a reminder for this match'
              : 'Reminder sent to $count captain${count == 1 ? '' : 's'}';
        });
      case FixtureAction.cancel:
        final sure = await _confirm(
          'Cancel this match?',
          'It stays in the schedule as cancelled. You can reschedule it later.',
          'Cancel match',
        );
        if (!sure || !mounted) return;
        await _changeSchedule((token) async {
          await _api.setFixtureResult(token, id, fixture.id, status: 'cancelled');
          return 'Match cancelled';
        });
    }
  }

  /// Opens scoring with both teams and their registered squads filled in.
  Future<void> _scoreFixture(Fixture fixture) async {
    final repo = AppScope.of(context).repository;
    if (fixture.live) {
      await _open(ScoringScreen(matchId: fixture.matchId));
      if (mounted) await _load();
      return;
    }
    setState(() => _collabBusy = true);
    await repo.refresh();
    if (!mounted) return;
    setState(() => _collabBusy = false);
    final teams = {for (final team in await repo.getTeams()) team.id: team};
    final teamA = teams[fixture.teamA?.id];
    final teamB = teams[fixture.teamB?.id];
    if (!mounted) return;
    if (teamA == null || teamB == null) {
      _snack('Could not load both teams. Check your connection and try again.');
      return;
    }
    final draft = StartMatchDraft(
      mode: StartMatchMode.tournament,
      tournamentName: _tournament.name,
    )
      ..teamA = teamA
      ..teamB = teamB
      ..tossWinnerId = teamA.id
      ..ground = fixture.venue
      ..linkMatch = (overs) => _authed(
        (token) => _api.fixtureMatchId(token, _tournament.id, fixture.id, overs: overs),
      );
    if (_tournament.city.isNotEmpty) draft.city = _tournament.city;
    draft.scheduledAt = fixture.scheduledAt ?? draft.scheduledAt;
    for (final team in [teamA, teamB]) {
      final players = await repo.getPlayers(teamId: team.id);
      final entry = _approvedTeams.where(
        (row) => FixtureTeam.fromJson(row['team'])?.id == team.id,
      );
      final squad = {
        for (final row in entry)
          for (final player in (row['roster'] as List?) ?? const [])
            if (player is Map) player['playerId'].toString(),
      };
      draft.squads[team.id] = players;
      draft.selected[team.id] = {
        for (final player in players)
          if (squad.isEmpty || squad.contains(player.id)) player.id,
      };
    }
    if (!mounted) return;
    final matchId = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => MatchDetailsScreen(draft: draft)),
    );
    if (matchId == null || !mounted) return;
    await _open(ScoringScreen(matchId: matchId, fresh: true));
    if (mounted) await _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    // The page shows what the phone already has; each part from the server is
    // filled in when it arrives.
    _refreshCollab();
    _loadFixtures();
    _loadSummary();
    _loadDetail();
    _loadMvp();
    try {
      final results = await Future.wait([repo.getMatches(), repo.getTeams()]);
      final all = results[0] as List<Match>;
      final teams = results[1] as List<Team>;
      final mine =
          all
              .where(
                (m) =>
                    m.tournament.trim().toLowerCase() ==
                    _tournament.name.trim().toLowerCase(),
              )
              .toList()
            ..sort(
              (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                a.createdAt ?? DateTime(0),
              ),
            );
      final stats = await TournamentStats.build(repo, mine);
      if (!mounted) return;
      setState(() {
        _matches = mine;
        _teams = {for (final t in teams) t.id: t};
        _stats = stats;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _loadDetail() async {
    if (_token == null) return;
    try {
      final detail = await _authed((t) => _api.get(t, _tournament.id));
      if (mounted) setState(() => _tournament = detail);
    } catch (_) {
      // Keep the header we already have.
    }
  }

  Future<void> _loadMvp() async {
    try {
      final mvp = await MvpApi().forTournament(_tournament.id);
      if (mounted) setState(() => _mvp = mvp);
    } catch (_) {
      // MVP points come from the backend engine; the page still works without
      // them when the server is unreachable.
    }
  }

  Future<void> _loadSummary() async {
    try {
      final summary = _token == null
          ? await _api.summary(null, _tournament.id)
          : await _authed((t) => _api.summary(t, _tournament.id));
      if (mounted) setState(() => _summary = summary);
    } catch (_) {
      // The page works without followers and the organiser card.
    }
  }

  Future<void> _toggleFollow() async {
    final summary = _summary;
    if (_token == null) {
      _snack('Log in to follow this tournament.');
      return;
    }
    if (summary == null) {
      _snack('Following tournaments comes with the next server update.');
      return;
    }
    if (_followBusy) return;
    setState(() => _followBusy = true);
    try {
      final result = await _authed(
        (t) => _api.setFollow(t, _tournament.id, follow: !summary.isFollowing),
      );
      if (!mounted) return;
      setState(() {
        _summary = summary.withFollow(
          followerCount: result.followerCount,
          isFollowing: result.following,
        );
      });
      _snack(result.following ? 'Following ${_tournament.name}' : 'Unfollowed');
    } catch (error) {
      if (mounted) {
        _snack(error is TournamentApiException ? error.message : 'Could not follow. Try again.');
      }
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  Future<void> _showQr() async {
    final url = await _api.qrImageUrl(_tournament.id);
    if (!mounted) return;
    final link = _link;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Tournament QR code',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Text(
                _tournament.name.toUpperCase(),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              if (_tournament.city.isNotEmpty)
                Text(
                  _tournament.city,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 14),
              Container(
                width: 230,
                height: 230,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : const Center(child: CircularProgressIndicator()),
                  errorBuilder: (_, _, _) => const Center(
                    child: Text(
                      'The QR code comes with the next server update.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black87, fontSize: 12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Let cricketers find this tournament easily with the QR code above.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'ID: ${_tournament.id}',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: link));
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                        _snack('Tournament link copied');
                      },
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Copy link'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      // Opens the picture, where the phone can save or share it.
                      onPressed: () => launchUrl(
                        Uri.parse(url),
                        mode: LaunchMode.externalApplication,
                      ).catchError((_) => false),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Save QR'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _link => publicLink('/t/${_tournament.id}');

  Future<void> _share() => showShareSheet(
    context,
    title: _tournament.name,
    lines: [_tournament.city, _tournament.dateRange],
    link: _link,
  );

  Future<void> _message() => messageOrganiser(
    context,
    tournamentId: _tournament.id,
    tournamentName: _tournament.name,
  );

  Future<void> _openOrganiser(TournamentSummary summary) => _open(
    OrganiserProfileScreen(
      userId: summary.organiserId,
      messageAbout: summary.canMessage
          ? (id: _tournament.id, name: _tournament.name)
          : null,
    ),
  );

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _savePatch(Map<String, dynamic> payload) async {
    final token = _token;
    if (token == null) return;
    try {
      final updated = await _authed(
        (t) => _api.update(t, _tournament.id, payload),
      );
      if (!mounted) return;
      setState(() => _tournament = updated);
    } catch (error) {
      if (!mounted) return;
      _snack(
        error is TournamentApiException
            ? error.message
            : 'Could not save changes.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    _syncTabController();
    final labels = _tabLabels;
    return Scaffold(
      backgroundColor: const Color(0xFF101214),
      body: NestedScrollView(
        headerSliverBuilder: (context, inner) => [
          SliverAppBar(
            pinned: true,
            expandedHeight: 190,
            backgroundColor: AppColors.red,
            foregroundColor: Colors.white,
            leading: IconButton(
              tooltip: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            actions: [
              IconButton(
                tooltip: 'Tournament QR code',
                onPressed: _showQr,
                icon: const Icon(Icons.qr_code_2_rounded),
              ),
              IconButton(
                tooltip: 'Share tournament',
                onPressed: _share,
                icon: const Icon(Icons.ios_share_rounded),
              ),
              PopupMenuButton<String>(
                tooltip: 'Manage tournament',
                icon: const Icon(Icons.admin_panel_settings_outlined),
                onSelected: _handleManageAction,
                itemBuilder: (_) => _manageMenuItems()
                    .map(
                      (item) => PopupMenuItem<String>(
                        value: item.$1,
                        child: Text(item.$2),
                      ),
                    )
                    .toList(),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(background: _banner(scheme)),
          ),
          SliverToBoxAdapter(child: _identity(scheme)),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabStrip(
              TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white60,
                indicatorColor: AppColors.red,
                indicatorWeight: 2.4,
                indicatorSize: TabBarIndicatorSize.label,
                dividerColor: const Color(0xFF23262A),
                labelStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                tabs: [for (final label in labels) Tab(text: label)],
              ),
              height: 46,
            ),
          ),
        ],
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                controller: _tabController,
                children: [
                  _matchesTab(scheme),
                  _leaderboardTab(scheme),
                  _pointsTab(scheme),
                  _teamsTab(scheme),
                  _statsTab(scheme),
                  HighlightList(fixed: {'tournament': _tournament.id}),
                  _sponsorsTab(scheme),
                  _heroesTab(scheme),
                  _profileTab(scheme),
                  _announcementsTab(scheme),
                  if (_canManageMembers) _membersTab(scheme),
                  if (_canManageRegistrations) _registrationsTab(scheme),
                ],
              ),
      ),
    );
  }

  List<(String, String)> _manageMenuItems() {
    final role = _access['role']?.toString() ?? 'viewer';
    final items = <(String, String)>[];
    if (_token != null && !_accessKnown) return const [('share', 'Share Tournament')];
    if (_isOwner) {
      items.addAll([
        ('edit', 'Manage Tournament'),
        ('insights', 'Insights'),
        ('members', 'Manage Members'),
        ('registrations', 'Registration Requests'),
        ('announcements', 'Announcements'),
        ('members', 'Invite Officials'),
        ('edit', 'Tournament Settings'),
      ]);
      if (_tournament.isDraft) items.add(('publish', 'Publish Tournament'));
      if ((_tournament.isPublished || _tournament.isInProgress) &&
          !_tournament.registrationOpen) {
        items.add(('open_registration', 'Open Registration'));
      }
      if (_tournament.registrationOpen) {
        items.add(('close_registration', 'Close Registration'));
      }
    } else if (role == 'co_organizer' || role == 'scorer') {
      if (_canManageMembers) {
        items.addAll([
          ('members', 'Manage Members'),
          ('members', 'Invite Officials'),
        ]);
      }
      if (_canManageRegistrations) {
        items.add(('registrations', 'Registration Requests'));
      }
      if (_canManageAnnouncements || _canApproveAnnouncements || _canSubmitAnnouncements) {
        items.add(('announcements', 'Announcements'));
      }
      if (_canSubmitAnnouncements && !_canManageAnnouncements) {
        items.add(('new_announcement', 'Submit Announcement'));
      }
    } else if (_isCaptainRole) {
      items.addAll([
        ('register_team', 'Register Team'),
        ('manage_team', 'Manage My Team'),
        ('manage_team', 'Add Players'),
        ('my_registration', 'My Registration'),
        ('new_announcement', 'Submit Announcement'),
      ]);
    }
    if (_token != null && !items.any((item) => item.$1 == 'register_team')) {
      items.add(('register_team', 'Register Team'));
    }
    if (_token != null && !items.any((item) => item.$1 == 'my_registration')) {
      items.add(('my_registration', 'My Registration'));
    }
    items.add(('share', 'Share Tournament'));
    return items;
  }

  Future<void> _handleManageAction(String action) async {
    switch (action) {
      case 'edit':
        final updated = await Navigator.of(context).push<Tournament>(
          MaterialPageRoute(
            builder: (_) => TournamentFormScreen(existing: _tournament),
          ),
        );
        if (updated != null && mounted) {
          setState(() => _tournament = updated);
          _load();
        }
        break;
      case 'members':
        final token = _token;
        if (token == null) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TournamentMembersScreen(
              tournamentId: _tournament.id,
              tournamentName: _tournament.name,
              api: _api,
              token: token,
            ),
          ),
        );
        if (mounted) _refreshCollab();
        break;
      case 'insights':
        await _open(
          TournamentInsightsScreen(
            tournamentId: _tournament.id,
            tournamentName: _tournament.name,
          ),
        );
        break;
      case 'registrations':
        _switchToTab('Registrations');
        break;
      case 'announcements':
        _switchToTab('Announcements');
        break;
      case 'new_announcement':
        await _openAnnouncementComposer();
        break;
      case 'register_team':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PublicTournamentScreen(tournamentId: _tournament.id),
          ),
        );
        if (mounted) _load();
        break;
      case 'manage_team':
        await _open(const TeamsScreen());
        if (mounted) _load();
        break;
      case 'my_registration':
        await _showMyRegistrations();
        break;
      case 'publish':
        await _publishTournament();
        break;
      case 'open_registration':
        await _setRegistrationOpen(true);
        break;
      case 'close_registration':
        await _setRegistrationOpen(false);
        break;
      case 'share':
        await _share();
        break;
    }
  }

  void _switchToTab(String label) {
    final index = _tabLabels.indexOf(label);
    if (index < 0 || _tabController == null) return;
    _tabController!.animateTo(index);
  }

  Future<void> _publishTournament() async {
    final token = _token;
    if (token == null) return;
    setState(() => _collabBusy = true);
    try {
      final updated = await _authed(
        (t) => _api.publish(t, _tournament.id),
      );
      if (!mounted) return;
      setState(() {
        _tournament = updated;
        _collabBusy = false;
      });
      _snack('Tournament published');
      await _refreshCollab();
    } catch (error) {
      if (!mounted) return;
      setState(() => _collabBusy = false);
      _snack(error is TournamentApiException ? error.message : 'Could not publish the tournament.');
    }
  }

  Future<void> _setRegistrationOpen(bool open) async {
    final token = _token;
    if (token == null) return;
    setState(() => _collabBusy = true);
    try {
      final updated = await _authed(
        (t) => open
            ? _api.openRegistration(t, _tournament.id)
            : _api.closeRegistration(t, _tournament.id),
      );
      if (!mounted) return;
      setState(() {
        _tournament = updated;
        _collabBusy = false;
      });
      _snack(open ? 'Registration is open' : 'Registration closed');
      await _refreshCollab();
    } catch (error) {
      if (!mounted) return;
      setState(() => _collabBusy = false);
      _snack(error is TournamentApiException ? error.message : 'Could not update registration.');
    }
  }

  Future<void> _showMyRegistrations() => _open(
    RegistrationStatusScreen(tournamentId: _tournament.id, api: widget.api),
  );

  Widget _banner(ColorScheme scheme) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_tournament.bannerUrl.isNotEmpty)
          Image.network(
            _tournament.bannerUrl,
            fit: BoxFit.cover,
            cacheWidth: screenPixelWidth(context),
            errorBuilder: (_, _, _) => Container(color: AppColors.red),
          )
        else
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.red, AppColors.redDark, Color(0xFF2A0508)],
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                const Color(0xFF101214),
                const Color(0xFF101214).withValues(alpha: 0.4),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// "6,275 views · 12 followers", as far as there are any.
  String get _audience {
    String count(int n, String one) =>
        '${NumberFormat.decimalPattern('en_IN').format(n)} $one${n == 1 ? '' : 's'}';
    return [
      if (_summary case final summary?) ...[
        if (summary.viewCount > 0) count(summary.viewCount, 'view'),
        if (summary.followerCount > 0) count(summary.followerCount, 'follower'),
      ],
    ].join(' · ');
  }

  Widget _identity(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Row(
        children: [
          if (_tournament.logoUrl.isNotEmpty)
            Container(
              width: 52,
              height: 52,
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                image: DecorationImage(
                  image: NetworkImage(_tournament.logoUrl),
                  fit: BoxFit.cover,
                ),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tournament.name,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$_matchTotal match${_matchTotal == 1 ? '' : 'es'} · ${_tournament.category}',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  _tournament.dateRange,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (_audience case final text when text.isNotEmpty)
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!_canEdit)
            Column(
              children: [
                SizedBox(
                  height: 34,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      visualDensity: VisualDensity.compact,
                      foregroundColor: (_summary?.isFollowing ?? false)
                          ? AppColors.teal
                          : null,
                    ),
                    onPressed: _followBusy ? null : _toggleFollow,
                    child: Text(
                      (_summary?.isFollowing ?? false) ? 'Following' : 'Follow',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ),
                if (_summary?.canMessage ?? false) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 34,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _message,
                      child: const Text(
                        'Message',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ],
              ],
            )
          else
          Column(
            children: [
              SizedBox(
                height: 34,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => showGoLive(context),
                  child: const Text('Go live', style: TextStyle(fontSize: 11)),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 34,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _showHelp,
                  child: const Text(
                    'Need help?',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _contactSupport({required bool whatsApp}) async {
    final digits = kSupportPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return;
    final uri = whatsApp
        ? Uri.parse('https://wa.me/$digits')
        : Uri(scheme: 'tel', path: '+$digits');
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!opened && mounted) {
      _snack(whatsApp ? 'WhatsApp could not open.' : 'The phone app could not open.');
    }
  }

  void _showHelp() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tournament setup help',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Add rounds, groups and teams from the Points Table tab. '
                'Matches you score with this tournament name appear here '
                'automatically.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () {
                  Clipboard.setData(
                    const ClipboardData(text: 'support@acticossportsandevents.com'),
                  );
                  Navigator.pop(sheetContext);
                  _snack('Support email copied');
                },
                icon: const Icon(Icons.mail_outline_rounded),
                label: const Text('Copy support email'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- matches
  /// Matches in the schedule plus any others played under this tournament.
  int get _matchTotal {
    final games = _schedule.items.where((fixture) => !fixture.bye).toList();
    final ids = {for (final fixture in games) fixture.matchId};
    return games.length + _matches.where((m) => !ids.contains(m.id)).length;
  }

  List<Match> get _filteredMatches => _matches.where((m) {
    return switch (_matchFilter) {
      1 => m.status == MatchStatus.live,
      2 => m.status == MatchStatus.setup,
      3 => m.status == MatchStatus.completed,
      _ => true,
    };
  }).toList();

  Widget _matchesTab(ColorScheme scheme) {
    final scheduled = {for (final fixture in _schedule.items) fixture.matchId};
    final items = _filteredMatches
        .where((match) => !scheduled.contains(match.id))
        .toList();
    final fixtures = _schedule.items
        .where(
          (fixture) => switch (_matchFilter) {
            1 => fixture.live,
            2 => fixture.upcoming,
            3 => fixture.finished,
            _ => true,
          },
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _chipRow(scheme, const ['Filters', 'Live', 'Upcoming', 'Past']),
        if (_collabBusy) const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 14),
        if (fixtures.isNotEmpty)
          FixtureSections(
            fixtures: fixtures,
            stages: _schedule.stages,
            onTap: _openFixture,
            onDeleteStage: _canAddMatches && _matchFilter == 0
                ? _deleteStage
                : null,
          ),
        if (_schedule.items.isNotEmpty && _canAddMatches && _matchFilter == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OutlinedButton.icon(
              onPressed: _createSchedule,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add more matches'),
            ),
          ),
        if (items.isEmpty && fixtures.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 30),
            child: Column(
              children: [
                Icon(
                  Icons.calendar_month_outlined,
                  size: 42,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 14),
                Text(
                  _matches.isEmpty && _schedule.items.isEmpty
                      ? (_canAddMatches
                            ? 'No matches yet.'
                            : 'Matches will show up here once the organiser adds them.')
                      : 'No matches in this filter.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5),
                ),
                if (_canAddMatches) ...[
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _createSchedule,
                      child: const Text('Create schedule'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _open(const MatchSetupScreen()),
                    child: const Text('Start a match'),
                  ),
                ],
              ],
            ),
          )
        else
          for (final match in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _matchCard(scheme, match),
            ),
      ],
    );
  }

  Widget _matchCard(ColorScheme scheme, Match match) {
    final teamA = _teams[match.teamAId];
    final teamB = _teams[match.teamBId];
    final status = switch (match.status) {
      MatchStatus.live => ('LIVE', AppColors.red),
      MatchStatus.completed => ('RESULT', AppColors.green),
      MatchStatus.setup => ('UPCOMING', AppColors.grey),
      MatchStatus.abandoned => ('ABANDONED', AppColors.grey),
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(MatchCenterScreen(matchId: match.id)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      match.tournament,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Pill(text: status.$1, color: status.$2),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [
                  _dayLabel(match.createdAt),
                  '${match.overs} Ov',
                  if (match.venue.isNotEmpty) match.venue,
                ].join(' · '),
                maxLines: 2,
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              _teamLine(teamA),
              const SizedBox(height: 6),
              _teamLine(teamB),
              if (match.resultText.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  match.resultText,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _teamLine(Team? team) {
    return Row(
      children: [
        if (team != null) TeamBadge(team: team, size: 24),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            team?.name ?? 'Team',
            maxLines: 2,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ teams
  Widget _teamsTab(ColorScheme scheme) {
    if (_approvedTeams.isNotEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshCollab,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            Row(
              children: [
                Expanded(
                  child: SectionHeader(
                    title:
                        'Approved teams (${_approvedTeams.length})',
                  ),
                ),
                if (_canManageRegistrations)
                  TextButton(
                    onPressed: _addTeamManually,
                    child: const Text('Add manually'),
                  ),
                TextButton(onPressed: _share, child: const Text('Invite')),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              onChanged: (value) => setState(() => _teamQuery = value),
              decoration: InputDecoration(
                hintText: 'Quick search',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainer,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '${_shownTeams.length} Team${_shownTeams.length == 1 ? '' : 's'}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            for (final entry in _shownTeams)
              _approvedTeamCard(scheme, entry),
          ],
        ),
      );
    }

    final ids = <String>{};
    for (final match in _matches) {
      ids
        ..add(match.teamAId)
        ..add(match.teamBId);
    }
    final teams = ids.map((id) => _teams[id]).whereType<Team>().toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    if (teams.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 28),
        children: [
          Icon(
            Icons.groups_outlined,
            size: 44,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 16),
          Text(
            _canManageRegistrations
                ? 'Invite Captains to Add Teams'
                : 'No approved teams yet',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            _canManageRegistrations
                ? 'Save time! Share this link with captains, and they\'ll add their teams and players.'
                : 'Teams appear here after the organiser approves them.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (_canManageRegistrations) ...[
            const SizedBox(height: 18),
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: _share,
                child: const Text('SHARE WITH CAPTAINS'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 46,
              child: OutlinedButton.icon(
                onPressed: _addTeamManually,
                icon: const Icon(Icons.edit_note_rounded, size: 20),
                label: const Text('ADD MANUALLY'),
              ),
            ),
          ],
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Teams')),
            if (_canManageRegistrations)
              TextButton(
                onPressed: _addTeamManually,
                child: const Text('Add manually'),
              ),
            TextButton(onPressed: _share, child: const Text('Invite')),
          ],
        ),
        const SizedBox(height: 4),
        for (final team in teams)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  TeamBadge(team: team, size: 38),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      team.name,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${_matches.where((m) => m.teamAId == team.id || m.teamBId == team.id).length} matches',
                    style: TextStyle(
                      fontSize: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Approved teams matching the quick search, by team or player name.
  List<Map<String, dynamic>> get _shownTeams {
    final words = _teamQuery.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return _approvedTeams;
    return [
      for (final entry in _approvedTeams)
        if (words.every((word) {
          final team = entry['team'] is Map ? entry['team'] as Map : const {};
          final roster = (entry['roster'] as List?) ?? const [];
          final text = [
            team['name'] ?? '',
            team['shortName'] ?? '',
            for (final p in roster) p is Map ? (p['name'] ?? '') : '',
          ].join(' ').toLowerCase();
          return text.contains(word);
        }))
          entry,
    ];
  }

  Future<void> _addTeamManually() async {
    if (_token == null) {
      _snack('Log in to add a team.');
      return;
    }
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ManualTeamScreen(
          tournamentName: _tournament.name,
          onSubmit: ({
            required teamId,
            required name,
            required shortName,
            required players,
          }) async {
            try {
              await _authed(
                (t) => _api.addTeamManually(
                  t,
                  _tournament.id,
                  teamId: teamId,
                  name: name,
                  shortName: shortName,
                  players: players,
                ),
              );
              return null;
            } catch (error) {
              return error is TournamentApiException
                  ? error.message
                  : 'Could not add the team. Check the connection and try again.';
            }
          },
        ),
      ),
    );
    if (added != true || !mounted) return;
    _snack('Team added to ${_tournament.name}');
    await _refreshCollab();
  }

  Widget _approvedTeamCard(ColorScheme scheme, Map<String, dynamic> entry) {
    final teamMap = entry['team'] is Map
        ? Map<String, dynamic>.from(entry['team'] as Map)
        : <String, dynamic>{};
    final roster = (entry['roster'] as List?)
            ?.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList() ??
        const <Map<String, dynamic>>[];
    final name = teamMap['name']?.toString() ?? 'Team';
    final shortName = teamMap['shortName']?.toString() ?? '';
    final team = Team(
      id: teamMap['id']?.toString() ?? '',
      name: name,
      shortName: shortName,
      colorValue: (teamMap['color'] as num?)?.toInt() ?? 0xFF1B5E20,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TeamBadge(team: team, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (shortName.isNotEmpty)
                      Text(
                        shortName,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Pill(
                text: '${roster.length} PLAYERS',
                color: AppColors.teal,
              ),
            ],
          ),
          if (roster.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final player in roster)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${player['name'] ?? 'Player'}${(player['role']?.toString().isNotEmpty ?? false) ? ' · ${playerRoleLabel(player['role'])}' : ''}',
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ----------------------------------------------------------- points table
  Widget _pointsTab(ColorScheme scheme) {
    final standings = _table.isNotEmpty
        ? [
            for (final row in _table)
              (
                name: '${row['teamName'] ?? 'Team'}',
                played: '${row['played'] ?? 0}',
                won: '${row['won'] ?? 0}',
                lost: '${row['lost'] ?? 0}',
                points: '${row['points'] ?? 0}',
                nrr: '${row['nrrText'] ?? ''}',
              ),
          ]
        : [
            for (final row in _stats.standings)
              (
                name: row.teamName,
                played: '${row.played}',
                won: '${row.won}',
                lost: '${row.lost}',
                points: '${row.points}',
                nrr: row.nrrText,
              ),
          ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Points table')),
            if (_canEdit) TextButton.icon(
              onPressed: () async {
                await _open(TournamentGroupsScreen(tournament: _tournament));
                if (mounted) _load();
              },
              icon: const Icon(Icons.account_tree_outlined, size: 15),
              label: const Text('Rounds'),
            ),
          ],
        ),
        if (standings.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(
              children: [
                Icon(
                  Icons.table_chart_outlined,
                  size: 42,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Standings are not available or not applicable for this tournament.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5),
                ),
                if (_canEdit) ...[
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () =>
                          _open(TournamentGroupsScreen(tournament: _tournament)),
                      child: const Text('Create Points Table'),
                    ),
                  ),
                ],
              ],
            ),
          )
        else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    _cell('Team', flex: 4, header: true),
                    _cell('P', header: true),
                    _cell('W', header: true),
                    _cell('L', header: true),
                    _cell('Pts', header: true),
                    _cell('NRR', flex: 2, header: true),
                  ],
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < standings.length; i++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _table.isEmpty
                        ? null
                        : () => showPointsBreakdown(context, _table[i]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          _cell('${i + 1}. ${standings[i].name}', flex: 4),
                          _cell(standings[i].played),
                          _cell(standings[i].won),
                          _cell(standings[i].lost),
                          _cell(standings[i].points),
                          _cell(standings[i].nrr, flex: 2),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _table.isEmpty
                ? 'Points and NRR update after every completed match.'
                : 'Points and NRR update after every completed match. Tap a team to see where its points come from.',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
        ],
        if (_canManageRules) ...[
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _openPointsRules,
            icon: const Icon(Icons.tune_rounded, size: 18),
            label: const Text('Points and bonus rules'),
          ),
        ],
      ],
    );
  }

  Widget _cell(String text, {int flex = 1, bool header = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: flex,
      child: Text(
        text,
        maxLines: 2,
        textAlign: flex > 1 ? TextAlign.start : TextAlign.center,
        style: TextStyle(
          fontSize: header ? 9.5 : 11,
          fontWeight: header ? FontWeight.w600 : FontWeight.w700,
          color: header ? scheme.onSurfaceVariant : scheme.onSurface,
        ),
      ),
    );
  }

  Future<void> _openPointsRules() async {
    await _open(PointsRulesScreen(tournamentId: _tournament.id));
    if (mounted) _loadFixtures();
  }

  // ------------------------------------------------------------- leaderboard
  Widget _leaderboardTab(ColorScheme scheme) {
    final mode = _boardMode;
    final mvpRows = mode == 2
        ? _mvp.players.where((row) => row.total > 0).toList()
        : const <MvpPlayer>[];
    final rows = <({String name, String detail})>[
      if (mode == 1)
        ..._stats.topBowling
            .where((row) => row.ballsBowled > 0)
            .map(
              (row) => (
                name: row.name,
                detail: '${row.wickets} wkts · ${row.economyText} econ',
              ),
            )
      else if (mode == 2)
        ...mvpRows.map(
          (row) => (name: row.name, detail: '${row.totalText} pts'),
        )
      else
        ..._stats.topBatting
            .where((row) => row.innings > 0)
            .map(
              (row) => (
                name: row.name,
                detail: '${row.runs} runs · ${row.strikeRateText} SR',
              ),
            ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _toggle('Batting', mode == 0, () {
                setState(() => _boardMode = 0);
              }),
              const SizedBox(width: 8),
              _toggle('Bowling', mode == 1, () {
                setState(() => _boardMode = 1);
              }),
              const SizedBox(width: 8),
              _toggle('MVP', mode == 2, () {
                setState(() => _boardMode = 2);
              }),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(
              children: [
                Icon(
                  Icons.sports_cricket_outlined,
                  size: 40,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 12),
                Text(
                  switch (mode) {
                    1 => 'No records found for bowling leaderboard.',
                    2 => 'No MVP points yet. Score a match to build this list.',
                    _ => 'No records found for batting leaderboard.',
                  },
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.teal,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => setState(() => _boardMode = 0),
                    child: const Text('Reset filters'),
                  ),
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < rows.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: mode == 2 && i < mvpRows.length
                  ? () => showMvpBreakdownSheet(
                      context,
                      mvpRows[i],
                      subtitle: 'Tournament MVP',
                    )
                  : null,
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        rows[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      rows[i].detail,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (mode == 2) ...[
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _toggle(String label, bool selected, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.teal : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- stats
  Widget _statsTab(ColorScheme scheme) {
    final s = _stats;
    final tiles = <(String, String)>[
      ('Matches', '${s.matchesPlayed}'),
      ('Innings', '${s.innings}'),
      ('Runs', '${s.runs}'),
      ('Wickets', '${s.wickets}'),
      ('Balls', '${s.balls}'),
      ('Extras', '${s.extras}'),
      ('Fours', '${s.fours}'),
      ('Sixes', '${s.sixes}'),
      ('50s', '${s.fifties}'),
      ('100s', '${s.hundreds}'),
      ('Catches', '${s.catches}'),
      // Share of runs from fours and sixes, and balls per boundary.
      (
        'BDRY%',
        s.runs == 0 ? '0' : (100 * (4 * s.fours + 6 * s.sixes) / s.runs).toStringAsFixed(1),
      ),
      (
        'BDRY Freq.',
        s.fours + s.sixes == 0 ? '-' : (s.balls / (s.fours + s.sixes)).toStringAsFixed(1),
      ),
      ('Run rate', s.balls == 0 ? '0' : (s.runs * 6 / s.balls).toStringAsFixed(2)),
      ('Runs / match', s.matchesPlayed == 0 ? '0' : (s.runs / s.matchesPlayed).toStringAsFixed(1)),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        for (var i = 0; i < tiles.length; i += 3)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + 3; j++) ...[
                    if (j > i) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              j < tiles.length ? tiles[j].$2 : '',
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              j < tiles.length ? tiles[j].$1 : '',
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 9.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ------------------------------------------------------------------ heroes
  Widget _heroesTab(ColorScheme scheme) {
    final heroes = _tournament.heroes;
    final entries = <(String, String)>[
      ('Player of the tournament', '${heroes['player'] ?? ''}'),
      ('Best batter', '${heroes['batter'] ?? ''}'),
      ('Best bowler', '${heroes['bowler'] ?? ''}'),
    ].where((entry) => entry.$2.isNotEmpty).toList();

    if (entries.isEmpty) {
      final suggested = _mvp.heroes;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 28),
        children: [
          Icon(
            Icons.emoji_events_outlined,
            size: 44,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 16),
          Text(
            _canEdit
                ? 'Give recognition to the best players of your tournament. Set best player, batter, and bowler of the tournament after your final match here.'
                : 'The best player, batter and bowler appear here after the final match.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, height: 1.45),
          ),
          const SizedBox(height: 18),
          if (_canEdit && suggested != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.amber.withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 15,
                        color: AppColors.amber,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Suggested from MVP points',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _suggestionRow('Player', suggested.player),
                  _suggestionRow('Batter', suggested.batter),
                  _suggestionRow('Bowler', suggested.bowler),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _savePatch({
                  'heroes': {
                    'player': suggested.player,
                    'batter': suggested.batter,
                    'bowler': suggested.bowler,
                  },
                }),
                child: const Text('Use MVP winners'),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _pickHeroes,
              child: const Text('Pick manually'),
            ),
          ] else if (_canEdit)
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: _pickHeroes,
                child: const Text('Set tournament heroes'),
              ),
            ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        for (final entry in entries)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.emoji_events_rounded,
                  color: AppColors.amber,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.$1,
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        entry.$2,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (_canEdit)
          TextButton(onPressed: _pickHeroes, child: const Text('Change heroes')),
      ],
    );
  }

  Widget _suggestionRow(String label, String name) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickHeroes() async {
    final names = _stats.topBatting
        .where((row) => row.innings > 0)
        .map((row) => row.name)
        .toSet()
        .toList();
    if (names.isEmpty) {
      _snack('Score a match first so there are players to pick.');
      return;
    }
    var player = names.first;
    var batter = names.first;
    var bowler = names.first;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Tournament heroes'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _heroDropdown(
                  'Player of the tournament',
                  player,
                  names,
                  (value) => setDialogState(() => player = value),
                ),
                const SizedBox(height: 10),
                _heroDropdown(
                  'Best batter',
                  batter,
                  names,
                  (value) => setDialogState(() => batter = value),
                ),
                const SizedBox(height: 10),
                _heroDropdown(
                  'Best bowler',
                  bowler,
                  names,
                  (value) => setDialogState(() => bowler = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await _savePatch({
        'heroes': {'player': player, 'batter': batter, 'bowler': bowler},
      });
    }
  }

  Widget _heroDropdown(
    String label,
    String value,
    List<String> options,
    ValueChanged<String> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final name in options)
          DropdownMenuItem(value: name, child: Text(name)),
      ],
      onChanged: (next) {
        if (next != null) onChanged(next);
      },
    );
  }

  // ---------------------------------------------------------------- sponsors
  Widget _sponsorsTab(ColorScheme scheme) {
    final sponsors = _tournament.sponsors;
    if (sponsors.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 28),
        children: [
          Icon(
            Icons.campaign_outlined,
            size: 42,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 16),
          Text(
            _canEdit ? 'Add your sponsors' : 'No sponsors yet',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            _canEdit
                ? 'Promote local brands on your tournament page.'
                : 'Tournament sponsors appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          if (_canEdit) SizedBox(
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: _addSponsor,
              child: const Text('ADD SPONSOR'),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        for (final sponsor in sponsors)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.campaign_rounded, color: AppColors.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    sponsor is Map
                        ? '${sponsor['name'] ?? 'Sponsor'}'
                        : '$sponsor',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_canEdit)
          TextButton(onPressed: _addSponsor, child: const Text('Add sponsor')),
      ],
    );
  }

  Future<void> _addSponsor() async {
    final name = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => DisposeOnClose(
        notifiers: [name],
        child: AlertDialog(
        title: const Text('Add sponsor'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Sponsor name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
            child: const Text('Add'),
          ),
        ],
      ),
      ),
    );
    if (saved == true && mounted) {
      final list = [
        ..._tournament.sponsors,
        {'name': name.text.trim()},
      ];
      await _savePatch({'sponsors': list});
    }
  }

  // ----------------------------------------------------------------- profile
  Widget _profileTab(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (_canEdit) ...[
        const SectionHeader(title: 'Tournament setup help'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Help videos',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(onPressed: _showHelp, child: const Text('View')),
                ],
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              const SizedBox(height: 10),
              Text(
                'ActiScore support',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              if (kSupportPhone.trim().isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _contactSupport(whatsApp: false),
                        icon: const Icon(Icons.call_outlined, size: 15),
                        label: const Text('Call', style: TextStyle(fontSize: 11)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _contactSupport(whatsApp: true),
                        icon: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 15,
                        ),
                        label: const Text(
                          'WhatsApp',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                  ],
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                        const ClipboardData(text: 'support@acticossportsandevents.com'),
                      );
                      _snack('Support email copied');
                    },
                    icon: const Icon(Icons.mail_outline_rounded, size: 15),
                    label: const Text(
                      'Copy support email',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        ],
        if (_summary != null && _summary!.organiserName.trim().isNotEmpty) ...[
          const SectionHeader(title: 'Organiser'),
          _organiserCard(scheme, _summary!),
          const SizedBox(height: 18),
        ],
        GallerySection(
          tournamentId: _tournament.id,
          tournamentName: _tournament.name,
        ),
        // The server shares contact details with the organiser only, so
        // other people see this section only when it has something in it.
        if ([
          _tournament.organiserName,
          _tournament.organiserNumber,
          _tournament.organiserEmail,
        ].any((value) => value.trim().isNotEmpty)) ...[
          const SectionHeader(title: "Organiser's details"),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                _detailRow('Name', _tournament.organiserName),
                _detailRow('Number', _tournament.organiserNumber),
                _detailRow('Email', _tournament.organiserEmail, last: true),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        const SectionHeader(title: "Tournament's details"),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              _detailRow('Name', _tournament.name),
              _detailRow('Dates', _tournament.dateRange),
              _detailRow(
                _tournament.grounds.length > 1 ? 'Grounds' : 'Ground',
                _tournament.grounds.join('\n'),
              ),
              _detailRow('City', _tournament.city),
              _detailRow('Category', _tournament.category),
              _detailRow('Ball type', _tournament.ballType),
              _detailRow('Pitch type', _tournament.pitchType),
              _detailRow('Match type', _tournament.matchTypes.join(', ')),
              _detailRow('Tournament ID', _tournament.id, last: true),
            ],
          ),
        ),
        if (_canEdit) ...[
        const SizedBox(height: 18),
        const SectionHeader(title: 'Setup progress'),
        _progressTile(
          scheme,
          'Rounds',
          _tournament.rounds.isEmpty
              ? 'Not set'
              : _tournament.rounds.join(', '),
          done: _tournament.rounds.isNotEmpty,
        ),
        _progressTile(
          scheme,
          'Groups',
          _tournament.groups.isEmpty
              ? 'Not set'
              : '${_tournament.groups.length} group${_tournament.groups.length == 1 ? '' : 's'}',
          done: _tournament.groups.isNotEmpty,
        ),
        _progressTile(
          scheme,
          'Teams',
          '${_matches.expand((m) => [m.teamAId, m.teamBId]).toSet().length} in matches',
          done: _matches.isNotEmpty,
        ),
        _progressTile(
          scheme,
          'Matches',
          '${_matches.length} scheduled',
          done: _matches.isNotEmpty,
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () async {
            final updated = await Navigator.of(context).push<Tournament>(
              MaterialPageRoute(
                builder: (_) => TournamentFormScreen(existing: _tournament),
              ),
            );
            if (updated != null && mounted) {
              setState(() => _tournament = updated);
              _load();
            }
          },
          child: const Text('Edit tournament details'),
        ),
        ],
      ],
    );
  }

  /* ---------------------------------------------------- announcements tab */

  String _millisLabel(Object? value) {
    final millis = (value as num?)?.toInt();
    if (millis == null || millis <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${months[d.month - 1]} ${d.year}, $hh:$mm';
  }

  Widget _announcementsTab(ColorScheme scheme) {
    final canCreate = _canManageAnnouncements || _canSubmitAnnouncements;
    return RefreshIndicator(
      onRefresh: _refreshCollab,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Row(
            children: [
              const Expanded(child: SectionHeader(title: 'Announcements')),
              if (canCreate)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.red,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: _collabBusy ? null : _openAnnouncementComposer,
                  icon: const Icon(Icons.campaign_rounded, size: 16),
                  label: Text(
                    _canManageAnnouncements ? 'New' : 'Submit',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_announcements.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Column(
                children: [
                  Icon(
                    Icons.campaign_outlined,
                    size: 42,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    canCreate
                        ? 'No announcements yet. Share an update with teams and players.'
                        : 'No announcements have been published yet.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ],
              ),
            )
          else
            for (final announcement in _announcements)
              _announcementCard(scheme, announcement),
        ],
      ),
    );
  }

  Widget _announcementCard(ColorScheme scheme, Map<String, dynamic> a) {
    final status = a['status']?.toString() ?? 'published';
    final category = a['category']?.toString() ?? 'general';
    final createdBy = a['createdBy']?.toString() ?? '';
    final userId = AppScope.of(context).userId;
    final isMine = createdBy.isNotEmpty && createdBy == userId;
    final manager = _canManageAnnouncements || _canApproveAnnouncements;
    final canCreatorEdit =
        isMine &&
        _canSubmitAnnouncements &&
        const ['draft', 'pending_approval', 'rejected'].contains(status);
    final canEdit = _canManageAnnouncements || canCreatorEdit;
    final canDelete = _canManageAnnouncements || canCreatorEdit;
    final rejection = a['rejectionReason']?.toString() ?? '';
    final imageUrl = a['imageUrl']?.toString() ?? '';
    final attachment = a['attachmentUrl']?.toString() ?? '';
    final publishedAt = a['publishedAt'];
    final createdAt = a['createdAt'];
    final publishedMs = (publishedAt as num?)?.toInt();
    final scheduled =
        status == 'published' &&
        publishedMs != null &&
        publishedMs > DateTime.now().millisecondsSinceEpoch;
    final dateText = _millisLabel(publishedAt ?? createdAt);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: a['pinned'] == true
            ? Border.all(color: AppColors.teal.withValues(alpha: 0.6))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (a['pinned'] == true)
                const Padding(
                  padding: EdgeInsets.only(right: 6, top: 2),
                  child: Icon(Icons.push_pin_rounded, size: 15, color: AppColors.teal),
                ),
              Expanded(
                child: Text(
                  a['title']?.toString() ?? 'Announcement',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
              if (status != 'published' || scheduled || manager)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Pill(
                    text: scheduled
                        ? 'SCHEDULED'
                        : announcementStatusLabel(status).toUpperCase(),
                    color: scheduled
                        ? AppColors.amber
                        : status == 'published'
                        ? AppColors.green
                        : status == 'rejected'
                        ? AppColors.red
                        : status == 'pending_approval'
                        ? AppColors.teal
                        : AppColors.grey,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 3,
            children: [
              Pill(
                text: announcementCategoryLabel(category).toUpperCase(),
                color: AppColors.teal,
              ),
              Text(
                scheduled ? 'Scheduled for $dateText' : dateText,
                style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            a['message']?.toString() ?? '',
            style: const TextStyle(fontSize: 12.5, height: 1.45),
          ),
          if (imageUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                imageUrl,
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ],
          if (attachment.isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: attachment));
                _snack('Attachment link copied');
              },
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.attach_file_rounded, size: 14, color: AppColors.teal),
                  SizedBox(width: 3),
                  Text(
                    'Copy attachment link',
                    style: TextStyle(fontSize: 11, color: AppColors.teal),
                  ),
                ],
              ),
            ),
          ],
          if (status == 'rejected' && rejection.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Rejected: $rejection',
              style: const TextStyle(fontSize: 11.5, color: AppColors.red),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'By ${a['createdByName']?.toString().isNotEmpty == true ? a['createdByName'] : 'Tournament organiser'}',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
          if (canEdit || canDelete || manager) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (_canApproveAnnouncements && status == 'pending_approval') ...[
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: AppColors.green,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _collabBusy
                        ? null
                        : () => _runAnnouncementAction(
                            () => _authed(
                              (t) => _api.approveAnnouncement(
                                t,
                                _tournament.id,
                                a['id'].toString(),
                              ),
                            ),
                            success: 'Announcement approved',
                          ),
                    child: const Text('Approve', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: _collabBusy ? null : () => _rejectAnnouncement(a),
                    child: const Text('Reject', style: TextStyle(fontSize: 11)),
                  ),
                ],
                if (manager && const ['approved', 'draft'].contains(status))
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: AppColors.teal,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _collabBusy
                        ? null
                        : () => _runAnnouncementAction(
                            () => _authed(
                              (t) => _api.publishAnnouncement(
                                t,
                                _tournament.id,
                                a['id'].toString(),
                              ),
                            ),
                            success: 'Announcement published',
                          ),
                    child: const Text('Publish', style: TextStyle(fontSize: 11)),
                  ),
                if (canEdit)
                  TextButton(
                    onPressed: _collabBusy
                        ? null
                        : () => _openAnnouncementComposer(existing: a),
                    child: const Text('Edit', style: TextStyle(fontSize: 11.5)),
                  ),
                if (_canManageAnnouncements && status == 'published')
                  TextButton(
                    onPressed: _collabBusy
                        ? null
                        : () => _runAnnouncementAction(
                            () => _authed(
                              (t) => _api.updateAnnouncement(
                                t,
                                _tournament.id,
                                a['id'].toString(),
                                {'status': 'archived'},
                              ),
                            ),
                            success: 'Announcement archived',
                          ),
                    child: const Text('Archive', style: TextStyle(fontSize: 11.5)),
                  ),
                if (canDelete)
                  TextButton(
                    onPressed: _collabBusy ? null : () => _deleteAnnouncement(a),
                    child: const Text(
                      'Delete',
                      style: TextStyle(fontSize: 11.5, color: AppColors.red),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openAnnouncementComposer({Map<String, dynamic>? existing}) async {
    final token = _token;
    if (token == null) {
      _snack('Sign in to manage announcements.');
      return;
    }
    final saved = await showAnnouncementComposer(
      context,
      api: _api,
      token: token,
      tournamentId: _tournament.id,
      access: _access,
      existing: existing,
    );
    if (saved && mounted) {
      _snack(existing == null ? 'Announcement saved' : 'Announcement updated');
      await _refreshCollab();
    }
  }

  Future<void> _runAnnouncementAction(
    Future<dynamic> Function() action, {
    String? success,
  }) async {
    if (_token == null) return;
    setState(() => _collabBusy = true);
    try {
      await action();
      if (!mounted) return;
      setState(() => _collabBusy = false);
      if (success != null) _snack(success);
      await _refreshCollab();
    } catch (error) {
      if (!mounted) return;
      setState(() => _collabBusy = false);
      _snack(error is TournamentApiException ? error.message : 'Action failed.');
    }
  }

  Future<void> _rejectAnnouncement(Map<String, dynamic> announcement) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject announcement'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Reason (shared with the author)',
            hintText: 'Add the missing details…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    await _runAnnouncementAction(
      () => _authed(
        (t) => _api.rejectAnnouncement(
          t,
          _tournament.id,
          announcement['id'].toString(),
          reason.isEmpty ? 'Rejected by organiser' : reason,
        ),
      ),
      success: 'Announcement rejected',
    );
  }

  Future<void> _deleteAnnouncement(Map<String, dynamic> announcement) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete announcement?'),
        content: Text(announcement['title']?.toString() ?? 'This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _runAnnouncementAction(
      () => _authed(
        (t) => _api.deleteAnnouncement(
          t,
          _tournament.id,
          announcement['id'].toString(),
        ),
      ),
      success: 'Announcement deleted',
    );
  }

  /* ---------------------------------------------------------- members tab */

  Widget _membersTab(ColorScheme scheme) {
    final token = _token;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'Members & officials')),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.red,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: token == null
                  ? null
                  : () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TournamentMembersScreen(
                            tournamentId: _tournament.id,
                            tournamentName: _tournament.name,
                            api: _api,
                            token: token,
                          ),
                        ),
                      );
                      if (mounted) _refreshCollab();
                    },
              icon: const Icon(Icons.manage_accounts_rounded, size: 16),
              label: const Text('Manage members', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_members.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 30),
            child: Text(
              'No members loaded yet. Open member management to invite co-organisers, scorers and captains.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          )
        else
          for (final member in _members)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      member['name']?.toString().isNotEmpty == true
                          ? member['name'].toString()
                          : member['username']?.toString() ?? 'Member',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Pill(
                    text: roleLabel(member['role']?.toString() ?? 'viewer').toUpperCase(),
                    color: AppColors.teal,
                  ),
                ],
              ),
            ),
        if (_invitations.isNotEmpty) ...[
          const SizedBox(height: 10),
          const SectionHeader(title: 'Pending invitations'),
          for (final invite in _invitations)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${invite['invitedUserName']?.toString().isNotEmpty == true ? invite['invitedUserName'] : invite['phoneMasked'] ?? 'Invited user'} · ${roleLabel(invite['role']?.toString() ?? '')}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Pill(
                    text: (invite['status']?.toString() ?? 'pending').toUpperCase(),
                    color: invite['status'] == 'pending' ? AppColors.teal : AppColors.grey,
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  /* ----------------------------------------------------- registrations tab */

  Widget _registrationsTab(ColorScheme scheme) {
    return RefreshIndicator(
      onRefresh: _refreshCollab,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _tournament.name,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Pill(
                      text: _tournament.state.toUpperCase(),
                      color: _tournament.isDraft ? AppColors.grey : AppColors.green,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${_tournament.registrationOpen ? 'Registration is open · ${_tournament.approvedCount} approved' : 'Registration is ${_tournament.registrationState}'}'
                  '${_tournament.registrationClosesAt == null ? '' : '\nLast date: ${formatLastDate(_tournament.registrationClosesAt!)}'}',
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_tournament.isDraft)
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.red,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _collabBusy ? null : _publishTournament,
                        child: const Text('Publish tournament', style: TextStyle(fontSize: 11.5)),
                      ),
                    if ((_tournament.isPublished || _tournament.isInProgress) &&
                        !_tournament.registrationOpen)
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.teal,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _collabBusy
                            ? null
                            : () => _setRegistrationOpen(true),
                        child: const Text('Open registration', style: TextStyle(fontSize: 11.5)),
                      ),
                    if (_tournament.registrationOpen)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _collabBusy
                            ? null
                            : () => _setRegistrationOpen(false),
                        child: const Text('Close registration', style: TextStyle(fontSize: 11.5)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const SectionHeader(title: 'Registration requests'),
          const SizedBox(height: 6),
          if (_registrations.isEmpty && !_registrationsLoaded)
            const Padding(
              padding: EdgeInsets.only(top: 30),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_registrations.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 30),
              child: Text(
                'No team registrations yet. Share the tournament link so captains can register.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
            )
          else
            for (final reg in _registrations) _registrationCard(scheme, reg),
        ],
      ),
    );
  }

  Widget _registrationCard(ColorScheme scheme, Map<String, dynamic> reg) {
    final status = reg['status']?.toString() ?? 'submitted';
    final roster = (reg['roster'] as List?) ?? const [];
    final team = reg['team'] is Map
        ? Map<String, dynamic>.from(reg['team'] as Map)
        : <String, dynamic>{};
    final teamName =
        team['name']?.toString() ?? reg['team_name']?.toString() ?? 'Team';
    final note = reg['note']?.toString() ?? '';
    final busy = _reviewing.contains(reg['id'].toString());
    final pending = pendingPlayers(reg);
    final waiting = status == 'waitlisted' && pending.isNotEmpty;
    // A team is reviewed only after every player has registered.
    final canApprove =
        const ['submitted', 'waitlisted'].contains(status) && pending.isEmpty;
    final waitlistNote = switch (status == 'waitlisted' ? reg['waitReason'] : null) {
      'players' =>
        '${roster.length - pending.length} of ${roster.length} players registered. The entry comes to you once everyone has joined.',
      'full' => 'All players registered. Waiting for a free slot.',
      _ => status == 'rejected' && reg['waitReason'] == 'deadline'
          ? 'Closed on the last date because some players had not registered.'
          : '',
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  teamName,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
              Pill(
                text: waiting ? 'WAITING FOR PLAYERS' : status.toUpperCase(),
                color: status == 'approved'
                    ? AppColors.green
                    : status == 'rejected'
                    ? AppColors.red
                    : AppColors.teal,
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${roster.length} player${roster.length == 1 ? '' : 's'}',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          if (roster.isNotEmpty)
            Text(
              roster
                  .map((p) => p is Map ? (p['name']?.toString() ?? 'Player') : 'Player')
                  .join(', '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, height: 1.35),
            ),
          if (waitlistNote.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              waitlistNote,
              style: const TextStyle(fontSize: 11.5, color: AppColors.amber),
            ),
          ],
          if (note.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'Note: $note',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
          if (canApprove || waiting || status == 'approved' || status == 'submitted') ...[
            const SizedBox(height: 10),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (canApprove)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: AppColors.green,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: busy
                        ? null
                        : () => _reviewRegistration(reg, status: 'approved'),
                    child: const Text('Approve', style: TextStyle(fontSize: 11)),
                  ),
                if (status == 'submitted')
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: busy
                        ? null
                        : () => _reviewRegistration(reg, status: 'waitlisted'),
                    child: const Text('Waitlist', style: TextStyle(fontSize: 11)),
                  ),
                if (const ['submitted', 'waitlisted', 'approved'].contains(status))
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: busy
                        ? null
                        : () => status == 'approved'
                            ? _removeTeam(reg, teamName)
                            : _rejectRegistration(reg),
                    child: Text(
                      status == 'approved' ? 'Remove team' : 'Reject',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _reviewRegistration(
    Map<String, dynamic> reg, {
    String? status,
    String? feeStatus,
    String? note,
    String? doneMessage,
  }) async {
    final id = reg['id'].toString();
    if (_token == null || !_reviewing.add(id)) return;
    setState(() {});
    try {
      final updated = await _authed(
        (t) => _api.reviewRegistration(
          t,
          _tournament.id,
          id,
          status: status,
          feeStatus: feeStatus,
          note: note,
        ),
      );
      if (!mounted) return;
      setState(() {
        _reviewing.remove(id);
        _reviewsDone += 1;
        // Show the new status now; the rest refreshes behind it.
        _registrations = [
          for (final row in _registrations)
            row['id'] == reg['id'] ? {...row, ...updated} : row,
        ];
      });
      final label = doneMessage ?? (status == null
          ? 'Registration updated'
          : 'Registration ${status == 'waitlisted' ? 'waitlisted' : status}');
      _snack(label);
    } catch (error) {
      if (!mounted) return;
      setState(() => _reviewing.remove(id));
      _snack(error is TournamentApiException ? error.message : 'Could not update registration.');
    }
    // One refresh after the last team, not one for every team.
    if (_reviewing.isNotEmpty) return;
    await _refreshCollab();
    try {
      final refreshed = await _authed((t) => _api.get(t, _tournament.id));
      if (mounted) setState(() => _tournament = refreshed);
    } catch (_) {}
  }

  /// An approved team leaves the tournament only after the organiser says so.
  Future<void> _removeTeam(Map<String, dynamic> reg, String teamName) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove $teamName?'),
        content: const Text(
          'The team leaves the teams of this tournament. '
          'Matches it has already played stay in the records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (remove != true || !mounted) return;
    await _reviewRegistration(
      reg,
      status: 'rejected',
      note: 'Removed by the organiser',
      doneMessage: '$teamName removed',
    );
  }

  Future<void> _rejectRegistration(Map<String, dynamic> reg) async {
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject registration'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Note for the team (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (note == null || !mounted) return;
    await _reviewRegistration(
      reg,
      status: 'rejected',
      note: note.isEmpty ? null : note,
    );
  }

  Widget _progressTile(
    ColorScheme scheme,
    String label,
    String value, {
    required bool done,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 16,
            color: done ? AppColors.green : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _organiserCard(ColorScheme scheme, TournamentSummary summary) {
    final name = summary.organiserName.trim();
    final hasPage = summary.organiserId.isNotEmpty;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
      onTap: hasPage ? () => _openOrganiser(summary) : null,
      child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          _tournament.logoUrl.isNotEmpty
              ? CircleAvatar(
                  radius: 30,
                  backgroundImage: NetworkImage(_tournament.logoUrl),
                )
              : CircleAvatar(
                  radius: 30,
                  backgroundColor: AppColors.teal.withValues(alpha: 0.2),
                  child: Text(
                    name.isEmpty ? '?' : name[0].toUpperCase(),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                if (summary.organiserCity.isNotEmpty)
                  Text(
                    summary.organiserCity,
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                const SizedBox(height: 6),
                Text(
                  'Tournaments organised: ${summary.tournamentsOrganised}',
                  style: const TextStyle(fontSize: 12),
                ),
                if (summary.organiserReviews > 0) ...[
                  const SizedBox(height: 4),
                  RatingLine(
                    rating: summary.organiserRating,
                    count: summary.organiserReviews,
                  ),
                ],
              ],
            ),
          ),
          if (hasPage)
            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
      ),
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool last = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 90,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  value.isEmpty ? 'Not set' : value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!last) Divider(height: 1, color: scheme.outlineVariant),
      ],
    );
  }

  Widget _chipRow(ColorScheme scheme, List<String> labels) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.tune_rounded, size: 14),
                const SizedBox(width: 4),
                Text('Filters', style: TextStyle(fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          for (var i = 1; i < labels.length; i++) ...[
            GestureDetector(
              // Tapping the active filter again shows everything.
              onTap: () =>
                  setState(() => _matchFilter = _matchFilter == i ? 0 : i),
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: _matchFilter == i
                      ? AppColors.teal
                      : scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _matchFilter == i
                        ? Colors.white
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _dayLabel(DateTime? date) {
    if (date == null) return '';
    final local = date.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${local.day.toString().padLeft(2, '0')}-${months[local.month - 1]}-${local.year % 100}';
  }
}

class _TabStrip extends SliverPersistentHeaderDelegate {
  _TabStrip(this.tabBar, {required this.height});

  final TabBar tabBar;
  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return Material(color: const Color(0xFF101214), child: tabBar);
  }

  @override
  bool shouldRebuild(covariant _TabStrip oldDelegate) =>
      oldDelegate.height != height || oldDelegate.tabBar != tabBar;
}
