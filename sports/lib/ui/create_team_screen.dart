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
import 'picture_picker.dart';
import 'start_match_shared.dart';
import 'team_detail_screen.dart';
import 'team_members_screen.dart' show teamInviteText;
import 'theme.dart';

/// "Create your team": what the team is for, then its details. Ends on the
/// page of the new team.
class CreateTeamScreen extends StatefulWidget {
  const CreateTeamScreen({
    super.key,
    this.tournaments,
    this.pickContact = pickPhoneContact,
    this.openLink = openOutside,
  });

  final TournamentApi? tournaments;
  final Future<PickedContact?> Function() pickContact;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<CreateTeamScreen> createState() => _CreateTeamScreenState();
}

class _CreateTeamScreenState extends State<CreateTeamScreen> {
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

  late final _tournamentApi = widget.tournaments ?? TournamentApi();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _captain = TextEditingController();

  /// Null until the server has answered.
  List<Tournament>? _tournaments;
  String? _tournamentsError;
  bool _started = false;

  bool _details = false;
  bool _forTournament = true;
  Tournament? _tournament;

  String _logoUrl = '';
  String _city = '';
  bool _captainMayAdd = true;
  bool _addMe = false;
  bool _saving = false;
  String? _nameError;
  String? _cityError;
  String? _phoneError;
  String? _captainError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_loadTournaments());
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _captain.dispose();
    super.dispose();
  }

  Future<void> _loadTournaments() async {
    final token = AppScope.of(context).session?.token;
    setState(() {
      _tournaments = null;
      _tournamentsError = null;
    });
    var found = <Tournament>[];
    String? error;
    try {
      if (token != null) {
        found = [
          for (final tournament in await _tournamentApi.list(token))
            if (tournament.canAddTeams) tournament,
        ];
      }
    } catch (failure) {
      error = friendlyError(failure, 'Your tournaments could not be loaded.');
    }
    if (!mounted) return;
    setState(() {
      _tournaments = found;
      _tournamentsError = error;
      // Nothing to choose from: most people are here for a team of their own.
      if (found.isEmpty && error == null) _forTournament = false;
      if (found.length == 1) _tournament = found.single;
    });
  }

  void _next() {
    if (_forTournament && _tournament == null) {
      _snack('Select a tournament, or choose Individual.');
      return;
    }
    setState(() {
      _details = true;
      if (_city.isEmpty && _forTournament) {
        _city = _tournament!.city;
      }
    });
  }

  void _back() {
    if (_saving) return;
    if (_details) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _details = false);
    } else {
      Navigator.of(context).pop();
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
    setState(() => _saving = true);
    final app = AppScope.of(context);
    final token = app.session?.token;
    final navigator = Navigator.of(context);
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
      if (_forTournament && token != null) {
        await _tournamentApi.enterNewTeam(
          token,
          _tournament!.id,
          teamId: team.id,
          name: team.name,
        );
      }
      if (link != null && mounted) await _offerInvitation(team, captain!, link);
      if (!mounted) return;
      unawaited(
        navigator.pushReplacement(
          MaterialPageRoute<void>(builder: (_) => TeamDetailScreen(team: team)),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(
        TeamAccess.isMember(team.id)
            // The team is there; only the tournament said no.
            ? 'The team is saved, but it is not in ${_tournament?.name ?? 'the tournament'} yet: ${friendlyError(error)}'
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
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text('${team.name} is ready'),
        content: Text(
          'Send ${captain.name} the invitation. '
          '${_captainMayAdd ? 'After opening the link they can add players.' : 'After opening the link they are in the team.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Later'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Send on WhatsApp'),
          ),
        ],
      ),
    );
    if (send != true || !mounted) return;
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

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: PopScope(
      canPop: !_details && !_saving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 0,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _back,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: const Text(
            'Create your team',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        body: _details ? _form() : _types(),
        bottomNavigationBar: _details
            ? null
            : FlowBottomCta(
                label: 'Next',
                onPressed: _forTournament && _tournament == null ? null : _next,
              ),
      ),
    ),
  );

  // ------------------------------------------------------ what the team is for
  Widget _types() {
    final tournaments = _tournaments;
    return ListView(
      key: const PageStorageKey('types'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      children: [
        const FlowSectionTitle('Select type of match'),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _TypeCard(
                icon: Icons.emoji_events_outlined,
                label: 'Tournament',
                selected: _forTournament,
                onTap: () => setState(() => _forTournament = true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _TypeCard(
                icon: Icons.sports_cricket_outlined,
                label: 'Individual',
                selected: !_forTournament,
                onTap: () => setState(() => _forTournament = false),
              ),
            ),
          ],
        ),
        if (_forTournament) ...[
          const SizedBox(height: 22),
          const FlowSectionTitle('Select tournament'),
          const SizedBox(height: 10),
          if (tournaments == null)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_tournamentsError != null) ...[
            Text(
              _tournamentsError!,
              style: TextStyle(color: flowMuted, fontSize: 13),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _loadTournaments,
                child: const Text('Try again'),
              ),
            ),
          ] else if (tournaments.isEmpty)
            Text(
              'You do not organise a running tournament. Choose Individual to '
              'create a team of your own.',
              style: TextStyle(color: flowMuted, fontSize: 13, height: 1.45),
            )
          else
            for (final tournament in tournaments)
              _TournamentRow(
                tournament: tournament,
                selected: tournament.id == _tournament?.id,
                onTap: () => setState(() => _tournament = tournament),
              ),
        ],
      ],
    );
  }

  // ------------------------------------------------------------------ details
  Widget _form() => ListView(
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

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: flowSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: selected ? flowTeal : flowLine,
          width: selected ? 1.6 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
          child: Column(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: selected
                    ? AppColors.neon
                    : Appearance.palette.isDark
                    ? Colors.white
                    : flowSurfaceHigh,
                child: Icon(
                  selected ? Icons.check_rounded : icon,
                  size: 30,
                  color: selected ? AppColors.onNeon : const Color(0xFF262A2C),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TournamentRow extends StatelessWidget {
  const _TournamentRow({
    required this.tournament,
    required this.selected,
    required this.onTap,
  });

  final Tournament tournament;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cup = ColoredBox(
      color: flowSurfaceHigh,
      child: Icon(Icons.emoji_events_outlined, size: 22, color: flowMuted),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: flowSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(
              color: selected ? flowTeal : flowLine,
              width: selected ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 46,
                      child: selected
                          ? ColoredBox(
                              color: AppColors.neon,
                              child: Icon(
                                Icons.check_rounded,
                                color: AppColors.onNeon,
                              ),
                            )
                          : tournament.logoUrl.isEmpty
                          ? cup
                          : Image.network(
                              tournament.logoUrl,
                              fit: BoxFit.cover,
                              cacheWidth: 160,
                              errorBuilder: (_, _, _) => cup,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tournament.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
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
