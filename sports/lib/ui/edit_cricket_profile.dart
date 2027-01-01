import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

const _roles = [
  'Batter',
  'Bowler',
  'All-rounder',
  'Wicket-keeper batter',
  'Wicket-keeper',
];
const _battingStyles = ['Right-handed', 'Left-handed'];
const _bowlingStyles = [
  'Right-arm fast',
  'Right-arm medium',
  'Right-arm off-spin',
  'Right-arm leg-spin',
  'Left-arm fast',
  'Left-arm medium',
  'Left-arm orthodox',
  'Left-arm wrist-spin',
  'None',
];

/// Sends changes of the signed-in person's cricket profile.
typedef SaveCricketProfile =
    Future<void> Function(String token, Map<String, dynamic> changes);

Future<void> _send(String token, Map<String, dynamic> changes) async {
  await DiscoveryApi().updateCricketProfile(token, changes);
}

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Changes the signed-in person's cricket profile. True when it was saved.
Future<bool> editCricketProfile(
  BuildContext context,
  Map<String, dynamic> profile, {
  SaveCricketProfile save = _send,
}) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final token = state.session?.token;
  if (token == null) {
    _say(messenger, 'Sign in to edit your profile.');
    return false;
  }
  final repo = state.repository;
  final (players, teams) = await (repo.getPlayers(), repo.getTeams()).wait;
  if (!context.mounted) return false;
  final name = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _EditSheet(
      profile: profile,
      userName: state.userName,
      players: players,
      teams: {for (final team in teams) team.id: team},
      save: (changes) => save(token, changes),
    ),
  );
  if (name == null) return false;
  // The name is on other pages of the app too.
  final user = state.v1User;
  if (user == null) {
    await state.setUserName(name);
  } else {
    await state.completeV1Onboarding(user.copyWith(name: name));
  }
  _say(messenger, 'Profile updated');
  return true;
}

/// Lets the signed-in person say which player of the scorecards they are.
/// True when it was saved.
Future<bool> linkMyPlayer(
  BuildContext context, {
  String current = '',
  SaveCricketProfile save = _send,
}) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final token = state.session?.token;
  if (token == null) {
    _say(messenger, 'Sign in to link your player.');
    return false;
  }
  final repo = state.repository;
  final (players, teams) = await (repo.getPlayers(), repo.getTeams()).wait;
  if (!context.mounted) return false;
  final id = await pickPlayer(
    context,
    title: 'Which player are you?',
    players: players,
    teams: {for (final team in teams) team.id: team},
    likely: state.userName,
    selected: current,
  );
  if (id == null || id == current) return false;
  try {
    await save(token, {'playerId': id});
    _say(messenger, 'Player linked. Your matches and stats are here now.');
    return true;
  } catch (error) {
    _say(messenger, friendlyError(error, 'The player could not be linked.'));
    return false;
  }
}

/// Lets the person choose one of [players]. Answers the id, or null when they
/// close it. Players with a name like [likely] come first.
Future<String?> pickPlayer(
  BuildContext context, {
  required String title,
  required List<Player> players,
  required Map<String, Team> teams,
  String likely = '',
  String selected = '',
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _PlayerPicker(
    title: title,
    players: _likelyFirst(players, likely),
    teams: teams,
    selected: selected,
  ),
);

List<Player> _likelyFirst(List<Player> players, String likely) {
  final words = likely
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((word) => word.length > 1)
      .toSet();
  int alike(Player player) => player.name
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where(words.contains)
      .length;
  final sorted = [...players]
    ..sort((a, b) {
      final by = alike(b).compareTo(alike(a));
      return by != 0
          ? by
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return sorted;
}

class _PlayerPicker extends StatefulWidget {
  const _PlayerPicker({
    required this.title,
    required this.players,
    required this.teams,
    required this.selected,
  });

  final String title;
  final List<Player> players;
  final Map<String, Team> teams;
  final String selected;

  @override
  State<_PlayerPicker> createState() => _PlayerPickerState();
}

class _PlayerPickerState extends State<_PlayerPicker> {
  String _query = '';

  String _about(Player player) => [
    widget.teams[player.teamId]?.name ?? 'No team now',
    player.role.label,
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = _query.toLowerCase();
    final found = widget.players
        .where(
          (player) =>
              player.name.toLowerCase().contains(query) ||
              (widget.teams[player.teamId]?.name.toLowerCase().contains(
                    query,
                  ) ??
                  false),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search a player or a team',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (value) => setState(() => _query = value.trim()),
              ),
            ),
            Expanded(
              child: found.isEmpty
                  ? EmptyState(
                      icon: Icons.person_search_outlined,
                      title: 'No players found',
                      body: widget.players.isEmpty
                          ? 'Players appear here once they are in the squad of '
                                'a team. Ask your captain or scorer to add you.'
                          : 'Try another name.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
                      itemCount: found.length,
                      itemBuilder: (context, index) {
                        final player = found[index];
                        final chosen = player.id == widget.selected;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: scheme.surfaceContainerHigh,
                            foregroundColor: scheme.onSurface,
                            child: Text(
                              player.name.isEmpty
                                  ? '?'
                                  : player.name.characters.first.toUpperCase(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          title: Text(
                            player.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            _about(player),
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: chosen
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.limeVolt,
                                )
                              : null,
                          onTap: () => Navigator.pop(context, player.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pops the saved name.
class _EditSheet extends StatefulWidget {
  const _EditSheet({
    required this.profile,
    required this.userName,
    required this.players,
    required this.teams,
    required this.save,
  });

  final Map<String, dynamic> profile;
  final String userName;
  final List<Player> players;
  final Map<String, Team> teams;
  final Future<void> Function(Map<String, dynamic> changes) save;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  String _was(String key) => widget.profile[key]?.toString() ?? '';

  /// Words of an older version stay, so that saving does not lose them.
  List<String> _choices(List<String> all, String now) => [
    ...all,
    if (now.isNotEmpty && !all.contains(now)) now,
  ];

  late final _name = TextEditingController(
    text: _was('name').isEmpty ? widget.userName : _was('name'),
  );
  late final _city = TextEditingController(text: _was('city'));
  late final _bio = TextEditingController(text: _was('bio'));
  late String _role = _was('role');
  late String _batting = _was('battingStyle');
  late String _bowling = _was('bowlingStyle');
  late String _playerId = _was('playerId');
  bool _saving = false;
  String? _nameError;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    setState(() {
      _nameError = name.length < 2 ? 'Enter your name.' : null;
      _error = null;
    });
    if (_nameError != null || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.save({
        'name': name,
        'city': _city.text.trim(),
        'bio': _bio.text.trim(),
        'playingRole': _role,
        'battingStyle': _batting,
        'bowlingStyle': _bowling,
        if (_playerId != _was('playerId')) 'playerId': _playerId,
      });
      if (mounted) Navigator.of(context).pop(name);
    } catch (error) {
      // The sheet stays open, so nothing has to be typed again.
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(error, 'Could not save your profile.');
      });
    }
  }

  Future<void> _choosePlayer() async {
    final id = await pickPlayer(
      context,
      title: 'Which player are you?',
      players: widget.players,
      teams: widget.teams,
      likely: widget.userName,
      selected: _playerId,
    );
    if (id != null && mounted) setState(() => _playerId = id);
  }

  Widget _choice(
    String label,
    List<String> all,
    String value,
    ValueChanged<String> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: DropdownButtonFormField<String>(
      initialValue: value.isEmpty ? null : value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final item in _choices(all, value))
          DropdownMenuItem(
            value: item,
            child: Text(item, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (item) => setState(() => onChanged(item ?? '')),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final player = widget.players
        .where((player) => player.id == _playerId)
        .firstOrNull;
    final team = widget.teams[player?.teamId]?.name;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Edit cricket profile',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Display name',
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _city,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Location'),
              ),
              _choice('Playing role', _roles, _role, (v) => _role = v),
              _choice(
                'Batting style',
                _battingStyles,
                _batting,
                (v) => _batting = v,
              ),
              _choice(
                'Bowling style',
                _bowlingStyles,
                _bowling,
                (v) => _bowling = v,
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(AppRadii.md),
                onTap: _choosePlayer,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Scorer player',
                    helperText: 'Brings your matches and stats from scorecards',
                    helperMaxLines: 2,
                    suffixIcon: _playerId.isEmpty
                        ? const Icon(Icons.search_rounded)
                        : IconButton(
                            tooltip: 'Unlink player',
                            onPressed: () => setState(() => _playerId = ''),
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                  child: Text(
                    _playerId.isEmpty
                        ? 'Not linked'
                        : [
                            player?.name ?? 'Linked player',
                            ?team,
                          ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bio,
                maxLines: 3,
                minLines: 2,
                maxLength: 280,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Cricket bio'),
              ),
              if (_error case final error?) ...[
                const SizedBox(height: 6),
                Text(error, style: TextStyle(color: AppColors.liveRed)),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving...' : 'Save'),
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
}
