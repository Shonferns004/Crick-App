import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/friendly_error.dart';
import '../data/looking_api.dart';
import '../data/team_access.dart';
import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'city_picker_screen.dart';
import 'flow_widgets.dart';
import 'looking_card.dart';
import 'start_match_shared.dart';

/// Asks what somebody is looking for.
Future<LookingKind?> pickLookingKind(BuildContext context) =>
    showFlowSheet<LookingKind>(
      context,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FlowSheetTitle('What are you looking for?'),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                child: LayoutBuilder(
                  builder: (_, box) => Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final kind in LookingKind.values)
                        FlowIconCard(
                          width: (box.maxWidth - 20) / 3,
                          label: kind.label,
                          icon: lookingIcon(kind),
                          selected: false,
                          onTap: () => Navigator.pop(sheetContext, kind),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

/// The fields a form can have.
enum _Field {
  tournament,
  team,
  purpose,
  role,
  date,
  days,
  ball,
  overs,
  ground,
  groundName,
  format,
  timings,
  teams,
  prize,
}

/// Writes a post of one [kind]. Answers true once it is online.
class LookingForm extends StatefulWidget {
  const LookingForm({
    super.key,
    required this.kind,
    this.api = const LookingApi(),
    this.tournaments,
  });

  final LookingKind kind;
  final LookingApi api;
  final TournamentApi? tournaments;

  @override
  State<LookingForm> createState() => _LookingFormState();
}

class _LookingFormState extends State<LookingForm> {
  final _team = TextEditingController();
  final _style = TextEditingController();
  final _groundName = TextEditingController();
  final _tournament = TextEditingController();
  final _prize = TextEditingController();
  final _overs = TextEditingController();
  final _totalTeams = TextEditingController();
  final _neededTeams = TextEditingController();
  final _note = TextEditingController();

  /// The chosen ids of the fields with a fixed choice.
  final Map<_Field, String> _chosen = {};
  DateTime? _date;
  TimeOfDay? _time;
  String _city = '';
  String _tournamentId = '';
  bool _byWhatsApp = false;
  bool _sending = false;

  List<String> _myTeams = const [];
  List<Tournament> _myTournaments = const [];
  bool _asked = false;

  LookingKind get _kind => widget.kind;

  List<_Field> get _fields => switch (_kind) {
    LookingKind.match => const [
      _Field.team,
      _Field.date,
      _Field.ball,
      _Field.overs,
      _Field.ground,
      _Field.groundName,
    ],
    LookingKind.team => const [
      _Field.role,
      _Field.days,
      _Field.ball,
      _Field.ground,
    ],
    LookingKind.player => const [
      _Field.team,
      _Field.role,
      _Field.date,
      _Field.ball,
      _Field.ground,
      _Field.groundName,
    ],
    LookingKind.tournament => const [
      _Field.team,
      _Field.days,
      _Field.ball,
      _Field.ground,
    ],
    LookingKind.teams => const [
      _Field.tournament,
      _Field.date,
      _Field.ball,
      _Field.ground,
      _Field.groundName,
      _Field.teams,
      _Field.format,
      _Field.timings,
      _Field.days,
      _Field.prize,
    ],
    LookingKind.ground => const [
      _Field.purpose,
      _Field.date,
      _Field.ball,
      _Field.ground,
    ],
    _ => const [
      _Field.purpose,
      _Field.date,
      _Field.ball,
      _Field.ground,
      _Field.groundName,
    ],
  };

  List<TextEditingController> get _texts => [
    _team,
    _style,
    _groundName,
    _tournament,
    _prize,
    _overs,
    _totalTeams,
    _neededTeams,
    _note,
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _loadOwn();
  }

  @override
  void dispose() {
    for (final text in _texts) {
      text.dispose();
    }
    super.dispose();
  }

  /// This person's teams and tournaments, to fill in with one tap.
  Future<void> _loadOwn() async {
    final app = AppScope.of(context);
    try {
      if (_fields.contains(_Field.team)) {
        if (TeamAccess.roles.value == null) {
          await TeamAccess.refresh(app.repository.client);
        }
        final teams = await app.repository.getTeams();
        if (mounted) {
          setState(
            () => _myTeams = [
              for (final team in teams)
                if (TeamAccess.isMember(team.id)) team.name,
            ].take(6).toList(),
          );
        }
      }
      if (_fields.contains(_Field.tournament)) {
        final api = widget.tournaments ?? TournamentApi();
        final page = await withV1AuthRetry(
          app,
          (token) => api.browse(token: token, filter: 'your'),
        );
        if (mounted) {
          setState(
            () => _myTournaments = [
              for (final item in page.items)
                if (item.canManage && item.status != 'past') item.tournament,
            ].take(6).toList(),
          );
        }
      }
    } catch (_) {
      // Only a shortcut: everything can be typed.
    }
  }

  void _useTournament(Tournament cup) => setState(() {
    _tournamentId = cup.id;
    _tournament.text = cup.name;
    if (cup.city.isNotEmpty) _city = cup.city;
    if (cup.ground.isNotEmpty) _groundName.text = cup.ground;
    for (final MapEntry(:key, :value) in lookingBalls.entries) {
      if (value.toLowerCase() == cup.ballType.toLowerCase()) {
        _chosen[_Field.ball] = key;
      }
    }
    final start = cup.startDate;
    if (start != null && !start.isBefore(DateUtils.dateOnly(DateTime.now()))) {
      _date = start;
    }
  });

  Future<void> _pickDate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final today = DateUtils.dateOnly(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      builder: flowChildTheme,
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _pickTime() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final time = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 7, minute: 0),
      builder: flowChildTheme,
    );
    if (time != null && mounted) setState(() => _time = time);
  }

  Future<void> _pickCity() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CityPickerScreen(selected: _city.isEmpty ? null : _city),
      ),
    );
    if (city != null && mounted) setState(() => _city = city);
  }

  /// The first thing that is still missing.
  String? get _missing {
    final fields = _fields;
    if (fields.contains(_Field.tournament) && _tournament.text.trim().isEmpty) {
      return 'Write the name of the tournament';
    }
    if (_kind == LookingKind.match && _team.text.trim().isEmpty) {
      return 'Write the name of your team';
    }
    for (final (field, text) in const [
      (_Field.purpose, 'Choose: match or tournament'),
      (_Field.role, 'Choose the playing role'),
    ]) {
      if (fields.contains(field) && _chosen[field] == null) return text;
    }
    // A team can need a player for the whole season.
    if (fields.contains(_Field.date) &&
        _date == null &&
        _kind != LookingKind.player) {
      return 'Choose the date';
    }
    final total = int.tryParse(_totalTeams.text);
    final needed = int.tryParse(_neededTeams.text);
    for (final n in [total, needed]) {
      if (n != null && (n < 1 || n > 256)) return 'Up to 256 teams are possible';
    }
    if (total != null && needed != null && needed > total) {
      return 'More teams needed than there are in all';
    }
    if (_city.isEmpty) return 'Choose the city';
    return null;
  }

  LookingPost get _post {
    final app = AppScope.of(context);
    String two(int n) => '$n'.padLeft(2, '0');
    int? number(TextEditingController text) => switch (int.tryParse(text.text)) {
      final n? when n > 0 => n,
      _ => null,
    };
    return LookingPost(
      id: '',
      kind: _kind,
      author: app.userName.isEmpty ? 'Player' : app.userName,
      authorId: app.userId,
      avatarUrl: app.avatarUrl,
      city: _city,
      byWhatsApp: _byWhatsApp,
      createdAt: DateTime.now(),
      details: LookingDetails(
        team: _team.text.trim(),
        groundName: _groundName.text.trim(),
        tournamentName: _tournament.text.trim(),
        tournamentId: _tournamentId,
        prize: _prize.text.trim(),
        style: _style.text.trim(),
        ball: _chosen[_Field.ball],
        ground: _chosen[_Field.ground],
        days: _chosen[_Field.days],
        format: _chosen[_Field.format],
        timings: _chosen[_Field.timings],
        role: _chosen[_Field.role],
        purpose: _chosen[_Field.purpose],
        totalTeams: number(_totalTeams),
        neededTeams: number(_neededTeams),
        overs: number(_overs),
        date: _date,
        time: _time == null ? '' : '${two(_time!.hour)}:${two(_time!.minute)}',
      ),
    );
  }

  Future<void> _send() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_missing case final missing?) {
      flowWarn(context, missing);
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.api.create(_post, note: _note.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      flowWarn(context, friendlyError(error, 'Could not post. Try again.'));
    }
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      backgroundColor: flowBg,
      appBar: FlowAppBar(
        title: _kind == LookingKind.teams
            ? 'Teams for a tournament'
            : _kind.title,
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: FlowBottomCta(label: 'Post', loading: _sending, onPressed: _send),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: [
          for (final field in _fields) ..._field(field),
          FlowUnderlineTap(label: 'City *', value: _city, onTap: _pickCity),
          const SizedBox(height: 26),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 5,
            maxLength: 400,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Anything else? For example the timing or the fee.',
              counterText: '',
            ),
          ),
          const SizedBox(height: 26),
          ..._contact(),
          const SizedBox(height: 26),
          const FlowSectionTitle('People will see'),
          const SizedBox(height: 12),
          LookingCard(post: _post),
        ],
      ),
    ),
  );

  List<Widget> _contact() => [
    const FlowSectionTitle('How can people reach you?'),
    const SizedBox(height: 12),
    Wrap(
      spacing: 9,
      runSpacing: 9,
      children: [
        for (final (label, whatsApp) in const [
          ('Message in ActiScore', false),
          ('WhatsApp', true),
        ])
          FlowChoiceChip(
            label: label,
            selected: _byWhatsApp == whatsApp,
            onTap: () => setState(() => _byWhatsApp = whatsApp),
          ),
      ],
    ),
    const SizedBox(height: 10),
    FlowSmallPrint(
      _byWhatsApp
          ? 'Signed-in people who tap Contact get the phone number of your '
                'account.'
          : 'Nobody sees your phone number. You accept a message before the '
                'chat starts.',
    ),
  ];

  List<Widget> _field(_Field field) => switch (field) {
    _Field.tournament => [
      _text(
        'Name of the tournament *',
        _tournament,
        60,
        // Another name is not the tournament that was tapped.
        onChanged: () => _tournamentId = '',
      ),
      if (_myTournaments.isNotEmpty) ...[
        const SizedBox(height: 11),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            for (final cup in _myTournaments)
              FlowChoiceChip(
                small: true,
                label: cup.name,
                selected: _tournamentId == cup.id,
                onTap: () => _useTournament(cup),
              ),
          ],
        ),
      ],
      const SizedBox(height: 26),
    ],
    _Field.team => [
      _text(
        _kind == LookingKind.match ? 'Your team *' : 'Your team',
        _team,
        60,
      ),
      if (_myTeams.isNotEmpty) ...[
        const SizedBox(height: 11),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            for (final name in _myTeams)
              FlowChoiceChip(
                small: true,
                label: name,
                selected: _team.text == name,
                onTap: () => setState(() => _team.text = name),
              ),
          ],
        ),
      ],
      const SizedBox(height: 26),
    ],
    _Field.purpose => _choice('What for? *', field, lookingPurposes),
    _Field.role => [
      ..._choice('Playing role *', field, lookingRoles),
      _text('Style, e.g. left-arm spin', _style, 40),
      const SizedBox(height: 26),
    ],
    _Field.date => [
      Row(
        spacing: 18,
        children: [
          Expanded(
            flex: 3,
            child: FlowUnderlineTap(
              label: switch (_kind) {
                LookingKind.player => 'Date',
                LookingKind.teams => 'Starts on *',
                _ => 'Date *',
              },
              value: LookingDetails(date: _date).when,
              onTap: _pickDate,
            ),
          ),
          Expanded(
            flex: 2,
            child: FlowUnderlineTap(
              label: 'Time',
              value: _time?.format(context) ?? '',
              onTap: _pickTime,
            ),
          ),
        ],
      ),
      const SizedBox(height: 26),
    ],
    _Field.days => _choice('Which days?', field, lookingDays),
    _Field.ball => _choice('Ball', field, lookingBalls),
    _Field.ground => _choice('Ground', field, lookingGrounds),
    _Field.format => _choice('Format', field, lookingFormats),
    _Field.timings => _choice('Match timings', field, lookingTimings),
    _Field.overs => [
      FlowUnderlineField(
        label: 'Overs',
        controller: _overs,
        maxDigits: 3,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 26),
    ],
    _Field.groundName => [
      _text('Name of the ground', _groundName, 80),
      const SizedBox(height: 26),
    ],
    _Field.teams => [
      Row(
        spacing: 18,
        children: [
          for (final (label, text) in [
            ('Teams in all', _totalTeams),
            ('Teams needed', _neededTeams),
          ])
            Expanded(
              child: FlowUnderlineField(
                label: label,
                controller: text,
                maxDigits: 3,
                onChanged: (_) => setState(() {}),
              ),
            ),
        ],
      ),
      const SizedBox(height: 26),
    ],
    _Field.prize => [
      _text('Winning prize', _prize, 60),
      const SizedBox(height: 26),
    ],
  };

  List<Widget> _choice(
    String title,
    _Field field,
    Map<String, String> choices,
  ) => [
    FlowSectionTitle(title),
    const SizedBox(height: 11),
    Wrap(
      spacing: 9,
      runSpacing: 9,
      children: [
        for (final MapEntry(key: id, value: label) in choices.entries)
          FlowChoiceChip(
            label: label,
            selected: _chosen[field] == id,
            // A second tap takes the choice back.
            onTap: () => setState(
              () => _chosen[field] == id
                  ? _chosen.remove(field)
                  : _chosen[field] = id,
            ),
          ),
      ],
    ),
    const SizedBox(height: 26),
  ];

  Widget _text(
    String label,
    TextEditingController text,
    int max, {
    VoidCallback? onChanged,
  }) => TextField(
    controller: text,
    inputFormatters: [LengthLimitingTextInputFormatter(max)],
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.done,
    onChanged: (_) => setState(() => onChanged?.call()),
    cursorColor: flowTeal,
    style: const TextStyle(fontSize: 15, height: 1.35),
    decoration: flowLineDecoration(label),
  );
}
