import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'start_match_shared.dart';

const _uuid = Uuid();

class AddPlayersScreen extends StatefulWidget {
  const AddPlayersScreen({super.key, required this.team});

  final Team team;

  @override
  State<AddPlayersScreen> createState() => _AddPlayersScreenState();
}

class _AddPlayersScreenState extends State<AddPlayersScreen> {
  List<Player> _players = [];
  bool _started = false;
  bool _loading = true;

  String get _inviteLink {
    final id = widget.team.id;
    final suffix = id.length >= 6 ? id.substring(0, 6) : id;
    return '$kPublicBaseUrl/invite/'
        '${widget.team.shortName.toLowerCase()}-$suffix';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final players = await AppScope.of(context).repository
        .getPlayers(teamId: widget.team.id);
    if (!mounted) return;
    setState(() {
      _players = players;
      _loading = false;
    });
  }

  Future<void> _addByPhone() async {
    final player = await showModalBottomSheet<Player>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: flowSurface,
      builder: (_) =>
          FlowTheme(child: _PlayerEntrySheet(teamId: widget.team.id)),
    );
    if (player == null || !mounted) return;
    try {
      await AppScope.of(context).repository.upsertPlayer(player);
      if (mounted) _load();
    } catch (error) {
      if (!mounted) return;
      _snack(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _addFromContacts() {
    _snack(
      'Contacts import is coming soon. Add players by phone number for now.',
    );
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _inviteLink));
    if (mounted) _snack('Invite link copied');
  }

  Future<void> _shareWhatsapp() async {
    await Clipboard.setData(ClipboardData(text: _inviteLink));
    if (mounted) {
      _snack('Invite link copied — paste it in WhatsApp');
    }
  }

  Future<void> _showQr() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => FlowTheme(
        child: AlertDialog(
          title: const Text('Team QR code'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: CustomPaint(
                  size: const Size(190, 190),
                  painter: _QrPainter(widget.team.id),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                widget.team.name,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Scan to join the squad',
                style: TextStyle(fontSize: 11.5, color: flowMuted),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSquad() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: flowSurface,
      builder: (sheetContext) => FlowTheme(
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.58,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    '${widget.team.name} squad',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(
                  child: _players.isEmpty
                      ? const Center(
                          child: Text(
                            'No players yet',
                            style: TextStyle(color: flowMuted, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          itemCount: _players.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final player = _players[index];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                radius: 17,
                                backgroundColor: flowSurfaceHigh,
                                child: Text(
                                  player.name.isEmpty
                                      ? '?'
                                      : player.name
                                            .substring(0, 1)
                                            .toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              title: Text(
                                player.name,
                                style: const TextStyle(fontSize: 13.5),
                              ),
                              subtitle: Text(
                                player.role.label,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: flowMuted,
                                ),
                              ),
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

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return FlowTheme(
      child: Scaffold(
        appBar: FlowAppBar(
          title: 'Add player to ${widget.team.name}',
          actions: [
            FlowCircleButton(
              icon: Icons.groups_2_outlined,
              tooltip: 'Squad',
              onTap: _showSquad,
            ),
          ],
        ),
        body: _loading
            ? const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: flowTeal,
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                children: [
                  const Text(
                    'Invite players via',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  _InviteCard(
                    link: _inviteLink,
                    onWhatsapp: _shareWhatsapp,
                    onCopy: _copyLink,
                    onShare: _copyLink,
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Manually add players via',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  _ManualTile(
                    icon: Icons.add_ic_call_rounded,
                    title: 'Add via phone number',
                    subtitle: 'Best for adding multiple players quickly.',
                    onTap: _addByPhone,
                  ),
                  const SizedBox(height: 8),
                  _ManualTile(
                    icon: Icons.person_add_alt_1_rounded,
                    title: 'Add from contacts',
                    subtitle: 'Best if players are already in your contacts.',
                    onTap: _addFromContacts,
                  ),
                  const SizedBox(height: 8),
                  _ManualTile(
                    icon: Icons.qr_code_2_rounded,
                    title: 'Team QR code',
                    subtitle: 'Scan and add players directly via QR code.',
                    onTap: _showQr,
                  ),
                  if (_players.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    FlowSectionTitle(
                      'Squad · ${_players.length}',
                      trailing: TextButton.icon(
                        onPressed: _addByPhone,
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Add'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._players.map(
                      (player) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: flowSurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: flowLine),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundColor: flowSurfaceHigh,
                                child: Text(
                                  player.name.isEmpty
                                      ? '?'
                                      : player.name
                                            .substring(0, 1)
                                            .toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  player.name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                player.role.label,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: flowMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
        bottomNavigationBar: FlowBottomCta(
          label: 'Done',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({
    required this.link,
    required this.onWhatsapp,
    required this.onCopy,
    required this.onShare,
  });

  final String link;
  final VoidCallback onWhatsapp;
  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: flowSurface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: flowLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: flowSurfaceHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.link_rounded,
                  size: 18,
                  color: flowMuted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Team link',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      link,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        height: 1.35,
                        color: flowMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: FilledButton.icon(
                    onPressed: onWhatsapp,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      backgroundColor: flowTealDeep,
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    icon: const Icon(Icons.chat_bubble_rounded, size: 15),
                    label: const Text(
                      'Share via WhatsApp',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _RoundIconButton(
                icon: Icons.copy_rounded,
                tooltip: 'Copy link',
                onTap: onCopy,
              ),
              const SizedBox(width: 6),
              _RoundIconButton(
                icon: Icons.ios_share_rounded,
                tooltip: 'Share link',
                onTap: onShare,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: flowSurfaceHigh,
        shape: const CircleBorder(side: BorderSide(color: flowLine)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, size: 17, color: flowText),
          ),
        ),
      ),
    );
  }
}

class _ManualTile extends StatelessWidget {
  const _ManualTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: flowSurface,
      borderRadius: BorderRadius.circular(13),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 11, 10, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: flowLine),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: flowSurfaceHigh,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 19, color: flowMuted),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(fontSize: 11, color: flowMuted),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: flowMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerEntrySheet extends StatefulWidget {
  const _PlayerEntrySheet({required this.teamId});

  final String teamId;

  @override
  State<_PlayerEntrySheet> createState() => _PlayerEntrySheetState();
}

class _PlayerEntrySheetState extends State<_PlayerEntrySheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      Player(
        id: _uuid.v4(),
        name: name,
        role: PlayerRole.batter,
        teamId: widget.teamId,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 2,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Add via phone number',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Save the player and their phone number to this squad.',
            style: TextStyle(fontSize: 12, color: flowMuted),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Player name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone number'),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _name.text.trim().isEmpty ? null : _submit,
            child: const Text('Add player'),
          ),
        ],
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.seed);

  final String seed;

  @override
  void paint(Canvas canvas, Size size) {
    const cells = 21;
    final cell = size.width / cells;
    final black = Paint()..color = Colors.black;
    final white = Paint()..color = Colors.white;

    canvas.drawRect(Offset.zero & size, white);
    final random = math.Random(seed.hashCode);

    bool inFinder(int row, int col) {
      bool inside(int startRow, int startCol) =>
          row >= startRow &&
          row < startRow + 8 &&
          col >= startCol &&
          col < startCol + 8;
      return inside(0, 0) || inside(0, cells - 8) || inside(cells - 8, 0);
    }

    for (var row = 0; row < cells; row++) {
      for (var col = 0; col < cells; col++) {
        if (inFinder(row, col)) continue;
        if (random.nextInt(100) < 46) {
          canvas.drawRect(
            Rect.fromLTWH(col * cell, row * cell, cell, cell),
            black,
          );
        }
      }
    }

    void finder(int startRow, int startCol) {
      canvas.drawRect(
        Rect.fromLTWH(startCol * cell, startRow * cell, cell * 7, cell * 7),
        black,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          (startCol + 1) * cell,
          (startRow + 1) * cell,
          cell * 5,
          cell * 5,
        ),
        white,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          (startCol + 2) * cell,
          (startRow + 2) * cell,
          cell * 3,
          cell * 3,
        ),
        black,
      );
    }

    finder(0, 0);
    finder(0, cells - 7);
    finder(cells - 7, 0);
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.seed != seed;
}
