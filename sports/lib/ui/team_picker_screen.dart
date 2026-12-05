import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'widgets.dart';
import 'add_players_screen.dart';
import 'city_picker_screen.dart';
import 'start_match_shared.dart';

const _uuid = Uuid();

class TeamPickerScreen extends StatefulWidget {
  const TeamPickerScreen({super.key, required this.draft, required this.slot});

  final StartMatchDraft draft;
  final TeamSlot slot;

  @override
  State<TeamPickerScreen> createState() => _TeamPickerScreenState();
}

class _TeamPickerScreenState extends State<TeamPickerScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _addName = TextEditingController();

  List<Team> _teams = [];
  Map<String, int> _counts = {};
  bool _loading = true;
  bool _started = false;
  bool _saving = false;
  bool _grid = false;
  int _tab = 0;
  String _query = '';

  String? _addCity;
  bool _addSelf = false;
  int _colorIndex = 0;

  static const _palette = [
    0xFF2563EB,
    0xFF7C3AED,
    0xFFDB2777,
    0xFFDC2626,
    0xFFEA580C,
    0xFF0D9488,
    0xFF65A30D,
    0xFF475569,
  ];

  String get _slotLabel => widget.slot == TeamSlot.a ? 'team A' : 'team B';
  String get _slotTitle =>
      widget.slot == TeamSlot.a ? 'Select team A' : 'Select team B';

  String? get _otherTeamId => widget.slot == TeamSlot.a
      ? widget.draft.teamB?.id
      : widget.draft.teamA?.id;

  String? get _selectedTeamId => widget.slot == TeamSlot.a
      ? widget.draft.teamA?.id
      : widget.draft.teamB?.id;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() => _query = _search.text));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _addName.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final teams = await repo.getTeams();
    final players = await repo.getPlayers();
    final counts = <String, int>{};
    for (final player in players) {
      final teamId = player.teamId;
      if (teamId != null) counts[teamId] = (counts[teamId] ?? 0) + 1;
    }
    if (!mounted) return;
    setState(() {
      _teams = teams;
      _counts = counts;
      _loading = false;
    });
  }

  List<Team> _visibleTeams() {
    final query = _query.trim().toLowerCase();
    return _teams
        .where((team) => team.id != _otherTeamId)
        .where(
          (team) =>
              query.isEmpty ||
              team.name.toLowerCase().contains(query) ||
              team.shortName.toLowerCase().contains(query),
        )
        .toList();
  }

  Future<void> _selectTeam(Team team) async {
    final repo = AppScope.of(context).repository;
    await widget.draft.refreshSquad(repo, team);
    widget.draft.teamCities.putIfAbsent(team.id, () => widget.draft.city);
    if (!mounted) return;
    Navigator.of(context).pop(team);
  }

  Future<void> _pickAddCity() async {
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => CityPickerScreen(selected: _addCity)),
    );
    if (city != null && mounted) setState(() => _addCity = city);
  }

  void _cycleColor() {
    setState(() => _colorIndex = (_colorIndex + 1) % _palette.length);
  }

  Future<void> _addTeam() async {
    final name = _addName.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);

    final repo = AppScope.of(context).repository;
    final userName = AppScope.of(context).userName.trim();
    final team = Team(
      id: _uuid.v4(),
      name: name,
      shortName: flowShortName(name),
      colorValue: _palette[_colorIndex],
      createdAt: DateTime.now(),
    );

    try {
      await repo.upsertTeam(team);
      if (_addSelf) {
        await repo.upsertPlayer(
          Player(
            id: _uuid.v4(),
            name: userName.isEmpty ? 'You' : userName,
            role: PlayerRole.allRounder,
            teamId: team.id,
            createdAt: DateTime.now(),
          ),
        );
      }
      widget.draft.teamCities[team.id] = _addCity ?? widget.draft.city;
      await widget.draft.refreshSquad(repo, team, selectAll: true);
      if (!mounted) return;
      setState(() => _saving = false);

      final addPlayers = await _askAddPlayers(team);
      if (!mounted) return;
      if (addPlayers == true) {
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => AddPlayersScreen(team: team)));
        if (!mounted) return;
        await widget.draft.refreshSquad(repo, team, selectAll: true);
      }
      if (mounted) Navigator.of(context).pop(team);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<bool?> _askAddPlayers(Team team) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: flowSurface,
      builder: (sheetContext) => FlowTheme(
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  team.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Add players now?',
                  style: TextStyle(fontSize: 12.5, color: flowMuted),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        child: const Text('No'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(true),
                        child: const Text('Yes'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openSearch() {
    if (_tab == 2) setState(() => _tab = 0);
    _searchFocus.requestFocus();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleTeams();

    return FlowTheme(
      child: Scaffold(
        appBar: FlowAppBar(
          title: _slotTitle,
          actions: [
            FlowCircleButton(
              icon: _grid ? Icons.view_list_rounded : Icons.grid_view_rounded,
              tooltip: _grid ? 'List view' : 'Grid view',
              onTap: () => setState(() => _grid = !_grid),
            ),
            const SizedBox(width: 8),
            FlowCircleButton(
              icon: Icons.search_rounded,
              tooltip: 'Search',
              onTap: _openSearch,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Row(
                children: [
                  _TabLabel(
                    label: 'Your Teams',
                    selected: _tab == 0,
                    onTap: () => setState(() => _tab = 0),
                  ),
                  const SizedBox(width: 22),
                  _TabLabel(
                    label: 'Opponents',
                    selected: _tab == 1,
                    onTap: () => setState(() => _tab = 1),
                  ),
                  const SizedBox(width: 22),
                  _TabLabel(
                    label: 'Add',
                    selected: _tab == 2,
                    onTap: () => setState(() => _tab = 2),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (_tab != 2)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: TextField(
                  controller: _search,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search your teams',
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: flowMuted,
                    ),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: flowMuted,
                            ),
                          ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            Expanded(
              child: _tab == 2 ? _buildAddForm() : _buildTeamList(visible),
            ),
          ],
        ),
        bottomNavigationBar: _tab == 2
            ? FlowBottomCta(
                label: 'Add team',
                loading: _saving,
                onPressed: _addName.text.trim().isEmpty ? null : _addTeam,
              )
            : null,
      ),
    );
  }

  Widget _buildTeamList(List<Team> visible) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2, color: flowTeal),
        ),
      );
    }
    if (visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.groups_2_outlined, size: 38, color: flowMuted),
              const SizedBox(height: 12),
              Text(
                _query.isEmpty
                    ? 'No $_slotLabel yet'
                    : 'No team matches "$_query"',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Create a team and add its players to start scoring.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: flowMuted),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => setState(() => _tab = 2),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add team'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: _grid
              ? GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.25,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, index) => _TeamGridTile(
                    team: visible[index],
                    count: _counts[visible[index].id] ?? 0,
                    selected: visible[index].id == _selectedTeamId,
                    onTap: () => _selectTeam(visible[index]),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 9),
                  itemBuilder: (context, index) {
                    final team = visible[index];
                    return _TeamRowTile(
                      team: team,
                      count: _counts[team.id] ?? 0,
                      city:
                          widget.draft.teamCities[team.id] ?? widget.draft.city,
                      captain: widget.draft.playerName(
                        widget.draft.captains[team.id],
                      ),
                      selected: team.id == _selectedTeamId,
                      onTap: () => _selectTeam(team),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10, top: 2),
          child: Text(
            '${visible.length} of ${_teams.length} teams',
            style: const TextStyle(fontSize: 11.5, color: flowMuted),
          ),
        ),
      ],
    );
  }

  Widget _buildAddForm() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      children: [
        const SizedBox(height: 6),
        Center(
          child: GestureDetector(
            onTap: _cycleColor,
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 98,
                  height: 98,
                  decoration: BoxDecoration(
                    color: flowSurface,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Color(_palette[_colorIndex]),
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    Icons.sports_cricket_rounded,
                    size: 42,
                    color: Color(_palette[_colorIndex]),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Add team logo',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: flowTeal,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Tap the badge to change colour',
                  style: TextStyle(fontSize: 10.5, color: flowMuted),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        TextField(
          controller: _addName,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 14),
          decoration: const InputDecoration(hintText: 'Enter team name'),
        ),
        const SizedBox(height: 10),
        InkWell(
          onTap: _pickAddCity,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: BoxDecoration(
              color: flowSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: flowLine),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _addCity ?? 'City / town',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: _addCity == null ? flowMuted : flowText,
                    ),
                  ),
                ),
                const Text(
                  'Select',
                  style: TextStyle(fontSize: 11.5, color: flowMuted),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: flowMuted,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: () => setState(() => _addSelf = !_addSelf),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Checkbox(
                  value: _addSelf,
                  onChanged: (value) =>
                      setState(() => _addSelf = value ?? false),
                ),
                const Expanded(
                  child: Text(
                    'Add yourself to this team',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const FlowNotice(
          text:
              'You can add the rest of the squad after creating the team. '
              'Every team needs at least two players to start a match.',
        ),
      ],
    );
  }
}

class _TabLabel extends StatelessWidget {
  const _TabLabel({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? flowText : flowMuted,
              ),
            ),
            const SizedBox(height: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: 2.2,
              width: selected ? 34 : 0,
              decoration: BoxDecoration(
                color: flowTeal,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 1),
          ],
        ),
      ),
    );
  }
}

class _TeamRowTile extends StatelessWidget {
  const _TeamRowTile({
    required this.team,
    required this.count,
    required this.city,
    required this.captain,
    required this.selected,
    required this.onTap,
  });

  final Team team;
  final int count;
  final String city;
  final String? captain;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: flowSurface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 9, 10, 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? flowTeal : flowLine,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Row(
            children: [
              TeamBadge(team: team, size: 50),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      team.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      captain == null
                          ? '$city · $count members'
                          : '$city · Captain: $captain',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: flowMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: flowSurfaceHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  selected ? 'SELECTED' : 'Members',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: selected ? flowTeal : flowText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeamGridTile extends StatelessWidget {
  const _TeamGridTile({
    required this.team,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final Team team;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: flowSurface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? flowTeal : flowLine,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TeamBadge(team: team, size: 46),
              const Spacer(),
              Text(
                team.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$count members',
                style: const TextStyle(fontSize: 10.5, color: flowMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
