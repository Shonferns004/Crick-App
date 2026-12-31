import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/contact_player.dart';
import '../data/friendly_error.dart';
import '../data/tournament_api.dart';
import '../data/v1_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'contact_players_screen.dart';
import 'dispose_on_close.dart';
import 'theme.dart';
import 'widgets.dart';

List<Map<String, dynamic>> registrationRoster(Map<String, dynamic> reg) =>
    (reg['roster'] as List? ?? const [])
        .whereType<Map>()
        .map((p) => Map<String, dynamic>.from(p))
        .toList();

/// Squad players who still have to register, empty for older entries.
List<Map<String, dynamic>> pendingPlayers(Map<String, dynamic> reg) =>
    reg['playersRequired'] == true
    ? registrationRoster(reg).where((p) => p['registered'] != true).toList()
    : const [];

/// Short label for the status pill.
String registrationLabel(Map<String, dynamic> reg) {
  final reason = reg['waitReason']?.toString() ?? '';
  return switch (reg['status']?.toString()) {
    'approved' => 'APPROVED',
    'rejected' => reason == 'deadline' ? 'CLOSED' : 'NOT ACCEPTED',
    'withdrawn' => 'WITHDRAWN',
    'waitlisted' => 'WAITING LIST',
    _ => 'WITH ORGANISER',
  };
}

/// One sentence that tells the captain where the entry stands.
String registrationMessage(Map<String, dynamic> reg) {
  final reason = reg['waitReason']?.toString() ?? '';
  return switch (reg['status']?.toString()) {
    'approved' => 'Your team is confirmed for this tournament.',
    'rejected' =>
      reason == 'deadline'
          ? 'Entries closed before all players had registered.'
          : 'The organiser did not accept this entry.',
    'withdrawn' => 'This entry was withdrawn.',
    'waitlisted' => switch (reason) {
      'players' =>
        'Your entry goes to the organiser as soon as every player has registered.',
      'full' =>
        'All players are registered. The tournament is full, so your team moves up when a slot opens.',
      _ => 'The organiser has placed your team on the waiting list.',
    },
    _ => 'Your entry is with the organiser for approval.',
  };
}

/// Where a team's tournament entry stands: who has registered, who is missing
/// and the links to send them. Opened from notifications and the tournament.
class RegistrationStatusScreen extends StatefulWidget {
  const RegistrationStatusScreen({
    super.key,
    required this.tournamentId,
    this.api,
    this.v1Api,
  });

  final String tournamentId;
  final TournamentApi? api;
  final V1Api? v1Api;

  @override
  State<RegistrationStatusScreen> createState() =>
      _RegistrationStatusScreenState();
}

class _RegistrationStatusScreenState extends State<RegistrationStatusScreen> {
  late final TournamentApi _api = widget.api ?? TournamentApi();
  late final V1Api _v1 = widget.v1Api ?? V1Api();
  List<Map<String, dynamic>> _items = const [];
  DateTime? _closesAt;
  bool _started = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<T> _authed<T>(Future<T> Function(String token) call) =>
      withV1AuthRetry(AppScope.of(context), call);

  Future<void> _load() async {
    try {
      final result = await _authed((t) => _api.myEntries(t, widget.tournamentId));
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _closesAt = result.closesAt;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(error, 'Could not load your registration.');
      });
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs one change, shows a clear message if it fails and reloads the list.
  Future<bool> _run(Future<void> Function() action, String fallback) async {
    if (_busy) return false;
    setState(() => _busy = true);
    var done = false;
    try {
      await action();
      done = true;
    } catch (error) {
      if (mounted) _snack(friendlyError(error, fallback));
    }
    if (!mounted) return done;
    await _load();
    if (mounted) setState(() => _busy = false);
    return done;
  }

  Future<void> _copyLinks(Map<String, dynamic> reg, {String? playerId}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _authed(
        (t) => _api.playerLinks(
          t,
          widget.tournamentId,
          reg['id'].toString(),
          playerIds: playerId == null ? null : [playerId],
        ),
      );
      if (!mounted) return;
      if (result.items.isEmpty) {
        _snack('This player has already registered.');
        await _load();
      } else {
        final lines = result.items
            .map((item) => '${item['name']}: ${item['inviteUrl']}')
            .join('\n');
        final text =
            'Please register on ActiScore to play for ${result.teamName} in '
            '${result.tournamentName}.\n'
            'Each link is for one player only.\n\n$lines';
        if (playerId != null) {
          final numbers = await PlayerPhones.numbers();
          if (!mounted) return;
          await shareWithPlayer(
            context,
            phone: numbers[playerId],
            name: result.items.first['name']?.toString() ?? 'the player',
            text: text,
          );
        } else {
          await Clipboard.setData(ClipboardData(text: text));
          if (!mounted) return;
          _snack('All links copied. Paste them in your team WhatsApp group.');
        }
      }
    } catch (error) {
      if (mounted) _snack(friendlyError(error, 'Could not get the link.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _claim(Map<String, dynamic> reg, String playerId) => _run(
    () => _authed(
      (t) => _api.claimPlayer(
        t,
        widget.tournamentId,
        reg['id'].toString(),
        playerId,
      ),
    ),
    'Could not link your account.',
  );

  List<String> _ids(Map<String, dynamic> reg) =>
      registrationRoster(reg).map((p) => p['playerId'].toString()).toList();

  Future<bool> _saveSquad(Map<String, dynamic> reg, List<String> ids) => _run(
    () => _authed(
      (t) => _api.updateSquad(
        t,
        widget.tournamentId,
        reg['id'].toString(),
        ids,
      ),
    ),
    'Could not update the squad.',
  );

  Future<void> _remove(
    Map<String, dynamic> reg,
    Map<String, dynamic> player,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${player['name']}?'),
        content: const Text(
          'The player leaves this tournament squad but stays in your team.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _saveSquad(
      reg,
      _ids(reg)..remove(player['playerId'].toString()),
    );
  }

  Future<List<Map<String, dynamic>>> _teamPlayers(String teamId) async => [
    for (final player
        in (await _v1.fetchTeam(teamId))['players'] as List? ?? const [])
      if (player is Map) Map<String, dynamic>.from(player),
  ];

  Map<String, String> _names(List<Map<String, dynamic>> players) => {
    for (final player in players)
      player['id'].toString(): player['name']?.toString() ?? '',
  };

  /// Adds contacts to the team and then to this entry. After approval a new
  /// player joins the entry only once they have registered.
  Future<void> _addContacts(
    Map<String, dynamic> reg,
    Map<String, String> before, {
    required bool approved,
  }) async {
    final teamId = reg['teamId'].toString();
    final team = reg['team'];
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ContactPlayersScreen(
          teamId: teamId,
          teamName: (team is Map ? team['name']?.toString() : null) ?? 'your team',
          squad: before,
        ),
      ),
    );
    if (!mounted || approved) return;
    try {
      final added = _names(await _teamPlayers(teamId)).keys
          .where((id) => !before.containsKey(id))
          .toList();
      if (added.isEmpty || !mounted) return;
      await _saveSquad(reg, [..._ids(reg), ...added]);
    } catch (error) {
      if (mounted) _snack(friendlyError(error, 'Could not update the squad.'));
    }
  }

  Future<void> _addPlayer(Map<String, dynamic> reg) async {
    final teamId = reg['teamId'].toString();
    final current = _ids(reg);
    final Map<String, String> names;
    List<Map<String, dynamic>> others;
    try {
      final players = await _teamPlayers(teamId);
      names = _names(players);
      others = players
          .where((p) => !current.contains(p['id'].toString()))
          .toList();
    } catch (error) {
      if (mounted) _snack(friendlyError(error, 'Could not load your team.'));
      return;
    }
    if (!mounted) return;
    final name = TextEditingController();
    final approved = reg['status'] == 'approved';
    final picked = await showModalBottomSheet<
      ({String? id, String? name, bool link, bool contacts})
    >(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: DisposeOnClose(
          notifiers: [name],
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              18,
              4,
              18,
              24 + MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Add a player',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  approved
                      ? 'Your team is approved, so a new player must register first. Copy their link, then add them here once they have joined.'
                      : 'If the player has not registered yet, your team waits until they do.',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                const SizedBox(height: 10),
                for (final player in others)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(player['name']?.toString() ?? 'Player'),
                    onTap: () => Navigator.pop(sheetContext, (
                      id: player['id'].toString(),
                      name: null,
                      link: false,
                      contacts: false,
                    )),
                    trailing: approved
                        ? IconButton(
                            tooltip: 'Copy registration link',
                            icon: const Icon(Icons.link_rounded),
                            onPressed: () => Navigator.pop(sheetContext, (
                              id: player['id'].toString(),
                              name: null,
                              link: true,
                              contacts: false,
                            )),
                          )
                        : const Icon(Icons.add_rounded),
                  ),
                const SizedBox(height: 6),
                TextField(
                  controller: name,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'New player name',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    final value = name.text.trim();
                    if (value.isEmpty) return;
                    Navigator.pop(sheetContext, (
                      id: null,
                      name: value,
                      link: approved,
                      contacts: false,
                    ));
                  },
                  child: Text(approved ? 'Add to team and copy link' : 'Add new player'),
                ),
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: () => Navigator.pop(sheetContext, (
                    id: null,
                    name: null,
                    link: false,
                    contacts: true,
                  )),
                  icon: const Icon(Icons.contacts_outlined, size: 18),
                  label: const Text('Add from contacts'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked.contacts) {
      await _addContacts(reg, names, approved: approved);
      return;
    }
    var id = picked.id;
    final newName = picked.name;
    if (newName != null) {
      final added = await _run(() async {
        final player = await _authed(
          (t) => _v1.addTeamPlayer(accessToken: t, teamId: teamId, name: newName),
        );
        id = player['id']?.toString();
      }, 'Could not add the player.');
      if (!added || !mounted) return;
    }
    final playerId = id;
    if (playerId == null) return;
    if (picked.link) {
      await _copyLinks(reg, playerId: playerId);
    } else {
      await _saveSquad(reg, [...current, playerId]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Team registration')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  if (_error != null)
                    EmptyState(
                      icon: Icons.cloud_off_outlined,
                      title: 'Could not load',
                      body: _error!,
                      action: FilledButton(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    )
                  else if (_items.isEmpty)
                    const EmptyState(
                      icon: Icons.groups_outlined,
                      title: 'No entry yet',
                      body:
                          'You have not registered a team for this tournament yet.',
                    )
                  else
                    for (final reg in _items) _entry(context, reg),
                ],
              ),
            ),
    );
  }

  Widget _entry(BuildContext context, Map<String, dynamic> reg) {
    final scheme = Theme.of(context).colorScheme;
    final roster = registrationRoster(reg);
    final pending = pendingPlayers(reg);
    final required = reg['playersRequired'] == true;
    final status = reg['status']?.toString() ?? '';
    final editable =
        reg['canManage'] == true &&
        const ['submitted', 'approved', 'waitlisted'].contains(status);
    final registered = roster.length - pending.length;
    final team = reg['team'] is Map ? reg['team'] as Map : const {};
    final note = reg['note']?.toString() ?? '';
    final me = AppScope.of(context).userId;
    final linked = roster.any((p) => p['userId']?.toString() == me);
    final closesAt = _closesAt;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  team['name']?.toString() ?? 'Team',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              Pill(
                text: registrationLabel(reg),
                color: switch (status) {
                  'approved' => AppColors.green,
                  'rejected' || 'withdrawn' => AppColors.red,
                  'waitlisted' => AppColors.amber,
                  _ => AppColors.teal,
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            registrationMessage(reg),
            style: TextStyle(fontSize: 12.5, height: 1.4, color: scheme.onSurfaceVariant),
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Organiser note: $note', style: const TextStyle(fontSize: 12.5)),
          ],
          const SizedBox(height: 14),
          Text(
            required
                ? '$registered of ${roster.length} players registered'
                : '${roster.length} players',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          if (required && roster.isNotEmpty) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: registered / roster.length,
                minHeight: 7,
                color: pending.isEmpty ? AppColors.green : AppColors.amber,
                backgroundColor: scheme.outlineVariant,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            [
              'Fee: ${(reg['feeStatus']?.toString() ?? 'unpaid').replaceAll('_', ' ')}',
              if (pending.isNotEmpty && editable && closesAt != null)
                'Register all players by ${formatLastDate(closesAt)}',
            ].join('\n'),
            style: TextStyle(fontSize: 11.5, height: 1.5, color: scheme.onSurfaceVariant),
          ),
          if (editable && pending.isNotEmpty) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : () => _copyLinks(reg),
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(
                pending.length == 1
                    ? 'Copy link for ${pending.first['name']}'
                    : 'Copy links for ${pending.length} players',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          const SizedBox(height: 10),
          for (final player in roster)
            _playerRow(
              context,
              reg,
              player,
              required: required,
              editable: editable,
              canClaim: editable && !linked,
            ),
          if (editable)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : () => _addPlayer(reg),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Add player'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _playerRow(
    BuildContext context,
    Map<String, dynamic> reg,
    Map<String, dynamic> player, {
    required bool required,
    required bool editable,
    required bool canClaim,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final registered = player['registered'] == true;
    final username = player['username']?.toString() ?? '';
    final id = player['playerId'].toString();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            registered ? Icons.check_circle_rounded : Icons.schedule_rounded,
            size: 20,
            color: registered
                ? AppColors.green
                : required
                ? AppColors.amber
                : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player['name']?.toString() ?? 'Player',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                if (registered && username.isNotEmpty || required)
                  Text(
                    registered
                        ? (username.isEmpty ? 'Registered' : '@$username')
                        : 'Not registered yet',
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (editable && required && !registered)
            IconButton(
              tooltip: 'Copy registration link',
              onPressed: _busy ? null : () => _copyLinks(reg, playerId: id),
              icon: const Icon(Icons.link_rounded),
            ),
          if (editable)
            PopupMenuButton<String>(
              tooltip: 'Player options',
              enabled: !_busy,
              onSelected: (value) =>
                  value == 'me' ? _claim(reg, id) : _remove(reg, player),
              itemBuilder: (_) => [
                if (canClaim && required && !registered)
                  const PopupMenuItem(value: 'me', child: Text('This is me')),
                const PopupMenuItem(
                  value: 'remove',
                  child: Text('Remove from squad'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// `28 Dec 2026, 11:59 PM`
String formatLastDate(DateTime date) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.day} ${months[date.month - 1]} ${date.year}, '
      '$hour:$minute ${date.hour < 12 ? 'AM' : 'PM'}';
}
