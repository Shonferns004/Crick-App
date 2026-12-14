import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'add_players_screen.dart';
import 'city_picker_screen.dart';
import 'start_match_shared.dart';
import 'theme.dart';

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
  List<Player> _players = [];
  Map<String, int> _counts = {};
  bool _loading = true;
  bool _started = false;
  bool _saving = false;
  int _tab = 0;
  String _query = '';

  String? _addCity;
  bool _addSelf = false;
  int _colorIndex = 0;

  static const _palette = [
    0xFFC8F92E,
    0xFFFF7A00,
    0xFF30D158,
    0xFFFF453A,
    0xFF2563EB,
    0xFF7C3AED,
    0xFFDB2777,
    0xFF475569,
  ];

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
      _players = players;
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
      backgroundColor: AppColors.iosCard,
      builder: (sheetContext) => SafeArea(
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
                style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Add players now?',
                style: AppText.bodySm.copyWith(color: AppColors.textMuted),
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

  Future<void> _showMembers(Team team) async {
    final players = _players.where((p) => p.teamId == team.id).toList();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.iosCard,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  team.name,
                  style: AppText.headlineMd.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${players.length} ${players.length == 1 ? 'member' : 'members'}',
                  style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                ),
                const SizedBox(height: 14),
                if (players.isEmpty)
                  Text(
                    'No players added yet.',
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: players.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final player = players[index];
                        final initial = player.name.isEmpty
                            ? '?'
                            : player.name.substring(0, 1).toUpperCase();
                        return Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: AppColors.iosCardElevated,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.iosHairline,
                                ),
                              ),
                              child: Text(
                                initial,
                                style: AppText.labelMd.copyWith(
                                  color: AppColors.limeVolt,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                player.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.bodyMd.copyWith(
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              player.role.label,
                              style: AppText.labelSm.copyWith(
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showQrInfo() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.iosCard,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.limeVolt.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.limeVolt.withValues(alpha: 0.3),
                  ),
                ),
                child: const Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 26,
                  color: AppColors.limeVolt,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Scan a team QR code',
                style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Open a team’s club QR and scan it to add that squad to this match.',
                textAlign: TextAlign.center,
                style: AppText.bodySm.copyWith(color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleTeams();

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
                Expanded(child: _buildBody(visible)),
                SafeArea(top: false, child: _footer()),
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
      decoration: const BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: Color(0x6638383A))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _CircleButton(
                icon: Icons.chevron_left_rounded,
                tooltip: 'Back',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    _slotTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.headlineMd.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              _CircleButton(
                icon: Icons.qr_code_scanner_rounded,
                tooltip: 'Scan team QR code',
                onTap: _showQrInfo,
              ),
              const SizedBox(width: 8),
              _CircleButton(
                icon: Icons.search_rounded,
                tooltip: 'Focus search',
                onTap: _openSearch,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _segmentedTabs(),
          if (_tab != 2) ...[const SizedBox(height: 12), _searchField()],
        ],
      ),
    );
  }

  Widget _segmentedTabs() {
    Widget tab(String label, int value) {
      final selected = _tab == value;
      return Expanded(
        child: Material(
          color: selected ? AppColors.limeVolt : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            onTap: () => setState(() => _tab = value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.labelLg.copyWith(
                  color: selected ? AppColors.onLimeVolt : AppColors.textMuted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.xl),
      ),
      child: Row(
        children: [
          tab('Your Teams', 0),
          const SizedBox(width: 4),
          tab('Opponents', 1),
          const SizedBox(width: 4),
          tab('Add', 2),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _search,
      focusNode: _searchFocus,
      textInputAction: TextInputAction.search,
      style: AppText.bodyMd.copyWith(color: AppColors.textPrimary),
      cursorColor: AppColors.limeVolt,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: AppColors.iosCard,
        hintText: _tab == 1 ? 'Search opponents' : 'Search your teams',
        hintStyle: AppText.bodyMd.copyWith(color: AppColors.textMuted),
        prefixIcon: const Icon(
          Icons.search_rounded,
          size: 20,
          color: AppColors.textMuted,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 42,
          minHeight: 42,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _footer() {
    if (_tab == 2) {
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: const BoxDecoration(
          color: AppColors.iosBg,
          border: Border(top: BorderSide(color: Color(0x6638383A))),
        ),
        child: Material(
          color: AppColors.limeVolt,
          borderRadius: BorderRadius.circular(AppRadii.full),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.full),
            onTap: _saving
                ? null
                : () {
                    if (_addName.text.trim().isEmpty) {
                      _snack('Enter a team name');
                      return;
                    }
                    _addTeam();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Center(
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onLimeVolt,
                        ),
                      )
                    : Text(
                        'Add team',
                        style: AppText.titleMd.copyWith(
                          color: AppColors.onLimeVolt,
                        ),
                      ),
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      color: AppColors.iosBg,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Center(
        child: Container(
          width: 128,
          height: 6,
          decoration: BoxDecoration(
            color: AppColors.textPrimary.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(AppRadii.full),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(List<Team> visible) {
    if (_tab == 1) {
      return _emptyState(
        icon: Icons.groups_2_outlined,
        title: 'No opponents yet',
        body: 'No recent opponents found. Create an opponent squad or scan their team QR code.',
        onAction: () => setState(() => _tab = 2),
      );
    }
    if (_tab == 2) {
      return _buildAddForm();
    }
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.limeVolt,
          ),
        ),
      );
    }
    if (visible.isEmpty) {
      return _emptyState(
        icon: Icons.groups_2_outlined,
        title: _query.isEmpty ? 'No teams yet' : 'No team matches "$_query"',
        body: _query.isEmpty
            ? "You haven't added or joined any teams yet. Create a new team or scan a QR code to get started."
            : 'Try another name, or create a new team to add it here.',
        onAction: () => setState(() => _tab = 2),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: visible.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        thickness: 1,
        color: AppColors.iosHairline.withValues(alpha: 0.6),
      ),
      itemBuilder: (context, index) {
        final team = visible[index];
        final city = widget.draft.teamCities[team.id] ?? widget.draft.city;
        return _TeamRow(
          team: team,
          count: _counts[team.id] ?? 0,
          city: city,
          selected: team.id == _selectedTeamId,
          onTap: () => _selectTeam(team),
          onMembers: () => _showMembers(team),
        );
      },
    );
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    required String body,
    required VoidCallback onAction,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.iosCardElevated,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.iosHairline),
                  ),
                  child: Icon(icon, size: 28, color: AppColors.limeVolt),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Column(
                    children: [
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: AppText.headlineLg.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        body,
                        textAlign: TextAlign.center,
                        style: AppText.bodyMd.copyWith(
                          color: AppColors.textMuted,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Column(
                    children: [
                      const SizedBox(height: 4),
                      _emptyAction(
                        label: 'Create a team',
                        icon: Icons.add_rounded,
                        filled: true,
                        onTap: onAction,
                      ),
                      const SizedBox(height: 12),
                      _emptyAction(
                        label: 'Scan team QR',
                        icon: Icons.qr_code_scanner_rounded,
                        filled: false,
                        onTap: _showQrInfo,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyAction({
    required String label,
    required IconData icon,
    required bool filled,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: filled ? AppColors.limeVolt : AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.full),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.full),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: 24,
              vertical: filled ? 14 : 12,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.full),
              border: filled ? null : Border.all(color: AppColors.iosHairline),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: filled ? AppColors.onLimeVolt : AppColors.limeVolt,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: AppText.titleMd.copyWith(
                    color: filled
                        ? AppColors.onLimeVolt
                        : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAddForm() {
    final accent = Color(_palette[_colorIndex]);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
      children: [
        Center(
          child: GestureDetector(
            onTap: _cycleColor,
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: AppColors.iosCard,
                    shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 2),
                  ),
                  child: Icon(
                    Icons.sports_cricket_rounded,
                    size: 28,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Add team logo',
                  style: AppText.titleMd.copyWith(color: AppColors.limeVolt),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tap the badge to change colour',
                  style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _addName,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
          style: AppText.bodyMd.copyWith(color: AppColors.textPrimary),
          cursorColor: AppColors.limeVolt,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppColors.iosCard,
            hintText: 'Enter team name',
            hintStyle: AppText.bodyMd.copyWith(color: AppColors.textMuted),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.xl),
              borderSide: const BorderSide(color: AppColors.iosHairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.xl),
              borderSide: const BorderSide(color: AppColors.iosHairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.xl),
              borderSide: const BorderSide(color: AppColors.limeVolt),
            ),
          ),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: _pickAddCity,
          borderRadius: BorderRadius.circular(AppRadii.xl),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.iosCard,
              borderRadius: BorderRadius.circular(AppRadii.xl),
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _addCity ?? 'City / town',
                    style: AppText.bodyMd.copyWith(
                      color: _addCity == null
                          ? AppColors.textMuted
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  'Select',
                  style: AppText.bodyMd.copyWith(color: AppColors.textPrimary),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 17,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: () => setState(() => _addSelf = !_addSelf),
          borderRadius: BorderRadius.circular(AppRadii.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 100),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: _addSelf ? AppColors.limeVolt : AppColors.iosCard,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                    border: Border.all(
                      color: _addSelf
                          ? AppColors.limeVolt
                          : AppColors.iosHairline,
                      width: 2,
                    ),
                  ),
                  child: _addSelf
                      ? const Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: AppColors.onLimeVolt,
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Add yourself to this team',
                    style: AppText.bodyMd.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.iosCard,
            borderRadius: BorderRadius.circular(AppRadii.xl),
            border: Border.all(color: AppColors.iosHairline),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 17,
                  color: AppColors.limeVolt,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'You can add the rest of the squad after creating the team. Every team needs at least two players to start a match.',
                  style: AppText.bodySm.copyWith(
                    color: AppColors.textMuted,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.iosCard,
      shape: const CircleBorder(),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: Icon(icon, size: 19, color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _TeamRow extends StatelessWidget {
  const _TeamRow({
    required this.team,
    required this.count,
    required this.city,
    required this.selected,
    required this.onTap,
    required this.onMembers,
  });

  final Team team;
  final int count;
  final String city;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onMembers;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (city.isNotEmpty) city,
      '$count ${count == 1 ? 'member' : 'members'}',
    ].join(' · ');
    final brightness =
        0.299 * team.color.r + 0.587 * team.color.g + 0.114 * team.color.b;
    final onBadge = brightness > 0.55 ? AppColors.iosBg : AppColors.textPrimary;
    final initials = (team.shortName.isEmpty ? team.name : team.shortName)
        .toUpperCase();

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: team.color,
                shape: BoxShape.circle,
              ),
              child: Text(
                initials,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: onBadge,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    team.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.titleMd.copyWith(
                      color: selected
                          ? AppColors.limeVolt
                          : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: AppColors.iosCard,
              borderRadius: BorderRadius.circular(AppRadii.full),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.full),
                onTap: onMembers,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadii.full),
                    border: Border.all(color: AppColors.iosHairline),
                  ),
                  child: Text(
                    'Members',
                    style: AppText.labelMd.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
