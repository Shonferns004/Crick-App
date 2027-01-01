import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/picture_api.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'city_picker_screen.dart';
import 'create_team_screen.dart';
import 'team_form.dart';
import 'open_link_dialog.dart';
import 'picture_picker.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'start_match_shared.dart';
import 'team_detail_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class TeamsScreen extends StatefulWidget {
  const TeamsScreen({super.key, this.embedded = false});

  /// Shown as a tab of "Your cricket", without its own title bar.
  final bool embedded;

  @override
  State<TeamsScreen> createState() => _TeamsScreenState();
}

class _TeamsScreenState extends State<TeamsScreen> {
  List<Team> _teams = [];
  Map<String, int> _playerCounts = {};
  bool _onTop = false;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also when the person comes back, for example after an invitation.
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    if (onTop && !_onTop) _load();
    _onTop = onTop;
  }

  Future<void> _load({bool fromServer = false}) async {
    final repo = AppScope.of(context).repository;
    // The teams are already on the phone. Only the very first time does the
    // list wait to hear which of them are mine; later that is filled in.
    final roles = TeamAccess.refresh(repo.client);
    if (fromServer) {
      await Future.wait<void>([roles, repo.refresh()]);
    } else if (TeamAccess.roles.value == null) {
      await roles;
    }
    final teams = await repo.getTeams();
    final players = await repo.getPlayers();
    final counts = <String, int>{};
    for (final p in players) {
      if (p.teamId != null) counts[p.teamId!] = (counts[p.teamId!] ?? 0) + 1;
    }
    if (!mounted) return;
    setState(() {
      _teams = teams;
      _playerCounts = counts;
      _loading = false;
    });
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Widget _teamCard(Team team, int index) {
    final scheme = Theme.of(context).colorScheme;
    final count = _playerCounts[team.id] ?? 0;
    final role = TeamAccess.roleOf(team.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: StaggeredEntrance(
        index: index,
        child: Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 8,
            ),
            leading: TeamBadge(team: team, size: 46),
            title: Text(
              team.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                '$count player${count == 1 ? '' : 's'}',
                if (team.city.isNotEmpty) team.city else team.shortName,
              ].join('  ·  '),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
            trailing: role == null
                ? const Icon(Icons.chevron_right)
                : Pill(text: teamRoleLabel(role), color: AppColors.teal),
            onTap: () => _open(TeamDetailScreen(team: team)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Teams'),
              actions: [
                IconButton(
                  tooltip: 'New team',
                  onPressed: () => _open(const CreateTeamScreen()),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
      body: _loading
          ? const TeamListSkeleton()
          : ValueListenableBuilder(
              valueListenable: TeamAccess.roles,
              builder: (context, _, _) => _list(),
            ),
      floatingActionButton: _teams.isEmpty
          ? null
          : Padding(
              // Above the floating tab bar when this is a tab.
              padding: EdgeInsets.only(
                bottom: widget.embedded ? AppLayout.navClearance - 24 : 0,
              ),
              child: FloatingActionButton.extended(
                heroTag: null,
                onPressed: () => _open(const CreateTeamScreen()),
                icon: const Icon(Icons.add),
                label: const Text('New team'),
              ),
            ),
    );
  }

  Widget _list() {
    final mine = _teams.where((team) => TeamAccess.isMember(team.id)).toList();
    final others = _teams.where((team) => !TeamAccess.isMember(team.id)).toList();
    return RefreshIndicator(
      onRefresh: () => _load(fromServer: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, AppLayout.navClearance),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => openSharedLink(context),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('Have a link? Open it here'),
            ),
          ),
          const SizedBox(height: 4),
          const SectionHeader(title: 'My teams'),
          if (mine.isEmpty)
            EmptyState(
              icon: Icons.groups_outlined,
              title: 'No teams yet',
              body: 'Create your own team, or ask your captain for an invitation link.',
              action: FilledButton.icon(
                onPressed: () => _open(const CreateTeamScreen()),
                icon: const Icon(Icons.add),
                label: const Text('Create team'),
              ),
            ),
          for (final (i, team) in mine.indexed) _teamCard(team, i),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 10),
            const SectionHeader(title: 'Other teams'),
            for (final (i, team) in others.indexed) _teamCard(team, mine.length + i),
          ],
        ],
      ),
    );
  }
}

/// Changes the name, logo, city and colour of a team.
class TeamEditorScreen extends StatefulWidget {
  const TeamEditorScreen({super.key, required this.team});

  final Team team;

  @override
  State<TeamEditorScreen> createState() => _TeamEditorScreenState();
}

class _TeamEditorScreenState extends State<TeamEditorScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.team.name,
  );
  late final TextEditingController _short = TextEditingController(
    text: widget.team.shortName,
  );
  late int _color = widget.team.colorValue;
  late String _city = widget.team.city;
  late String _logoUrl = widget.team.logoUrl;
  bool _saving = false;

  static const _palette = [
    0xFF0B6B3A,
    0xFF1F6FEB,
    0xFFB3261E,
    0xFF7B1FA2,
    0xFFEF6C00,
    0xFF00838F,
    0xFF37474F,
    0xFF8D6E63,
  ];

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2) return;
    setState(() => _saving = true);
    final short = _short.text.trim();
    final team = widget.team.copyWith(
      name: name,
      shortName: (short.isEmpty ? flowShortName(name) : short).toUpperCase(),
      colorValue: _color,
      city: _city,
      logoUrl: _logoUrl,
    );
    try {
      await AppScope.of(context).repository.upsertTeam(team);
      if (mounted) Navigator.of(context).pop(team);
    } catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(err))),
      );
    }
  }

  Future<void> _pickLogo() async {
    final url = await pickPicture(
      context,
      PictureKind.logo,
      hasOne: _logoUrl.isNotEmpty,
    );
    if (url != null && mounted) setState(() => _logoUrl = url);
  }

  Future<void> _pickCity() async {
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CityPickerScreen(selected: _city.isEmpty ? null : _city),
      ),
    );
    if (city != null && mounted) setState(() => _city = city);
  }

  @override
  void dispose() {
    _name.dispose();
    _short.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit team')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: TeamLogoButton(url: _logoUrl, onTap: _pickLogo),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Team name',
              hintText: 'e.g. Riverside XI',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: _pickCity,
            child: InputDecorator(
              isEmpty: _city.isEmpty,
              decoration: const InputDecoration(labelText: 'City / town'),
              child: _city.isEmpty ? null : Text(_city),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _short,
            textCapitalization: TextCapitalization.characters,
            maxLength: 4,
            decoration: const InputDecoration(
              labelText: 'Short name',
              hintText: 'RXI',
            ),
          ),
          const SizedBox(height: 8),
          Text('Colour', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _palette.map((c) {
              final selected = c == _color;
              return GestureDetector(
                onTap: () => setState(() => _color = c),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                  ),
                  child: selected
                      ? const Icon(Icons.check, color: Colors.white, size: 20)
                      : null,
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 28),
          FilledButton(
            onPressed: _saving || _name.text.trim().length < 2 ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save team'),
          ),
        ],
      ),
    );
  }
}
