import 'package:flutter/material.dart';

import '../data/models.dart';
import 'start_match_shared.dart';

class CaptainRolesResult {
  const CaptainRolesResult(this.captainId, this.keeperId, this.twelfthManId);

  final String? captainId;
  final String? keeperId;
  final String? twelfthManId;
}

class CaptainRolesScreen extends StatefulWidget {
  const CaptainRolesScreen({
    super.key,
    required this.team,
    required this.players,
    this.captainId,
    this.keeperId,
    this.twelfthManId,
  });

  final Team team;
  final List<Player> players;
  final String? captainId;
  final String? keeperId;
  final String? twelfthManId;

  @override
  State<CaptainRolesScreen> createState() => _CaptainRolesScreenState();
}

class _CaptainRolesScreenState extends State<CaptainRolesScreen> {
  late String? _captainId = widget.captainId;
  late String? _keeperId = widget.keeperId;
  late String? _twelfthManId = widget.twelfthManId;
  int _role = 0;

  String? get _current => switch (_role) {
    0 => _captainId,
    1 => _keeperId,
    _ => _twelfthManId,
  };

  void _select(String playerId) {
    setState(() {
      final next = _current == playerId ? null : playerId;
      switch (_role) {
        case 0:
          _captainId = next;
        case 1:
          _keeperId = next;
        default:
          _twelfthManId = next;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return FlowTheme(
      child: Scaffold(
        appBar: const FlowAppBar(title: 'Captain, WK, 12th man'),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: _RoleTabs(
                selected: _role,
                onChanged: (index) => setState(() => _role = index),
              ),
            ),
            Expanded(
              child: widget.players.isEmpty
                  ? const Center(
                      child: Text(
                        'Add players to this team first.',
                        style: TextStyle(color: flowMuted, fontSize: 13),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                      itemCount: widget.players.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 9),
                      itemBuilder: (context, index) {
                        final player = widget.players[index];
                        final selected = _current == player.id;
                        return _PlayerRoleTile(
                          player: player,
                          selected: selected,
                          onTap: () => _select(player.id),
                        );
                      },
                    ),
            ),
          ],
        ),
        bottomNavigationBar: FlowBottomCta(
          label: 'Done',
          onPressed: () => Navigator.of(context)
              .pop(CaptainRolesResult(_captainId, _keeperId, _twelfthManId)),
        ),
      ),
    );
  }
}

class _RoleTabs extends StatelessWidget {
  const _RoleTabs({required this.selected, required this.onChanged});

  final int selected;
  final ValueChanged<int> onChanged;

  static const _labels = ['Captain', 'Wicket keeper', '12th man'];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: flowSurfaceHigh,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOut,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected == i ? flowSurface : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected == i
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: selected == i ? flowText : flowMuted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlayerRoleTile extends StatelessWidget {
  const _PlayerRoleTile({
    required this.player,
    required this.selected,
    required this.onTap,
  });

  final Player player;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final initial = player.name.isEmpty
        ? '?'
        : player.name.substring(0, 1).toUpperCase();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        decoration: BoxDecoration(
          color: selected ? flowTeal.withValues(alpha: 0.08) : flowSurface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.2 : 1,
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: _avatarColor(player.name),
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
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
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    player.role.label,
                    style: const TextStyle(fontSize: 11, color: flowMuted),
                  ),
                ],
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: selected ? flowTeal : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? flowTeal : flowMuted,
                  width: 1.4,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

Color _avatarColor(String name) {
  const colors = [
    Color(0xFF2C6E63),
    Color(0xFF6B4E8A),
    Color(0xFF8A4E4E),
    Color(0xFF4E658A),
    Color(0xFF7A6A3A),
  ];
  final hash = name.isEmpty ? 0 : name.codeUnitAt(0);
  return colors[hash % colors.length];
}
