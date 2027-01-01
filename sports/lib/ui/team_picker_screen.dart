import 'dart:async';

import 'package:flutter/material.dart';

import '../data/fixture.dart';
import '../data/models.dart';
import '../data/team_access.dart';
import '../data/tournament_api.dart';
import '../state/app_state.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'team_form.dart';
import 'theme.dart';

enum _Tab {
  tournament('Tournament Teams'),
  mine('Your Teams'),
  opponents('Opponents'),
  add('Add');

  const _Tab(this.label);
  final String label;
}

/// Team A or team B of a match: one of the tournament, of one's own, of the
/// others, or a new one. Answers the team.
class TeamPickerScreen extends StatefulWidget {
  const TeamPickerScreen({
    super.key,
    required this.draft,
    required this.slot,
    this.tournaments,
  });

  final StartMatchDraft draft;
  final TeamSlot slot;
  final TournamentApi? tournaments;

  @override
  State<TeamPickerScreen> createState() => _TeamPickerScreenState();
}

class _TeamPickerScreenState extends State<TeamPickerScreen>
    with SingleTickerProviderStateMixin {
  late final _api = widget.tournaments ?? TournamentApi();
  late final Tournament? _cup = widget.draft.tournament;
  late final bool _first = widget.slot == TeamSlot.a;

  /// The other side more often is not one's own team.
  late final List<_Tab> _tabs = _cup != null
      ? _Tab.values
      : _first
      ? const [_Tab.mine, _Tab.opponents, _Tab.add]
      : const [_Tab.opponents, _Tab.mine, _Tab.add];
  late final _tab = TabController(length: _tabs.length, vsync: this)
    ..addListener(_moved);
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  List<Team> _teams = const [];
  Map<String, Player> _players = const {};

  /// The teams of the tournament; null while they could not be read.
  Set<String>? _inCup = const {};
  bool _loading = true;
  bool _saving = false;
  bool _started = false;
  String? _chosen;

  String? get _otherId =>
      (_first ? widget.draft.teamB : widget.draft.teamA)?.id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _chosen = (_first ? widget.draft.teamA : widget.draft.teamB)?.id;
    unawaited(_load());
  }

  @override
  void dispose() {
    _tab.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _moved() {
    if (!_tab.indexIsChanging) setState(() {});
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    if (TeamAccess.roles.value == null) await TeamAccess.refresh(repo.client);
    var teams = await repo.getTeams();
    Set<String>? inCup = const {};
    if (_cup != null) {
      inCup = await _teamsOf(_cup.id);
      // A team that entered a moment ago is not on this phone yet.
      if (inCup != null &&
          !{for (final team in teams) team.id}.containsAll(inCup)) {
        await repo.refresh();
        teams = await repo.getTeams();
      }
    }
    final players = await repo.getPlayers();
    if (!mounted) return;
    setState(() {
      _teams = teams;
      _players = {for (final player in players) player.id: player};
      _inCup = inCup;
      _loading = false;
    });
  }

  /// Entered teams, and the ones that have a match in the schedule.
  Future<Set<String>?> _teamsOf(String id) async {
    try {
      final (entries, fixtures) = await (
        _api.approvedTeams(id),
        _api.fixtures(id),
      ).wait;
      return {
        for (final entry in entries) ?FixtureTeam.fromJson(entry['team'])?.id,
        for (final fixture in fixtures.items) ...[
          ?fixture.teamA?.id,
          ?fixture.teamB?.id,
        ],
      };
    } catch (_) {
      return null;
    }
  }

  void _again() {
    setState(() => _loading = true);
    unawaited(_load());
  }

  List<Team> _shown(_Tab tab) {
    final words = _search.text.trim().toLowerCase();
    return [
      for (final team in _teams)
        if (team.id != _otherId &&
            switch (tab) {
              _Tab.tournament => _inCup?.contains(team.id) ?? false,
              _Tab.mine => TeamAccess.isMember(team.id),
              _ => !TeamAccess.isMember(team.id),
            } &&
            (team.name.toLowerCase().contains(words) ||
                team.shortName.toLowerCase().contains(words)))
          team,
    ];
  }

  Future<void> _done(Team team) async {
    await widget.draft.refreshSquad(AppScope.of(context).repository, team);
    if (mounted) Navigator.of(context).pop(team);
  }

  void _toSearch() {
    if (_tabs[_tab.index] == _Tab.add) _tab.animateTo(0);
    _searchFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final onList = _tabs[_tab.index] != _Tab.add;
    final team = _teams.where((team) => team.id == _chosen).firstOrNull;
    return FlowTheme(
      child: PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: FlowAppBar(
            title: _first ? 'Select team A' : 'Select team B',
            actions: [
              FlowCircleButton(
                icon: Icons.search_rounded,
                tooltip: 'Search teams',
                onTap: _toSearch,
              ),
            ],
          ),
          body: Column(
            children: [
              TabBar(
                controller: _tab,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                labelPadding: const EdgeInsets.symmetric(horizontal: 12),
                indicatorColor: flowTeal,
                indicatorSize: TabBarIndicatorSize.label,
                dividerColor: flowLine,
                labelColor: flowTeal,
                unselectedLabelColor: flowMuted,
                labelStyle: const TextStyle(
                  fontFamily: AppFonts.body,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontFamily: AppFonts.body,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                tabs: [
                  for (final tab in _tabs) Tab(height: 42, text: tab.label),
                ],
              ),
              if (onList)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: FlowSearchField(
                    controller: _search,
                    focusNode: _searchFocus,
                    hint: 'Search your teams',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    TabBarView(
                      controller: _tab,
                      children: [
                        for (final tab in _tabs)
                          tab == _Tab.add
                              ? NewTeamForm(
                                  tournaments: _api,
                                  // Somebody who may not enter teams there
                                  // still can play with a new one.
                                  tournament: _cup?.canAddTeams ?? false
                                      ? _cup
                                      : null,
                                  onBusy: (busy) =>
                                      setState(() => _saving = busy),
                                  onDone: _done,
                                )
                              : _list(tab),
                      ],
                    ),
                    if (onList && team != null && team.id != _otherId)
                      FlowFloatingButton(
                        label: 'Done',
                        onPressed: () => _done(team),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(_Tab tab) {
    final teams = _shown(tab);
    final failed = tab == _Tab.tournament && _inCup == null;
    return ListView(
      key: PageStorageKey(tab.label),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, FlowFloatingButton.room),
      children: [
        if (_loading)
          const FlowWaitingCards(count: 5)
        else ...[
          for (final team in teams)
            FlowLogoCard(
              key: Key('team-${team.id}'),
              picture: FlowTeamPicture(team),
              title: team.name,
              lines: [
                team.city,
                if (_players[team.captainId] case final captain?)
                  'Captain: ${captain.name}',
              ],
              trailing: _MembersPill(onTap: () => _showMembers(team)),
              selected: _chosen == team.id,
              onTap: () => setState(() => _chosen = team.id),
            ),
          if (teams.isEmpty) ...[
            const SizedBox(height: 26),
            FlowSmallPrint(
              failed
                  ? 'The teams of this tournament could not be loaded. Check the connection.'
                  : _search.text.trim().isNotEmpty
                  ? 'No team has this name.'
                  : switch (tab) {
                      _Tab.tournament =>
                        'No team has entered this tournament yet. Choose one of your teams, or add a new one.',
                      _Tab.mine =>
                        'You are in no team yet. Create one with Add.',
                      _ => 'There are no other teams yet.',
                    },
              align: TextAlign.center,
            ),
            if (failed)
              TextButton(onPressed: _again, child: const Text('Try again')),
          ],
        ],
      ],
    );
  }

  Future<void> _showMembers(Team team) async {
    final players = [
      for (final player in _players.values)
        if (player.teamId == team.id) player,
    ];
    await showFlowSheet<void>(
      context,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FlowSheetTitle('${team.name} (${players.length})'),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  for (final player in players)
                    FlowPlayerRow(
                      id: player.id,
                      name: player.name,
                      note: player.role.label,
                      badges: [if (player.id == team.captainId) 'C'],
                      trailing: const SizedBox.shrink(),
                    ),
                  if (players.isEmpty)
                    const FlowSmallPrint(
                      'No players added yet.',
                      align: TextAlign.center,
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

class _MembersPill extends StatelessWidget {
  const _MembersPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: flowSurfaceHigh,
    shape: const StadiumBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          'Members',
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );
}
