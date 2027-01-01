import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../data/contact_player.dart';
import '../data/models.dart';
import 'contact_players_screen.dart'
    show PickedContact, chooseNumber, pickPhoneContact;
import 'flow_widgets.dart';
import 'start_match_shared.dart';
import 'theme.dart';

/// Role code to the people chosen for it, in order: 1st umpire, 2nd umpire.
typedef ChosenOfficials = Map<String, List<RemoteOfficial>>;

/// What the server wants to hear about [chosen].
List<Map<String, Object?>> officialsToSend(ChosenOfficials chosen) => [
  for (final MapEntry(key: role, value: people) in chosen.entries)
    for (final person in people) {'officialId': person.id, 'role': role},
];

/// Umpires, scorers, commentators, referee and streamer of a match. Answers
/// who was chosen, or null when somebody went back.
class MatchOfficialsScreen extends StatefulWidget {
  const MatchOfficialsScreen({
    super.key,
    this.chosen = const {},
    this.there = const [],
  });

  final ChosenOfficials chosen;

  /// Who works at this match already: role and name.
  final List<({String role, String name})> there;

  @override
  State<MatchOfficialsScreen> createState() => _MatchOfficialsScreenState();
}

class _MatchOfficialsScreenState extends State<MatchOfficialsScreen> {
  static const _groups = [
    ('Select umpires', MatchOfficialRole.umpire, 4, 'umpires'),
    ('Select scorers', MatchOfficialRole.scorer, 2, 'scorers'),
    ('Select commentators', MatchOfficialRole.commentator, 2, 'others'),
  ];
  static const _others = [
    (MatchOfficialRole.referee, 'Match referee', 'referee'),
    (MatchOfficialRole.streamOperator, 'Livestreamer', 'live_streamer'),
  ];
  static const _places = ['1st', '2nd', '3rd', '4th'];

  late final ChosenOfficials _chosen = {
    for (final entry in widget.chosen.entries) entry.key: [...entry.value],
  };
  Future<List<RemoteOfficial>>? _all;

  /// Added here; they may not be in the list of the server yet.
  final List<RemoteOfficial> _fresh = [];

  Future<List<RemoteOfficial>> _load() async {
    final found = await (_all ??= ApiClient().officials());
    return [
      ..._fresh,
      for (final person in found)
        if (_fresh.every((own) => own.id != person.id)) person,
    ];
  }

  Future<void> _pick(MatchOfficialRole role) async {
    final people = _chosen.putIfAbsent(role.code, () => []);
    final person = await Navigator.of(context).push<RemoteOfficial>(
      MaterialPageRoute(
        builder: (_) => AddOfficialScreen(
          role: role,
          load: _load,
          taken: {for (final person in people) person.id},
        ),
      ),
    );
    if (person == null || !mounted) return;
    final known = (await _load()).any((one) => one.id == person.id);
    if (!mounted) return;
    setState(() {
      if (!known) _fresh.insert(0, person);
      if (people.every((one) => one.id != person.id)) people.add(person);
    });
  }

  /// One place: the drawing of the job, or who does it.
  Widget _place(
    MatchOfficialRole role,
    int place,
    String label,
    String icon,
    double width,
  ) {
    final people = _chosen[role.code] ?? const <RemoteOfficial>[];
    final person = place < people.length ? people[place] : null;
    return Semantics(
      button: person == null,
      child: Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: flowSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: person == null ? flowLine : flowTeal,
            width: person == null ? 1 : 1.4,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('official-${role.code}-$place'),
            onTap: person == null ? () => _pick(role) : null,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 10, 6, 11),
                  child: Column(
                    children: [
                      if (person == null)
                        FlowIconDisc(icon, size: width - 24)
                      else
                        Container(
                          width: width - 24,
                          height: width - 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.neonSoft,
                          ),
                          child: Text(
                            person.name.characters.firstOrNull?.toUpperCase() ??
                                '?',
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              color: flowTeal,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      // Two lines of a name need no more room than one of
                      // "1st": the cards of a row are equally high.
                      SizedBox(
                        height: MediaQuery.textScalerOf(context).scale(31),
                        child: Center(
                          child: Text(
                            person?.name ?? label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.2,
                              fontWeight: person == null
                                  ? FontWeight.w600
                                  : FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (person != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Tooltip(
                      message: 'Remove ${person.name}',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () =>
                            setState(() => _chosen[role.code]!.remove(person)),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: flowSurfaceHigh,
                              shape: BoxShape.circle,
                              border: Border.all(color: flowLine),
                            ),
                            child: const Icon(Icons.close_rounded, size: 14),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _group(String title, List<Widget> places) => Padding(
    padding: const EdgeInsets.only(bottom: 26),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FlowSectionTitle(title),
        ),
        const SizedBox(height: 11),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final (i, place) in places.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                place,
              ],
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Three and the edge of the fourth: more of them are to the side.
    final width = ((MediaQuery.sizeOf(context).width - 62) / 3).clamp(
      84.0,
      122.0,
    );
    return FlowTheme(
      child: Scaffold(
        appBar: const FlowAppBar(title: 'Match officials'),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 20),
          children: [
            if (widget.there.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: FlowNotice(
                  icon: Icons.badge_outlined,
                  text:
                      'At this match already: ${[for (final one in widget.there) '${one.name} (${MatchOfficialRole.fromCode(one.role).label.toLowerCase()})'].join(', ')}.',
                ),
              ),
            for (final (title, role, places, icon) in _groups)
              _group(title, [
                for (var i = 0; i < places; i++)
                  _place(role, i, _places[i], icon, width),
              ]),
            _group('Others', [
              for (final (role, label, icon) in _others)
                _place(role, 0, label, icon, width),
            ]),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: FlowSmallPrint(
                '*Everybody you choose gets the match details on WhatsApp.',
              ),
            ),
          ],
        ),
        bottomNavigationBar: FlowSplitBar(
          label: 'Done',
          onPressed: () => Navigator.pop(context, {
            for (final entry in _chosen.entries)
              if (entry.value.isNotEmpty) entry.key: entry.value,
          }),
        ),
      ),
    );
  }
}

/// "Add Umpire": finds somebody by the phone number or takes a new number.
/// Answers the person.
class AddOfficialScreen extends StatefulWidget {
  const AddOfficialScreen({
    super.key,
    required this.role,
    required this.load,
    required this.taken,
    this.pickContact = pickPhoneContact,
  });

  final MatchOfficialRole role;
  final Future<List<RemoteOfficial>> Function() load;

  /// Official ids that are chosen for this job already.
  final Set<String> taken;
  final Future<PickedContact?> Function() pickContact;

  static String nameOf(MatchOfficialRole role) =>
      role == MatchOfficialRole.streamOperator ? 'Livestreamer' : role.label;

  @override
  State<AddOfficialScreen> createState() => _AddOfficialScreenState();
}

class _AddOfficialScreenState extends State<AddOfficialScreen> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  List<RemoteOfficial>? _people;
  String? _phoneError;
  String? _nameError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.load().then((people) {
      if (mounted) setState(() => _people = people);
    });
  }

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  String get _digits => _phone.text.replaceAll(RegExp(r'\D'), '');

  /// The complete number; an Indian one has ten digits after "+91".
  String? get _number {
    final full = phoneE164(_phone.text);
    if (full == null || _phone.text.trim().startsWith('+')) return full;
    return full.startsWith('+91') && full.length == 13 ? full : null;
  }

  /// Who was saved before with the digits typed so far.
  List<RemoteOfficial> get _found {
    final digits = _digits;
    final number = _number?.substring(1);
    final seen = <String>{};
    bool same(RemoteOfficial person) => person.role == widget.role.code;
    return [
      // Who did this job before comes first.
      for (final person in [
        ...?_people?.where(same),
        ...?_people?.where((person) => !same(person)),
      ])
        if (digits.isEmpty ||
            person.phone.contains(digits) ||
            number != null && person.phone.replaceAll('+', '') == number)
          // Somebody who did two jobs before is there twice.
          if (seen.add('${person.name.toLowerCase()} ${person.phone}')) person,
    ];
  }

  /// The number is complete and nobody here has it.
  bool get _isNew => _number != null && _found.isEmpty;

  Future<void> _fromContacts() async {
    final PickedContact? contact;
    try {
      contact = await widget.pickContact();
    } catch (_) {
      if (mounted) {
        flowWarn(context, 'Your contacts could not be opened. Type the number.');
      }
      return;
    }
    if (contact == null || !mounted) return;
    final number = contact.numbers.length > 1
        ? await chooseNumber(context, contact)
        : contact.numbers.firstOrNull;
    if (number == null || !mounted) return;
    final full = phoneE164(number);
    setState(() {
      // "+91" stands in front of the field already.
      _phone.text = full != null && full.startsWith('+91')
          ? full.substring(3)
          : full ?? number;
      _phoneError = null;
      _nameError = null;
      _name.text = contact!.name;
    });
  }

  Future<void> _add() async {
    final number = _number;
    if (number == null) {
      setState(() => _phoneError = 'Enter mobile no.');
      return;
    }
    final found = _found;
    if (found.isNotEmpty) return Navigator.pop(context, found.first);
    final name = _name.text.trim();
    if (name.length < 2) {
      setState(() => _nameError = 'Enter name');
      _nameFocus.requestFocus();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    final created = await ApiClient().createOfficial(
      name: name,
      phone: number.substring(1),
      role: widget.role.code,
    );
    if (!mounted) return;
    if (created != null) return Navigator.pop(context, created);
    setState(() => _busy = false);
    flowWarn(context, 'Could not save the official. Check your connection.');
  }

  InputDecoration _pill({
    required String hint,
    String? error,
    Widget? prefix,
    Widget? suffix,
  }) {
    OutlineInputBorder line(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hint: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(hint, style: TextStyle(fontSize: 14, color: flowMuted)),
      ),
      errorText: error,
      counterText: '',
      prefixIcon: prefix,
      prefixIconConstraints: const BoxConstraints(minWidth: 56),
      suffixIcon: suffix,
      enabledBorder: line(flowLine),
      focusedBorder: line(flowTeal, 1.4),
    );
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Builder(
      builder: (context) {
        final people = _people;
        final found = _found;
        return Scaffold(
          appBar: FlowAppBar(
            title: 'Add ${AddOfficialScreen.nameOf(widget.role)}',
          ),
          body: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            children: [
              TextField(
                key: const Key('official-phone'),
                controller: _phone,
                autofocus: true,
                maxLength: 18,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d+\- ]')),
                ],
                style: const TextStyle(fontSize: 15),
                decoration: _pill(
                  hint: 'Search via phone number',
                  error: _phoneError,
                  prefix: _phone.text.startsWith('+')
                      ? const Icon(Icons.phone_outlined, size: 18)
                      : Center(
                          widthFactor: 1,
                          child: Text(
                            '+91',
                            style: TextStyle(fontSize: 13.5, color: flowText),
                          ),
                        ),
                  suffix: _phone.text.isEmpty
                      ? IconButton(
                          tooltip: 'Choose from contacts',
                          onPressed: _fromContacts,
                          icon: Icon(
                            Icons.contacts_outlined,
                            size: 21,
                            color: flowTeal,
                          ),
                        )
                      : IconButton(
                          tooltip: 'Clear',
                          onPressed: () => setState(() {
                            _phone.clear();
                            _name.clear();
                            _phoneError = null;
                            _nameError = null;
                          }),
                          icon: Icon(
                            Icons.cancel,
                            size: 18,
                            color: flowMuted,
                          ),
                        ),
                ),
                onChanged: (_) => setState(() => _phoneError = null),
                onSubmitted: (_) => _isNew ? _nameFocus.requestFocus() : _add(),
              ),
              if (_isNew && people != null) ...[
                const SizedBox(height: 20),
                FlowSmallPrint(
                  'This number is new here. Who is it?',
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('official-name'),
                  controller: _name,
                  focusNode: _nameFocus,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(fontSize: 15),
                  decoration: _pill(
                    hint: 'Name*',
                    error: _nameError,
                    prefix: const Icon(Icons.person_outline_rounded, size: 20),
                  ),
                  onChanged: (_) => setState(() => _nameError = null),
                  onSubmitted: (_) => _add(),
                ),
              ],
              if (people == null)
                const Padding(
                  padding: EdgeInsets.all(36),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (found.isNotEmpty) ...[
                const SizedBox(height: 24),
                FlowSectionTitle(
                  _digits.isEmpty ? 'Worked at a match before' : 'Found',
                ),
                const SizedBox(height: 10),
                for (final person in found)
                  FlowPlayerRow(
                    key: Key('official-person-${person.id}'),
                    id: person.id,
                    name: person.name,
                    note: AddOfficialScreen.nameOf(
                      MatchOfficialRole.fromCode(person.role),
                    ),
                    selected: widget.taken.contains(person.id),
                    onTap: () => Navigator.pop(context, person),
                  ),
              ],
            ],
          ),
          bottomNavigationBar: FlowSplitBar(
            label: 'Add',
            loading: _busy,
            onPressed: _add,
          ),
        );
      },
    ),
  );
}
