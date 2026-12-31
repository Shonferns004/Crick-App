import 'package:flutter/material.dart';

import '../data/fixture.dart';
import '../data/friendly_error.dart';
import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'fixture_list.dart';
import 'fixture_sheets.dart';
import 'ground_picker_screen.dart';
import 'registration_status_screen.dart';
import 'theme.dart';

enum _Format {
  league('League', 'Every team plays every other team once.'),
  doubleLeague('League, 2 rounds', 'Every team plays every other team twice.'),
  knockout('Knockout', 'The losing team is out. Winners move to the next round on their own.'),
  single('Single match', 'Add one match between two teams.');

  const _Format(this.label, this.hint);

  final String label;
  final String hint;

  String get api => switch (this) {
    league => 'round_robin',
    doubleLeague => 'double_round_robin',
    knockout => 'knockout',
    single => 'manual',
  };
}

/// The organiser makes the match schedule: choose, preview, publish.
/// Pops with true once a schedule has been published.
class FixtureCreateScreen extends StatefulWidget {
  const FixtureCreateScreen({
    super.key,
    required this.tournament,
    required this.teams,
    this.api,
  });

  final Tournament tournament;

  /// Approved teams only.
  final List<FixtureTeam> teams;
  final TournamentApi? api;

  @override
  State<FixtureCreateScreen> createState() => _FixtureCreateScreenState();
}

class _FixtureCreateScreenState extends State<FixtureCreateScreen> {
  late final TournamentApi _api = widget.api ?? TournamentApi();

  _Format _format = _Format.league;
  late final Set<String> _selected = {for (final team in widget.teams) team.id};
  late DateTime _startAt = _firstStart();
  int _gap = 180;
  int _perDay = 2;
  late String _venue = widget.tournament.ground;
  late String? _teamA = widget.teams.isEmpty ? null : widget.teams.first.id;
  late String? _teamB = widget.teams.length < 2 ? null : widget.teams[1].id;

  List<Fixture>? _preview;
  bool _clash = false;
  bool _busy = false;
  String? _error;

  DateTime _firstStart() {
    final start = widget.tournament.startDate;
    final now = DateTime.now();
    if (start != null) {
      final first = DateTime(start.year, start.month, start.day, 10);
      if (first.isAfter(now)) return first;
    }
    return DateTime(now.year, now.month, now.day + 1, 10);
  }

  /// Any change makes the old preview wrong.
  void _change(VoidCallback update) => setState(() {
    update();
    _preview = null;
    _error = null;
    _clash = false;
  });

  Map<String, dynamic> get _drawBody => {
    'format': _format.api,
    'teams': [
      for (final team in widget.teams)
        if (_selected.contains(team.id)) team.id,
    ],
    'startAt': _startAt.millisecondsSinceEpoch,
    'intervalMinutes': _gap,
    'matchesPerDay': _perDay,
    if (_venue.isNotEmpty) 'venue': _venue,
  };

  Map<String, dynamic> get _publishBody => _format == _Format.single
      ? {
          'format': 'manual',
          'name': 'Single match',
          'fixtures': [
            {
              'round': '',
              'teamAId': _teamA,
              'teamBId': _teamB,
              'scheduledAt': _startAt.millisecondsSinceEpoch,
              'venue': _venue,
            },
          ],
        }
      : {..._drawBody, 'name': _format.label};

  Future<void> _run(Future<void> Function(String token) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await withV1AuthRetry(AppScope.of(context), action);
    } catch (error) {
      if (mounted) {
        setState(() => _error = friendlyError(error, 'Could not make the schedule.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showPreview() => _run((token) async {
    final result = await _api.previewFixtures(token, widget.tournament.id, _drawBody);
    if (!mounted) return;
    setState(() {
      _preview = result.items;
      _clash = result.clash;
    });
  });

  Future<void> _publish() => _run((token) async {
    await _api.publishFixtures(token, widget.tournament.id, _publishBody);
    if (mounted) Navigator.of(context).pop(true);
  });

  Future<void> _pickStart() async {
    final picked = await pickMatchTime(context, _startAt);
    if (picked != null && mounted) _change(() => _startAt = picked);
  }

  Future<void> _pickGround() async {
    final ground = await Navigator.of(context).push<GroundOption>(
      MaterialPageRoute(
        builder: (_) => GroundPickerScreen(
          city: widget.tournament.city,
          selected: _venue,
        ),
      ),
    );
    if (ground != null && mounted) _change(() => _venue = ground.name);
  }

  @override
  Widget build(BuildContext context) {
    final single = _format == _Format.single;
    final enough = single
        ? _teamA != null && _teamB != null && _teamA != _teamB
        : _selected.length >= 2;
    final canPublish = single ? enough : _preview != null && !_clash;
    return Scaffold(
      appBar: AppBar(title: const Text('Create schedule')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _heading('Match type'),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final format in _Format.values)
                ChoiceChip(
                  label: Text(format.label),
                  selected: _format == format,
                  onSelected: _busy ? null : (_) => _change(() => _format = format),
                ),
            ],
          ),
          const SizedBox(height: 4),
          _note(_format.hint),
          const SizedBox(height: 18),
          if (single) ..._singleTeams() else ..._teamList(),
          const SizedBox(height: 18),
          _heading('Date and ground'),
          _tile(
            Icons.schedule_rounded,
            single ? 'Match starts' : 'First match starts',
            formatLastDate(_startAt),
            _pickStart,
          ),
          _tile(
            Icons.place_outlined,
            'Ground',
            _venue.isEmpty ? 'Choose ground' : _venue,
            _pickGround,
          ),
          if (!single) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _number(
                    'Matches per day',
                    _perDay,
                    {for (var i = 1; i <= 8; i++) i: '$i'},
                    (value) => _perDay = value,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _number(
                    'Match every',
                    _gap,
                    const {
                      60: '1 hour',
                      90: '1½ hours',
                      120: '2 hours',
                      150: '2½ hours',
                      180: '3 hours',
                      240: '4 hours',
                      300: '5 hours',
                      480: '8 hours',
                    },
                    (value) => _gap = value,
                  ),
                ),
              ],
            ),
          ],
          if (_preview != null) ..._previewList(_preview!),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: TextStyle(fontSize: 13, color: AppColors.red)),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: _busy || !enough || (_preview != null && !canPublish)
                ? null
                : canPublish
                ? _publish
                : _showPreview,
            child: Text(
              _busy
                  ? 'Please wait…'
                  : single
                  ? 'Add match'
                  : _preview == null
                  ? 'Preview schedule'
                  : 'Publish schedule',
            ),
          ),
        ),
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  Widget _note(String text) => Text(
    text,
    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
  );

  Widget _tile(IconData icon, String label, String value, VoidCallback onTap) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(label, style: const TextStyle(fontSize: 12)),
    subtitle: Text(value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: _busy ? null : onTap,
  );

  Widget _number(
    String label,
    int value,
    Map<int, String> choices,
    ValueChanged<int> update,
  ) => DropdownButtonFormField<int>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final entry in choices.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: _busy ? null : (picked) => _change(() => update(picked ?? value)),
  );

  List<Widget> _teamList() => [
    _heading('Teams (${_selected.length} of ${widget.teams.length})'),
    for (final team in widget.teams)
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(team.name, style: const TextStyle(fontSize: 14)),
        value: _selected.contains(team.id),
        onChanged: _busy
            ? null
            : (on) => _change(
                () => on == true ? _selected.add(team.id) : _selected.remove(team.id),
              ),
      ),
    if (widget.tournament.registrationOpen)
      _note('Registration is still open. Teams approved later will not be in this schedule.'),
  ];

  List<Widget> _singleTeams() => [
    _heading('Teams'),
    for (final first in [true, false]) ...[
      DropdownButtonFormField<String>(
        initialValue: first ? _teamA : _teamB,
        isExpanded: true,
        decoration: InputDecoration(labelText: first ? 'Team 1' : 'Team 2'),
        items: [
          for (final team in widget.teams)
            DropdownMenuItem(
              value: team.id,
              child: Text(team.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _busy
            ? null
            : (id) => _change(() => first ? _teamA = id : _teamB = id),
      ),
      const SizedBox(height: 10),
    ],
    if (_teamA != null && _teamA == _teamB) _note('Choose two different teams.'),
  ];

  List<Widget> _previewList(List<Fixture> fixtures) {
    final games = fixtures.where((f) => !f.bye).toList();
    final times = [
      for (final game in games)
        if (game.scheduledAt != null) game.scheduledAt!,
    ]..sort();
    final end = widget.tournament.endDate;
    final overruns =
        end != null &&
        times.isNotEmpty &&
        times.last.isAfter(DateTime(end.year, end.month, end.day + 1));
    return [
      const SizedBox(height: 22),
      _heading('Preview: ${games.length} match${games.length == 1 ? '' : 'es'}'),
      if (times.isNotEmpty) _note('Last match: ${formatLastDate(times.last)}'),
      if (overruns)
        Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'The last match is after the tournament end date. Add more matches per day, or change the end date later.',
            style: TextStyle(fontSize: 12.5, color: AppColors.amber),
          ),
        ),
      if (_clash)
        Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'Some matches have the same team or ground at the same time as a match already in the schedule. Change the start time or the ground.',
            style: TextStyle(fontSize: 12.5, color: AppColors.red),
          ),
        ),
      const SizedBox(height: 6),
      FixtureSections(fixtures: fixtures),
    ];
  }
}
