import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'add_players_screen.dart';
import 'captain_keeper_screen.dart';
import 'start_match_shared.dart';
import 'theme.dart';

class SelectSquadScreen extends StatefulWidget {
  const SelectSquadScreen({super.key, required this.draft, required this.team});

  final StartMatchDraft draft;
  final Team team;

  @override
  State<SelectSquadScreen> createState() => _SelectSquadScreenState();
}

class _SelectSquadScreenState extends State<SelectSquadScreen> {
  final _search = TextEditingController();

  late List<Player> _players = List.of(
    widget.draft.squads[widget.team.id] ?? const <Player>[],
  );
  late final Set<String> _selected = {
    ...(widget.draft.selected[widget.team.id] ?? const <String>{}),
  };
  String _query = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() => _query = _search.text));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Player> get _visiblePlayers {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _players;
    return _players
        .where((player) => player.name.toLowerCase().contains(query))
        .toList();
  }

  bool get _allSelected =>
      _players.isNotEmpty && _players.every((p) => _selected.contains(p.id));

  bool get _canContinue => _selected.length >= 2;

  void _toggle(Player player) {
    setState(() {
      if (!_selected.remove(player.id)) {
        _selected.add(player.id);
      }
    });
  }

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected.addAll(_players.map((p) => p.id));
      }
    });
  }

  Future<void> _sync() async {
    if (_busy) return;
    setState(() => _busy = true);
    final repo = AppScope.of(context).repository;
    await widget.draft.refreshSquad(repo, widget.team);
    if (!mounted) return;
    setState(() {
      _players = List.of(
        widget.draft.squads[widget.team.id] ?? const <Player>[],
      );
      _selected
        ..clear()
        ..addAll(widget.draft.selected[widget.team.id] ?? const <String>{});
      _busy = false;
    });
  }

  Future<void> _addPlayers() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AddPlayersScreen(team: widget.team)),
    );
    if (!mounted) return;
    setState(() => _busy = true);
    final repo = AppScope.of(context).repository;
    final previous = _players.map((player) => player.id).toSet();
    final players = await repo.getPlayers(teamId: widget.team.id);
    // The captain screen reads the squad from here.
    widget.draft.squads[widget.team.id] = players;
    if (!mounted) return;
    setState(() {
      _players = List.of(players);
      for (final player in players) {
        if (!previous.contains(player.id)) _selected.add(player.id);
      }
      _busy = false;
    });
  }

  Future<void> _next() async {
    if (!_canContinue) return;
    widget.draft.selected[widget.team.id] = _selected;
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            CaptainKeeperScreen(draft: widget.draft, team: widget.team),
      ),
    );
    if (!mounted) return;
    // true tells the match screen this team is confirmed; leaving with the
    // back button or a swipe returns nothing, so the team is not taken.
    if (done == true) Navigator.of(context).pop(true);
  }

  bool _isVerified(Player player) {
    final user = AppScope.of(context).userName.trim().toLowerCase();
    return user.isNotEmpty && player.name.trim().toLowerCase() == user;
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
                Expanded(child: _body()),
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
      decoration: BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: AppColors.iosHairline.withValues(alpha: 0.4))),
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
                child: Column(
                  children: [
                    Text(
                      widget.team.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: AppText.headlineMd.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Select playing squad',
                      style: AppText.labelMd.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              _CircleButton(
                icon: Icons.sync_rounded,
                tooltip: 'Sync squad',
                onTap: _sync,
              ),
              if (TeamAccess.canEdit(widget.team.id)) const SizedBox(width: 8),
              if (TeamAccess.canEdit(widget.team.id))
              Material(
                color: AppColors.neon,
                shape: const CircleBorder(),
                child: Tooltip(
                  message: 'Add player',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _addPlayers,
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.add_rounded,
                        size: 20,
                        color: AppColors.onNeon,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            style: AppText.bodyMd.copyWith(color: AppColors.textPrimary),
            cursorColor: AppColors.limeVolt,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: AppColors.iosCard,
              hintText: 'Search players',
              hintStyle: AppText.bodyMd.copyWith(color: AppColors.textMuted),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20,
                color: AppColors.textMuted,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 44,
                minHeight: 42,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadii.full),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadii.full),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadii.full),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_busy) {
      return Center(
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
    if (_players.isEmpty) {
      return _empty();
    }
    final visible = _visiblePlayers;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _toggleAll,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 100),
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: _allSelected
                              ? AppColors.neon
                              : Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _allSelected
                                ? AppColors.limeVolt
                                : AppColors.iosHairline,
                            width: 2,
                          ),
                        ),
                        child: _allSelected
                            ? Icon(
                                Icons.check_rounded,
                                size: 12,
                                color: AppColors.onNeon,
                              )
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Select all',
                        style: AppText.labelLg.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.neonSoft,
                  borderRadius: BorderRadius.circular(AppRadii.full),
                  border: Border.all(
                    color: AppColors.limeVolt.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  'Select squad (${_selected.length})',
                  style: AppText.labelMd.copyWith(
                    color: AppColors.limeVolt,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    'No player matches "$_query"',
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    thickness: 1,
                    color: AppColors.iosHairline.withValues(alpha: 0.6),
                  ),
                  itemBuilder: (context, index) {
                    final player = visible[index];
                    return _PlayerRow(
                      player: player,
                      selected: _selected.contains(player.id),
                      verified: _isVerified(player),
                      onTap: () => _toggle(player),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _empty() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.iosCardElevated,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.person_add_alt_1_rounded,
                size: 28,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'No players in this team',
              style: AppText.headlineMd.copyWith(color: AppColors.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              TeamAccess.canEdit(widget.team.id)
                  ? 'Add at least two players to include this squad.'
                  : 'Ask the captain of this team to add at least two players.',
              textAlign: TextAlign.center,
              style: AppText.bodySm.copyWith(color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            if (TeamAccess.canEdit(widget.team.id))
              Material(
              color: AppColors.neon,
              borderRadius: BorderRadius.circular(AppRadii.full),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.full),
                onTap: _addPlayers,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        size: 17,
                        color: AppColors.onNeon,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Add players',
                        style: AppText.titleMd.copyWith(
                          color: AppColors.onNeon,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.iosBg,
        border: Border(top: BorderSide(color: AppColors.iosHairline.withValues(alpha: 0.4))),
      ),
      child: Opacity(
        opacity: _canContinue ? 1 : 0.5,
        child: Material(
          color: AppColors.neon,
          borderRadius: BorderRadius.circular(AppRadii.full),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.full),
            onTap: _canContinue ? _next : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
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
      ),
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

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.player,
    required this.selected,
    required this.verified,
    required this.onTap,
  });

  final Player player;
  final bool selected;
  final bool verified;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.iosCardElevated,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.iosHairline),
                  ),
                  child: Icon(
                    Icons.person_rounded,
                    size: 20,
                    color: AppColors.textMuted,
                  ),
                ),
                if (verified)
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: AppColors.teamBlue,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.iosBg, width: 2),
                      ),
                      child: Icon(
                        Icons.verified_rounded,
                        size: 10,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    player.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.titleMd.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    verified ? 'Verified player' : 'Squad member',
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: selected ? AppColors.neon : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AppColors.limeVolt : AppColors.iosHairline,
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
    );
  }
}
