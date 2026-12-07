import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../state/app_state.dart';

class DiscoverySettingsScreen extends StatefulWidget {
  const DiscoverySettingsScreen({super.key});

  @override
  State<DiscoverySettingsScreen> createState() =>
      _DiscoverySettingsScreenState();
}

class _DiscoverySettingsScreenState extends State<DiscoverySettingsScreen> {
  static const _interestOptions = [
    'T20',
    'ODI',
    'Test',
    'IPL',
    'WPL',
    'Batting',
    'Bowling',
    'Fielding',
    'Wicketkeeping',
    'Coaching',
    'Analytics',
    'Umpiring',
    'Local cricket',
    'Fantasy cricket',
  ];

  final _api = DiscoveryApi();
  final _city = TextEditingController();
  final _bio = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;
  bool _discoverable = true;
  bool _locationDiscovery = false;
  int _cooldown = 30;
  String _role = '';
  String? _teamId;
  List<Map<String, dynamic>> _teams = [];
  List<String> _tournaments = [];
  List<DiscoveryUser> _followingUsers = [];
  Set<String> _favouriteTeamIds = {};
  Set<String> _favouritePlayerIds = {};
  Set<String> _interests = {};
  Set<String> _selectedTournaments = {};

  String? get _token => AppScope.of(context).session?.token;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _error == null && _city.text.isEmpty) {
      _load();
    }
  }

  @override
  void dispose() {
    _city.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = _token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in required.';
      });
      return;
    }
    try {
      final results = await Future.wait([
        _api.settings(token),
        _api.myCricketProfile(token),
        _api.options(token),
        _api.myFollowing(token, limit: 50),
      ]);
      if (!mounted) return;
      final settings = results[0] as DiscoverySettings;
      final profile = results[1] as Map<String, dynamic>;
      final options = results[2] as Map<String, dynamic>;
      final following = results[3] as DiscoveryPage;
      final teams =
          (options['teams'] as List?)
              ?.whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList() ??
          [];
      final tournaments =
          (options['tournaments'] as List?)?.whereType<String>().toList() ?? [];
      final favouriteTeams =
          (profile['favouriteTeams'] as List?)
              ?.whereType<Map>()
              .map((e) => e['id']?.toString() ?? '')
              .where((id) => id.isNotEmpty)
              .toSet() ??
          <String>{};
      final favouritePlayers =
          (profile['favouritePlayers'] as List?)?.whereType<String>().toSet() ??
          <String>{};
      final interests =
          (profile['interests'] as List?)
              ?.whereType<String>()
              .map((e) => e.toLowerCase())
              .toSet() ??
          <String>{};
      final selectedTournaments =
          (profile['tournaments'] as List?)?.whereType<String>().toSet() ??
          <String>{};
      setState(() {
        _discoverable = settings.discoverable;
        _locationDiscovery = settings.locationDiscovery;
        _cooldown = settings.dismissedCooldownDays;
        _role = profile['role']?.toString() ?? '';
        final linkedTeam = profile['teamId']?.toString();
        _teamId = linkedTeam == null || linkedTeam.isEmpty ? null : linkedTeam;
        _city.text = profile['city']?.toString() ?? '';
        _bio.text = profile['bio']?.toString() ?? '';
        _teams = teams;
        _tournaments = tournaments;
        _followingUsers = following.items;
        _favouriteTeamIds = favouriteTeams;
        _favouritePlayerIds = favouritePlayers;
        _interests = interests;
        _selectedTournaments = selectedTournaments;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is DiscoveryApiException
            ? error.message
            : 'Could not load discovery settings.';
      });
    }
  }

  Future<void> _save() async {
    final token = _token;
    if (token == null) return;
    setState(() => _saving = true);
    try {
      await _api.updateCricketProfile(token, {
        'city': _city.text.trim(),
        'bio': _bio.text.trim(),
        'playingRole': _role,
        'teamId': _teamId,
        'favouriteTeamIds': _favouriteTeamIds.toList(),
        'favouritePlayerIds': _favouritePlayerIds.toList(),
        'interests': _interests.toList(),
        'tournaments': _selectedTournaments.toList(),
      });
      await _api.updateSettings(
        token,
        discoverable: _discoverable,
        locationDiscovery: _locationDiscovery,
        dismissedCooldownDays: _cooldown,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('Discovery settings saved')),
        );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              error is DiscoveryApiException
                  ? error.message
                  : 'Could not save discovery settings.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Discovery settings'),
        actions: [
          TextButton(
            onPressed: _loading || _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _loading = true;
                          _error = null;
                        });
                        _load();
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                _card(
                  scheme,
                  title: 'Privacy',
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _discoverable,
                      onChanged: (value) =>
                          setState(() => _discoverable = value),
                      title: const Text('Appear in discovery'),
                      subtitle: const Text(
                        'Let other cricketers find you in suggestions and search.',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _locationDiscovery,
                      onChanged: (value) =>
                          setState(() => _locationDiscovery = value),
                      title: const Text('Location matching'),
                      subtitle: const Text(
                        'Use your city for recommendations. Your exact location is never shown.',
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Dismissed suggestion cooldown'),
                      subtitle: Text('$_cooldown days'),
                      trailing: DropdownButton<int>(
                        value: _cooldown,
                        underline: const SizedBox.shrink(),
                        items: const [7, 30, 90, 365]
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text('$value days'),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _cooldown = value);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _card(
                  scheme,
                  title: 'Cricket profile',
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _role.isEmpty ? null : _role,
                      decoration: const InputDecoration(
                        labelText: 'Playing role',
                      ),
                      items:
                          const [
                                'Batter',
                                'Bowler',
                                'All-rounder',
                                'Wicket-keeper',
                              ]
                              .map(
                                (role) => DropdownMenuItem(
                                  value: role,
                                  child: Text(role),
                                ),
                              )
                              .toList(),
                      onChanged: (value) => setState(() => _role = value ?? ''),
                    ),
                    const SizedBox(height: 10),
                    if (_teams.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: _teamId ?? '',
                        decoration: const InputDecoration(labelText: 'My team'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('No team'),
                          ),
                          for (final team in _teams)
                            DropdownMenuItem(
                              value: team['id']?.toString() ?? '',
                              child: Text(team['name']?.toString() ?? ''),
                            ),
                        ],
                        onChanged: (value) => setState(() {
                          _teamId = value == null || value.isEmpty
                              ? null
                              : value;
                        }),
                      ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _city,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'City / town',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _bio,
                      maxLines: 3,
                      maxLength: 280,
                      decoration: const InputDecoration(
                        labelText: 'Cricket bio',
                        hintText: 'Batter, weekend captain, T20 loverâ€¦',
                      ),
                    ),
                  ],
                ),
                if (_teams.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _card(
                    scheme,
                    title: 'Favourite teams',
                    children: [
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final team in _teams)
                            FilterChip(
                              label: Text(team['name']?.toString() ?? ''),
                              selected: _favouriteTeamIds.contains(
                                team['id']?.toString(),
                              ),
                              onSelected: (selected) {
                                final id = team['id']?.toString() ?? '';
                                setState(() {
                                  if (selected) {
                                    _favouriteTeamIds.add(id);
                                  } else {
                                    _favouriteTeamIds.remove(id);
                                  }
                                });
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                _card(
                  scheme,
                  title: 'Favourite players',
                  children: [
                    if (_followingUsers.isEmpty)
                      Text(
                        'Follow players in Discover first, then you can mark them as favourites.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final player in _followingUsers)
                            FilterChip(
                              label: Text(player.name),
                              selected: _favouritePlayerIds.contains(player.id),
                              onSelected: (selected) {
                                setState(() {
                                  if (selected) {
                                    _favouritePlayerIds.add(player.id);
                                  } else {
                                    _favouritePlayerIds.remove(player.id);
                                  }
                                });
                              },
                            ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _card(
                  scheme,
                  title: 'Cricket interests',
                  children: [
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final interest in {
                          ..._interestOptions.map((e) => e.toLowerCase()),
                          ..._interests,
                        })
                          FilterChip(
                            label: Text(
                              _interestOptions.firstWhere(
                                (option) => option.toLowerCase() == interest,
                                orElse: () => interest,
                              ),
                            ),
                            selected: _interests.contains(interest),
                            onSelected: (selected) {
                              setState(() {
                                if (selected) {
                                  _interests.add(interest);
                                } else {
                                  _interests.remove(interest);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ),
                if (_tournaments.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _card(
                    scheme,
                    title: 'Tournaments you follow',
                    children: [
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final tournament in _tournaments)
                            FilterChip(
                              label: Text(tournament),
                              selected: _selectedTournaments.contains(
                                tournament,
                              ),
                              onSelected: (selected) {
                                setState(() {
                                  if (selected) {
                                    _selectedTournaments.add(tournament);
                                  } else {
                                    _selectedTournaments.remove(tournament);
                                  }
                                });
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save discovery settings'),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _card(
    ColorScheme scheme, {
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}
