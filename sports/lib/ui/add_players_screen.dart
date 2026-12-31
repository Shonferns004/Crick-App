import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'contact_players_screen.dart';
import 'start_match_shared.dart';
import 'team_members_screen.dart';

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

  bool _creatingLink = false;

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

  /// From the phone's contacts, or typed when [type] is true.
  Future<void> _addPlayers({bool type = false}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FlowTheme(
          child: ContactPlayersScreen(
            teamId: widget.team.id,
            teamName: widget.team.name,
            squad: {for (final player in _players) player.id: player.name},
            typeFirst: type,
          ),
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _inviteByLink() async {
    if (_creatingLink) return;
    setState(() => _creatingLink = true);
    final api = TeamMembersApi(AppScope.of(context).repository.client);
    try {
      final link = await api.invite(widget.team.id, 'player');
      await Clipboard.setData(
        ClipboardData(text: teamInviteText(widget.team.name, 'player', link)),
      );
      if (mounted) _snack('Invitation copied. Paste it in WhatsApp for one player.');
    } catch (error) {
      if (mounted) _snack(friendlyError(error));
    } finally {
      if (mounted) setState(() => _creatingLink = false);
    }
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
                      ? Center(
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
                                style: TextStyle(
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
            ? Center(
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
                  _InviteCard(busy: _creatingLink, onInvite: _inviteByLink),
                  const SizedBox(height: 22),
                  const Text(
                    'Manually add players via',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  _ManualTile(
                    icon: Icons.add_ic_call_rounded,
                    title: 'Add via phone number',
                    subtitle: 'Type the name, number and role.',
                    onTap: () => _addPlayers(type: true),
                  ),
                  const SizedBox(height: 8),
                  _ManualTile(
                    icon: Icons.person_add_alt_1_rounded,
                    title: 'Add from contacts',
                    subtitle: 'Choose players from this phone.',
                    onTap: _addPlayers,
                  ),
                  if (_players.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    FlowSectionTitle(
                      'Squad · ${_players.length}',
                      trailing: TextButton.icon(
                        onPressed: () => _addPlayers(type: true),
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
                                style: TextStyle(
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
  const _InviteCard({required this.busy, required this.onInvite});

  final bool busy;
  final VoidCallback onInvite;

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Personal invitation link',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            'The player joins with their own account and is added to this squad. '
            'Each link works for one player, for 7 days.',
            style: TextStyle(fontSize: 11, height: 1.35, color: flowMuted),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: busy ? null : onInvite,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: Text(busy ? 'Creating link...' : 'Copy a new invitation'),
          ),
        ],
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
                      style: TextStyle(fontSize: 11, color: flowMuted),
                    ),
                  ],
                ),
              ),
              Icon(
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
