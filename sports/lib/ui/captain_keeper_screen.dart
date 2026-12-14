import 'package:flutter/material.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'start_match_shared.dart';
import 'theme.dart';

class CaptainKeeperScreen extends StatefulWidget {
  const CaptainKeeperScreen({
    super.key,
    required this.draft,
    required this.team,
  });

  final StartMatchDraft draft;
  final Team team;

  @override
  State<CaptainKeeperScreen> createState() => _CaptainKeeperScreenState();
}

class _CaptainKeeperScreenState extends State<CaptainKeeperScreen> {
  final _search = TextEditingController();

  int _role = 0;
  String _query = '';

  late final List<Player> _players = _squadPlayers();
  late String? _captainId = widget.draft.captains[widget.team.id];
  late String? _keeperId = widget.draft.keepers[widget.team.id];

  @override
  void initState() {
    super.initState();
    _captainId ??= _players.isEmpty ? null : _players.first.id;
    _keeperId ??= _players.isEmpty ? null : _players.first.id;
    _search.addListener(() => setState(() => _query = _search.text));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Player> _squadPlayers() {
    final selected = widget.draft.selected[widget.team.id] ?? const <String>{};
    final squad = widget.draft.squads[widget.team.id] ?? const <Player>[];
    return squad.where((player) => selected.contains(player.id)).toList();
  }

  List<Player> get _visiblePlayers {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _players;
    return _players
        .where((player) => player.name.toLowerCase().contains(query))
        .toList();
  }

  String? get _selectedId => _role == 0 ? _captainId : _keeperId;

  void _select(Player player) {
    setState(() {
      if (_role == 0) {
        _captainId = player.id;
      } else {
        _keeperId = player.id;
      }
    });
  }

  void _next() {
    widget.draft.captains[widget.team.id] = _captainId;
    widget.draft.keepers[widget.team.id] = _keeperId;
    Navigator.of(context).pop(true);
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
              const SizedBox(width: 8),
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
                      'Captain, keeper, substitute',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelMd.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
          const SizedBox(height: 12),
          _roleTabs(),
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
              prefixIcon: const Icon(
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

  Widget _roleTabs() {
    Widget tab(String label, int value) {
      final selected = _role == value;
      return Expanded(
        child: Material(
          color: selected ? AppColors.limeVolt : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            onTap: () => setState(() => _role = value),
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
          tab('Captain', 0),
          const SizedBox(width: 4),
          tab('Wicket keeper', 1),
        ],
      ),
    );
  }

  Widget _body() {
    final visible = _visiblePlayers;
    if (_players.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Select at least two players first.',
            textAlign: TextAlign.center,
            style: AppText.bodySm.copyWith(color: AppColors.textMuted),
          ),
        ),
      );
    }
    return visible.isEmpty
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
              return _RolePlayerRow(
                player: player,
                selected: player.id == _selectedId,
                verified: _isVerified(player),
                onTap: () => _select(player),
              );
            },
          );
  }

  Widget _footer() {
    final canContinue = _captainId != null && _keeperId != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.iosBg,
        border: Border(top: BorderSide(color: Color(0x6638383A))),
      ),
      child: Opacity(
        opacity: canContinue ? 1 : 0.5,
        child: Material(
          color: AppColors.limeVolt,
          borderRadius: BorderRadius.circular(AppRadii.full),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.full),
            onTap: canContinue ? _next : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Next',
                    style: AppText.titleMd.copyWith(
                      color: AppColors.onLimeVolt,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: AppColors.onLimeVolt,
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

class _RolePlayerRow extends StatelessWidget {
  const _RolePlayerRow({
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
                  child: const Icon(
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
                      child: const Icon(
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
                color: selected ? AppColors.limeVolt : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AppColors.limeVolt : AppColors.iosHairline,
                  width: 2,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: AppColors.onLimeVolt,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
