import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../data/contact_player.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/picture_api.dart';
import '../data/team_access.dart';
import '../data/tournament_api.dart';
import '../state/app_state.dart';
import 'city_picker_screen.dart';
import 'contact_players_screen.dart';
import 'flow_widgets.dart';
import 'picture_picker.dart';
import 'start_match_shared.dart';
import 'team_members_screen.dart' show teamInviteText;
import 'theme.dart';

/// Logo, name, city and captain of a new team, and the button that saves it.
class NewTeamForm extends StatefulWidget {
  const NewTeamForm({
    super.key,
    required this.tournaments,
    required this.onDone,
    this.tournament,
    this.onBusy,
    this.pickContact = pickPhoneContact,
    this.openLink = openOutside,
  });

  final TournamentApi tournaments;

  /// The new team is entered here.
  final Tournament? tournament;

  /// The team is saved.
  final ValueChanged<Team> onDone;

  /// Nobody should leave while the team is being saved.
  final ValueChanged<bool>? onBusy;
  final Future<PickedContact?> Function() pickContact;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<NewTeamForm> createState() => _NewTeamFormState();
}

class _NewTeamFormState extends State<NewTeamForm>
    with AutomaticKeepAliveClientMixin {
  /// What was typed stays while somebody looks at the other teams.
  @override
  bool get wantKeepAlive => true;

  static const _colors = [
    0xFF0B6B3A,
    0xFF1F6FEB,
    0xFFB3261E,
    0xFF7B1FA2,
    0xFFEF6C00,
    0xFF00838F,
    0xFF37474F,
    0xFF8D6E63,
  ];

  // Chosen once, so trying again after a lost answer adds nothing twice.
  final _teamId = const Uuid().v4();
  final _captainId = const Uuid().v4();
  final _myPlayerId = const Uuid().v4();

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _captain = TextEditingController();

  String _logoUrl = '';
  late String _city = widget.tournament?.city ?? '';
  bool _captainMayAdd = true;
  bool _addMe = false;
  bool _saving = false;
  String? _nameError;
  String? _cityError;
  String? _phoneError;
  String? _captainError;

  @override
  void didUpdateWidget(NewTeamForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_city.isEmpty) _city = widget.tournament?.city ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _captain.dispose();
    super.dispose();
  }

  void _busy(bool busy) {
    setState(() => _saving = busy);
    widget.onBusy?.call(busy);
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
        builder: (_) =>
            CityPickerScreen(selected: _city.isEmpty ? null : _city),
      ),
    );
    if (city == null || !mounted) return;
    setState(() {
      _city = city;
      _cityError = null;
    });
  }

  Future<void> _fromContacts() async {
    final PickedContact? contact;
    try {
      contact = await widget.pickContact();
    } catch (_) {
      if (mounted) {
        _snack('Your contacts could not be opened. Type the number.');
      }
      return;
    }
    if (contact == null || !mounted) return;
    final number = contact.numbers.length > 1
        ? await chooseNumber(context, contact)
        : contact.numbers.firstOrNull;
    if (number == null || !mounted) return;
    setState(() {
      _phone.text = number;
      _phoneError = null;
      if (contact!.name.isNotEmpty) {
        _captain.text = contact.name;
        _captainError = null;
      }
    });
  }

  bool get _hasPhone => _phone.text.trim().isNotEmpty;

  /// Says what is missing beside each field. True when the form is complete.
  bool _check() {
    final name = _name.text.trim();
    final captain = _captain.text.trim();
    setState(() {
      _nameError = name.length < 2 ? 'Enter the team name.' : null;
      _cityError = _city.isEmpty ? 'Select the city or town.' : null;
      _phoneError = _hasPhone && phoneE164(_phone.text) == null
          ? 'Enter a complete phone number.'
          : null;
      _captainError = captain.isEmpty
          ? (_hasPhone ? 'Enter the captain\'s name.' : null)
          : RegExp(r'\p{L}', unicode: true).hasMatch(captain)
          ? null
          : 'Enter a name with letters, not only numbers.';
    });
    return [
      _nameError,
      _cityError,
      _phoneError,
      _captainError,
    ].every((error) => error == null);
  }

  Future<void> _addTeam() async {
    if (_saving || !_check()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _busy(true);
    final app = AppScope.of(context);
    final token = app.session?.token;
    final name = _name.text.trim();
    final team = Team(
      id: _teamId,
      name: name,
      shortName: flowShortName(name),
      colorValue:
          _colors[_teamId.codeUnits.fold(0, (a, b) => a + b) % _colors.length],
      createdAt: DateTime.now(),
      city: _city,
      logoUrl: _logoUrl,
    );
    final captain = _captain.text.trim().isEmpty
        ? null
        : ContactPlayer(
            id: _captainId,
            name: _captain.text.trim(),
            phone: _hasPhone ? phoneE164(_phone.text) : null,
          );
    try {
      // Added on an earlier try: then only what was changed since is sent.
      final again = TeamAccess.isMember(team.id);
      final link = await app.repository.createTeam(
        team,
        captain: captain,
        captainMayAdd: _captainMayAdd,
        myPlayerId: _addMe ? _myPlayerId : null,
      );
      if (again) {
        await app.repository.upsertTeam(
          team.copyWith(captainId: () => captain?.id),
        );
      }
      final phone = captain?.phone;
      if (phone != null) await PlayerPhones.saveNumbers({captain!.id: phone});
      final tournament = widget.tournament;
      if (tournament != null && token != null) {
        await widget.tournaments.enterNewTeam(
          token,
          tournament.id,
          teamId: team.id,
          name: team.name,
        );
      }
      if (link != null && mounted) await _offerInvitation(team, captain!, link);
      if (!mounted) return;
      widget.onDone(team.copyWith(captainId: () => captain?.id));
    } catch (error) {
      if (!mounted) return;
      _busy(false);
      _snack(
        TeamAccess.isMember(team.id)
            // The team is there; only the tournament said no.
            ? 'The team is saved, but it is not in ${widget.tournament?.name ?? 'the tournament'} yet: ${friendlyError(error)}'
            : friendlyError(error),
      );
    }
  }

  /// The captain joins with their own account through a link.
  Future<void> _offerInvitation(
    Team team,
    ContactPlayer captain,
    String link,
  ) async {
    final send = await flowAsk(
      context,
      title: '${team.name} is ready',
      text:
          'Send ${captain.name} the invitation. '
          '${_captainMayAdd ? 'After opening the link they can add players.' : 'After opening the link they are in the team.'}',
      no: 'Later',
      yes: 'Send on WhatsApp',
    );
    if (!send || !mounted) return;
    await shareWithPlayer(
      context,
      phone: captain.phone,
      name: captain.name,
      text: teamInviteText(
        team.name,
        _captainMayAdd ? 'captain' : 'player',
        link,
      ),
      open: widget.openLink,
    );
  }

  void _snack(String message) => flowWarn(context, message);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
    key: const PageStorageKey('details'),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
    children: [
      Material(
        color: flowSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: flowLine),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
          child: Column(
            children: [
              TeamLogoButton(url: _logoUrl, onTap: _pickLogo),
              const SizedBox(height: 18),
              TextField(
                controller: _name,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: _box('Team name*', _nameError),
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: _pickCity,
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  isEmpty: _city.isEmpty,
                  decoration: _box('City / town*', _cityError),
                  child: _city.isEmpty ? null : Text(_city),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 15, right: 8),
                    child: Text('+91'),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      maxLength: 20,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[0-9+\-() ]'),
                        ),
                      ],
                      decoration: _box(
                        'Team captain/coordinator number',
                        _phoneError,
                      ),
                      onChanged: (_) => setState(() => _phoneError = null),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Choose from contacts',
                    onPressed: _fromContacts,
                    icon: Icon(Icons.contacts_outlined, color: flowTeal),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _captain,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: _box(
                  _hasPhone
                      ? 'Team captain name*'
                      : 'Team captain name (optional)',
                  _captainError,
                ),
                onChanged: (_) {
                  if (_captainError != null) {
                    setState(() => _captainError = null);
                  }
                },
              ),
              if (_hasPhone)
                _Tick(
                  label: 'Let the captain add team players.',
                  value: _captainMayAdd,
                  onChanged: (value) => setState(() => _captainMayAdd = value),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 6),
      _Tick(
        label: 'Add yourself in the team',
        value: _addMe,
        onChanged: (value) => setState(() => _addMe = value),
      ),
      const SizedBox(height: 14),
      FilledButton(
        onPressed: _saving ? null : _addTeam,
        child: Text(_saving ? 'Adding team…' : 'Add team'),
      ),
    ],
    );
  }

  static InputDecoration _box(String label, String? error) => InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: flowMuted, fontSize: 13.5),
    fillColor: flowBg,
    counterText: '',
    errorText: error,
    errorMaxLines: 2,
  );
}

/// The round "Add photo" of a team.
class TeamLogoButton extends StatelessWidget {
  const TeamLogoButton({super.key, required this.url, required this.onTap});

  final String url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final empty = ColoredBox(
      color: flowSurfaceHigh,
      child: Icon(Icons.shield_outlined, size: 46, color: flowMuted),
    );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 104,
                      child: url.isEmpty
                          ? empty
                          : Image.network(
                              url,
                              fit: BoxFit.cover,
                              cacheWidth: 360,
                              errorBuilder: (_, _, _) => empty,
                            ),
                    ),
                  ),
                  Positioned(
                    right: -2,
                    bottom: 2,
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: AppColors.neon,
                      child: Icon(
                        Icons.photo_camera_outlined,
                        size: 17,
                        color: AppColors.onNeon,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                url.isEmpty ? 'Add photo' : 'Change photo',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small tick box with its label beside it.
class _Tick extends StatelessWidget {
  const _Tick({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    value: value,
    onChanged: (value) => onChanged(value ?? false),
    title: Text(label, style: const TextStyle(fontSize: 13.5)),
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    dense: true,
    visualDensity: VisualDensity.compact,
  );
}
