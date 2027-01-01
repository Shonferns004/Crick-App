import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/scoring_lock.dart';
import '../state/match_controller.dart';
import 'flow_widgets.dart';
import 'qr_code.dart';
import 'start_match_shared.dart';

/// What happened while the sheet was open.
enum ScorerChange {
  /// Another phone scores the match now.
  moved,

  /// The officials page was asked for.
  officials,
}

/// Lets another person go on with the scoring: with a QR code, or by choosing
/// them.
Future<ScorerChange?> showChangeScorer(
  BuildContext context, {
  required MatchController controller,
  required ApiClient client,
  String scorer = '',
}) => showFlowSheet<ScorerChange>(
  context,
  builder: (_) => _ChangeScorerSheet(
    controller: controller,
    client: client,
    scorer: scorer.trim().isEmpty ? 'yourself' : scorer.trim(),
  ),
);

enum _Way {
  code('QR code'),
  teams('Teams'),
  search('Search'),
  officials('Officials');

  const _Way(this.label);
  final String label;
}

class _ChangeScorerSheet extends StatefulWidget {
  const _ChangeScorerSheet({
    required this.controller,
    required this.client,
    required this.scorer,
  });

  final MatchController controller;
  final ApiClient client;

  /// Who scores now.
  final String scorer;

  @override
  State<_ChangeScorerSheet> createState() => _ChangeScorerSheetState();
}

class _ChangeScorerSheetState extends State<_ChangeScorerSheet> {
  MatchController get _c => widget.controller;
  String get _path => '/matches/${_c.matchId}';

  _Way _way = _Way.code;
  String _link = '';
  String _wrong = '';
  String _done = '';
  bool _busy = false;
  Timer? _renew;
  Timer? _watch;

  late String _teamId = _c.match!.teamAId;
  List<Player>? _players;
  List<RemoteOfficial>? _officials;
  String? _chosen;
  final _contact = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_newCode());
    // The server takes a code for ten minutes.
    _renew = Timer.periodic(
      const Duration(minutes: 9),
      (_) => unawaited(_newCode()),
    );
    _watch = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_look()),
    );
  }

  @override
  void dispose() {
    _renew?.cancel();
    _watch?.cancel();
    _contact.dispose();
    super.dispose();
  }

  Future<void> _newCode() async {
    try {
      final made = await widget.client.v1('POST', '$_path/scorer-code', {});
      if (!mounted) return;
      setState(() {
        _link = made['url']?.toString() ?? '';
        _wrong = '';
      });
    } catch (error) {
      if (mounted && _link.isEmpty) {
        setState(() => _wrong = friendlyError(error));
      }
    }
  }

  /// Did somebody scan the code and take the match over?
  Future<void> _look() async {
    final mine = ScoringLock.epochOf(_c.matchId);
    if (mine == null) return;
    try {
      final lease = (await widget.client.v1('GET', '$_path/lease'))['lease'];
      final epoch = lease is Map ? (lease['epoch'] as num?)?.toInt() : null;
      if (epoch != null && epoch > mine && mounted) {
        _watch?.cancel();
        Navigator.pop(context, ScorerChange.moved);
      }
    } catch (_) {
      // Asked again in a moment.
    }
  }

  void _choose(_Way way) {
    if (way == _way) return;
    setState(() {
      _way = way;
      _wrong = '';
      _done = '';
      _chosen = null;
    });
    if (way == _Way.teams) unawaited(_loadTeam());
    if (way == _Way.officials) unawaited(_loadOfficials());
  }

  Future<void> _loadTeam() async {
    final team = _teamId;
    final players = await _c.teamPlayers(team);
    if (mounted && team == _teamId) setState(() => _players = players);
  }

  Future<void> _loadOfficials() async {
    final people = await widget.client.officials();
    if (mounted) setState(() => _officials = people);
  }

  Future<void> _invite(Map<String, String> who) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _wrong = '';
      _done = '';
    });
    try {
      final saved = await widget.client.v1('POST', '$_path/scorers', who);
      final user = saved['user'];
      final name = user is Map ? '${user['name'] ?? ''}' : '';
      if (mounted) {
        setState(
          () => _done =
              '${name.isEmpty ? 'They' : name} can score this match now. They get a '
              'notification; scoring moves when they open it and take over.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _wrong = friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _code() => Column(
    children: [
      const Text(
        'Ask the new scorer to scan below QR Code.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 16),
      Container(
        width: 216,
        height: 216,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: flowLine),
        ),
        child: _link.isEmpty
            ? _wrong.isEmpty
                  ? const CircularProgressIndicator()
                  : TextButton(
                      // The box is white in every look.
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF15181C),
                      ),
                      onPressed: () {
                        setState(() => _wrong = '');
                        unawaited(_newCode());
                      },
                      child: const Text('Try again'),
                    )
            : QrCodeView(data: _link, size: 188, logo: true),
      ),
      const SizedBox(height: 14),
      const FlowSmallPrint(
        'They scan it with the camera of their phone, where ActiScore is installed. '
        'Scoring goes on there and stops here.',
        align: TextAlign.center,
      ),
    ],
  );

  /// "To replace Asha with another scorer, …"
  Widget _replace(String how) => Text.rich(
    TextSpan(
      text: 'To replace ',
      children: [
        TextSpan(
          text: widget.scorer,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: ' with another scorer, $how'),
      ],
    ),
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 14, height: 1.4),
  );

  Widget _people(
    List<({String id, String name})>? people,
    String empty,
    String key, {
    String? note,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 250,
        child: people == null
            ? const Center(child: CircularProgressIndicator())
            : people.isEmpty
            ? Center(child: FlowSmallPrint(empty, align: TextAlign.center))
            : ListView(
                children: [
                  for (final person in people)
                    FlowPlayerRow(
                      id: person.id,
                      name: person.name,
                      note: note,
                      trailing: Icon(
                        _chosen == person.id
                            ? Icons.check_circle_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 21,
                        color: _chosen == person.id ? flowTeal : flowMuted,
                      ),
                      selected: _chosen == person.id,
                      onTap: () => setState(() => _chosen = person.id),
                    ),
                ],
              ),
      ),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: _chosen == null || _busy
            ? null
            : () => _invite({key: _chosen!}),
        child: const Text('Ask to score'),
      ),
    ],
  );

  Widget _teams() => Column(
    children: [
      const Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            'Who will score from one of the teams?',
            style: TextStyle(fontSize: 14),
          ),
        ),
      ),
      Row(
        children: [
          for (final team in [_c.teamA, _c.teamB])
            if (team != null)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FlowChoiceChip(
                    label: team.name,
                    selected: team.id == _teamId,
                    onTap: () {
                      setState(() {
                        _teamId = team.id;
                        _players = null;
                        _chosen = null;
                      });
                      unawaited(_loadTeam());
                    },
                  ),
                ),
              ),
        ],
      ),
      const SizedBox(height: 12),
      _people(
        _players?.map((p) => (id: p.id, name: p.name)).toList(),
        'Nobody is in this team.',
        'playerId',
        note: (_teamId == _c.teamA?.id ? _c.teamA : _c.teamB)?.name,
      ),
    ],
  );

  Widget _search() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _replace('enter the mobile number or email of the new scorer.'),
      const SizedBox(height: 8),
      const FlowSmallPrint(
        '*A match can be scored by only one scorer at a time.',
        align: TextAlign.center,
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('scorer-contact'),
              controller: _contact,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Enter scorer mobile or email',
              ),
            ),
          ),
          const SizedBox(width: 10),
          FlowSmallButton(
            label: 'Ask',
            minWidth: 78,
            onTap: _contact.text.trim().isEmpty || _busy
                ? null
                : () => _invite({'contact': _contact.text.trim()}),
          ),
        ],
      ),
    ],
  );

  Widget _officialsTab() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _replace('select one of the match officials.'),
      const SizedBox(height: 12),
      _people(
        _officials
            ?.where((person) => person.role == MatchOfficialRole.scorer.code)
            .map((person) => (id: person.id, name: person.name))
            .toList(),
        'No scorer is saved as a match official yet.',
        'officialId',
      ),
      const SizedBox(height: 10),
      OutlinedButton(
        onPressed: () => Navigator.pop(context, ScorerChange.officials),
        child: const Text('Add Match Officials'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const FlowSheetTitle('Change scorer'),
          // All four in one line, a little smaller where there is less room.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final way in _Way.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: FlowRadio(
                      key: Key('scorer-${way.name}'),
                      label: way.label,
                      selected: _way == way,
                      onTap: () => _choose(way),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          switch (_way) {
            _Way.code => _code(),
            _Way.teams => _teams(),
            _Way.search => _search(),
            _Way.officials => _officialsTab(),
          },
          if (_wrong.isNotEmpty || _done.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                _wrong.isNotEmpty ? _wrong : _done,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: _wrong.isNotEmpty
                      ? Theme.of(context).colorScheme.error
                      : flowTeal,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
