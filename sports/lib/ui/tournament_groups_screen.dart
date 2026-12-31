import 'package:flutter/material.dart';

import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'dispose_on_close.dart';
import 'theme.dart';
import 'widgets.dart';

const _allRounds = [
  'League Matches',
  'Pre Quarter Final',
  'Quarter Final',
  'Semi Final',
  'Semi Final 1',
  'Semi Final 2',
  'Final',
  'Super League',
  'Super Eight',
  'Super Ten',
  'Super Six',
  'Super Four',
];

/// Rounds and groups for a tournament, saved onto the tournament record.
class TournamentGroupsScreen extends StatefulWidget {
  const TournamentGroupsScreen({super.key, required this.tournament});

  final Tournament tournament;

  @override
  State<TournamentGroupsScreen> createState() => _TournamentGroupsScreenState();
}

class _TournamentGroupsScreenState extends State<TournamentGroupsScreen> {
  final _api = TournamentApi();
  late List<String> _rounds = [...widget.tournament.rounds];
  late List<TournamentGroup> _groups = [...widget.tournament.groups];
  bool _saving = false;

  Future<List<String>?> _pickRounds() async {
    final selected = {..._rounds};
    return showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Add rounds'),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          content: SizedBox(
            width: 340,
            height: 380,
            child: ListView(
              children: [
                for (final round in _allRounds)
                  CheckboxListTile(
                    value: selected.contains(round),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(round, style: const TextStyle(fontSize: 12.5)),
                    onChanged: (value) {
                      setDialogState(() {
                        if (value == true) {
                          selected.add(round);
                        } else {
                          selected.remove(round);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected.toList()),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addGroup() async {
    final name = TextEditingController();
    var round = _rounds.isEmpty ? 'League Matches' : _rounds.first;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => DisposeOnClose(
        notifiers: [name],
        child: StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Add group'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: round,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Select round'),
                items: [
                  for (final value
                      in (_rounds.isEmpty ? const ['League Matches'] : _rounds))
                    DropdownMenuItem(value: value, child: Text(value)),
                ],
                onChanged: (value) =>
                    setDialogState(() => round = value ?? round),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Group name (e.g. Group A or group stage)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
              child: const Text('Add group'),
            ),
          ],
        ),
      ),
      ),
    );
    if (saved == true) {
      setState(() {
        _groups = [
          ..._groups,
          TournamentGroup(
            round: round,
            name: name.text.trim(),
            teams: const [],
          ),
        ];
      });
    }
  }

  Future<void> _done() async {
    final token = AppScope.of(context).session?.token;
    if (token == null) return;
    setState(() => _saving = true);
    try {
      await withV1AuthRetry(
        AppScope.of(context),
        (t) => _api.update(t, widget.tournament.id, {
          'rounds': _rounds,
          'groups': _groups.map((g) => g.toJson()).toList(),
        }),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is TournamentApiException
                ? error.message
                : 'Could not save rounds and groups.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rounds & groups'),
        actions: [
          IconButton(
            tooltip: 'Done',
            onPressed: _saving ? null : _done,
            icon: const Icon(Icons.check_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        children: [
          Row(
            children: [
              const Expanded(child: SectionHeader(title: 'Rounds')),
              TextButton(
                onPressed: () async {
                  final picked = await _pickRounds();
                  if (picked != null) setState(() => _rounds = picked);
                },
                child: Text(_rounds.isEmpty ? 'Add rounds' : 'Edit rounds'),
              ),
            ],
          ),
          if (_rounds.isEmpty)
            Text(
              'Select the rounds for this tournament.',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final round in _rounds)
                  Chip(
                    label: Text(round),
                    onDeleted: () =>
                        setState(() => _rounds = _rounds..remove(round)),
                  ),
              ],
            ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(child: SectionHeader(title: 'Groups')),
              TextButton(onPressed: _addGroup, child: const Text('Add group')),
            ],
          ),
          if (_groups.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 34,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Add groups',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'For generating a points table, add groups first.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final group in _groups)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Round name',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                group.round,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove group',
                          onPressed: () =>
                              setState(() => _groups.remove(group)),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Group name',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      group.name,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Teams',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (group.teams.isEmpty)
                      Text(
                        'No teams assigned yet.',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final team in group.teams)
                            Chip(label: Text(team)),
                        ],
                      ),
                  ],
                ),
              ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 46,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 46,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.neon,
                    foregroundColor: AppColors.onNeon,
                  ),
                  onPressed: _addGroup,
                  child: const Text('Add groups'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
