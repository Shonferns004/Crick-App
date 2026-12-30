import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';

/// One typed player of a team added by hand.
typedef ManualPlayer = ({String name, String role});

/// Sends the team; returns an error to show, or null when it was added.
typedef ManualTeamSubmit =
    Future<String?> Function({
      required String teamId,
      required String name,
      required String shortName,
      required List<ManualPlayer> players,
    });

/// "Add manually": the organiser types a team and its players. The team is
/// entered and approved at once, and the players need no account.
class ManualTeamScreen extends StatefulWidget {
  const ManualTeamScreen({
    super.key,
    required this.tournamentName,
    required this.onSubmit,
  });

  final String tournamentName;
  final ManualTeamSubmit onSubmit;

  @override
  State<ManualTeamScreen> createState() => _ManualTeamScreenState();
}

class _PlayerRow {
  _PlayerRow() : name = TextEditingController();

  final TextEditingController name;
  String role = 'batter';
}

class _ManualTeamScreenState extends State<ManualTeamScreen> {
  static const _roles = <String, String>{
    'batter': 'Batter',
    'bowler': 'Bowler',
    'allRounder': 'All-rounder',
    'wicketKeeper': 'Keeper',
  };

  final _name = TextEditingController();
  final _short = TextEditingController();
  final List<_PlayerRow> _players = [_PlayerRow(), _PlayerRow()];

  /// Made once, so pressing Save again after a lost answer adds nothing twice.
  late final String _teamId = _newTeamId();
  bool _saving = false;
  String? _error;

  static String _newTeamId() {
    final random = Random.secure();
    final hex = List.generate(
      10,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 't_$hex';
  }

  @override
  void dispose() {
    _name.dispose();
    _short.dispose();
    for (final row in _players) {
      row.name.dispose();
    }
    super.dispose();
  }

  List<ManualPlayer> get _typed => [
    for (final row in _players)
      if (row.name.text.trim().isNotEmpty)
        (name: row.name.text.trim(), role: row.role),
  ];

  Future<void> _save() async {
    final name = _name.text.trim();
    final players = _typed;
    String? problem;
    if (name.length < 2) {
      problem = 'Enter the team name (2 or more letters).';
    } else if (players.length < 2) {
      problem = 'Add at least 2 players.';
    } else if (players.length > 30) {
      problem = 'A squad can have at most 30 players.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSubmit(
      teamId: _teamId,
      name: name,
      shortName: _short.text.trim().toUpperCase(),
      players: players,
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  void _addRow() {
    if (_players.length >= 30) return;
    setState(() => _players.add(_PlayerRow()));
  }

  void _removeRow(_PlayerRow row) {
    setState(() => _players.remove(row));
    row.name.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Add team manually')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Text(
            'The team joins ${widget.tournamentName} at once. Players do not '
            'need an ActiScore account.',
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Team name',
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _short,
            maxLength: 6,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Short name (optional)',
              hintText: 'e.g. TIG',
              counterText: '',
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Players (${_typed.length})',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _saving || _players.length >= 30 ? null : _addRow,
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('Add player'),
              ),
            ],
          ),
          for (var i = 0; i < _players.length; i++)
            Padding(
              key: ObjectKey(_players[i]),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _players[i].name,
                      maxLength: 80,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Player ${i + 1}',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _players[i].role,
                      items: [
                        for (final entry in _roles.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(
                              entry.value,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(
                              () => _players[i].role = value ?? 'batter',
                            ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove player',
                    onPressed: _saving || _players.length <= 2
                        ? null
                        : () => _removeRow(_players[i]),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: AppColors.red),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Adding…' : 'Add team'),
            ),
          ),
        ],
      ),
    );
  }
}
