import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/contact_player.dart';
import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'team_members_screen.dart' show teamInviteText;

/// What the phone's own contact list gave back.
typedef PickedContact = ({String name, List<String> numbers});

/// Opens the contact list of the phone. The app sees only the one contact that
/// was tapped, so it needs no permission for the whole list.
Future<PickedContact?> pickPhoneContact() async {
  final contact = await FlutterNativeContactPicker().selectPhoneNumber();
  if (contact == null) return null;
  final chosen = contact.selectedPhoneNumber;
  return (
    name: contact.fullName?.trim() ?? '',
    numbers: chosen != null && chosen.isNotEmpty
        ? [chosen]
        : contact.phoneNumbers ?? const <String>[],
  );
}

/// Asks which number to use when a contact has more than one.
Future<String?> chooseNumber(BuildContext context, PickedContact contact) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Which number of ${contact.name}?',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            for (final number in contact.numbers)
              ListTile(
                leading: const Icon(Icons.phone_outlined),
                title: Text(number),
                onTap: () => Navigator.pop(sheetContext, number),
              ),
          ],
        ),
      ),
    );

Future<bool> openOutside(Uri link) =>
    launchUrl(link, mode: LaunchMode.externalApplication);

/// Test logins +91 10000 00001 to 00999: never a real phone, so never on WhatsApp.
bool isTestNumber(String phone) => RegExp(r'^\+911000000(?!000)\d{3}$').hasMatch(phone);

/// Opens WhatsApp with [text] ready to send to [phone]. Without a number, for
/// a test number, or without WhatsApp, the text is copied instead. Nothing is
/// sent by itself.
Future<void> shareWithPlayer(
  BuildContext context, {
  required String? phone,
  required String name,
  required String text,
  Future<bool> Function(Uri link) open = openOutside,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (phone != null && isTestNumber(phone)) {
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Test number, so the link was copied. Paste it on the other phone.',
          ),
        ),
      );
    return;
  }
  if (phone != null) {
    try {
      // Spaces as %20: a "+" would show up in the message on some phones.
      final link = Uri.parse(
        'https://wa.me/${phone.substring(1)}?text=${Uri.encodeComponent(text)}',
      );
      if (await open(link)) return;
    } catch (_) {
      // Copied below.
    }
  }
  await Clipboard.setData(ClipboardData(text: text));
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text('Link copied. Send it to $name.')));
}

enum _State { waiting, saving, added, present, failed }

class _Row {
  _Row(this.player);

  ContactPlayer player;
  _State state = _State.waiting;
  String error = '';

  bool get done => state == _State.added || state == _State.present;
}

/// Collects players from the phone's contacts or by typing, lets the captain
/// check them, and then adds them to the team.
class ContactPlayersScreen extends StatefulWidget {
  const ContactPlayersScreen({
    super.key,
    required this.teamId,
    required this.teamName,
    required this.squad,
    this.typeFirst = false,
    this.pick = pickPhoneContact,
    this.openLink = openOutside,
  });

  final String teamId;
  final String teamName;

  /// Players already in the team: id to name.
  final Map<String, String> squad;

  /// Opens the form to type a player, instead of the contact list.
  final bool typeFirst;
  final Future<PickedContact?> Function() pick;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<ContactPlayersScreen> createState() => _ContactPlayersScreenState();
}

class _ContactPlayersScreenState extends State<ContactPlayersScreen> {
  static const _atOnce = 3;

  final List<_Row> _rows = [];
  Map<String, String> _numbers = const {};
  bool _saving = false;
  bool _picking = false;
  bool _onlyThisNumber = false;
  String? _sharing;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final saved = await PlayerPhones.unsent(widget.teamId);
    final numbers = await PlayerPhones.numbers();
    if (!mounted) return;
    setState(() {
      _numbers = numbers;
      _rows.addAll(saved.map(_Row.new));
    });
    if (widget.typeFirst) {
      await _type();
    } else {
      await _pick();
    }
  }

  List<_Row> get _open => _rows.where((row) => !row.done).toList();

  Future<void> _keep() => PlayerPhones.saveUnsent(
    widget.teamId,
    [for (final row in _open) row.player],
  );

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _pick() async {
    if (_picking || _saving) return;
    setState(() => _picking = true);
    PickedContact? contact;
    var opened = true;
    try {
      contact = await widget.pick();
    } catch (_) {
      opened = false;
    }
    if (!mounted) return;
    setState(() => _picking = false);
    if (!opened) {
      _snack('Contacts could not be opened. Type the player here instead.');
      await _type();
      return;
    }
    if (contact == null) return;
    String? number;
    if (contact.numbers.length > 1) {
      number = await chooseNumber(context, contact);
      if (number == null || !mounted) return;
    } else {
      number = contact.numbers.firstOrNull;
    }
    final phone = number == null ? null : phoneE164(number);
    if (phone == null || contact.name.isEmpty) {
      await _type(
        name: contact.name,
        phone: number ?? '',
        note: number == null
            ? 'This contact has no phone number. Type it, or continue without one.'
            : phone == null
            ? 'This number is not complete. Correct it, or clear it.'
            : 'This contact has no name. Type the name of the player.',
      );
      return;
    }
    _add(ContactPlayer(name: contact.name, phone: phone));
  }

  Future<void> _type({
    _Row? row,
    String name = '',
    String phone = '',
    String? note,
  }) async {
    final player = await showModalBottomSheet<ContactPlayer>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        top: false,
        child: _PlayerForm(
          player: row?.player,
          name: name,
          phone: phone,
          note: note,
        ),
      ),
    );
    if (player == null || !mounted) return;
    if (row == null) {
      _add(player);
    } else {
      setState(() {
        row
          ..player = player
          ..state = _State.waiting;
      });
      _keep();
    }
  }

  void _add(ContactPlayer player) {
    setState(() => _rows.add(_Row(player)));
    _keep();
  }

  void _remove(_Row row) {
    setState(() => _rows.remove(row));
    _keep();
  }

  Future<void> _saveAll() async {
    if (_saving) return;
    final repository = AppScope.of(context).repository;
    final queue = _open;
    final workers = math.min(_atOnce, queue.length);
    setState(() => _saving = true);

    Future<void> work() async {
      while (queue.isNotEmpty) {
        final row = queue.removeAt(0);
        final player = row.player;
        _show(() => row.state = _State.saving);
        try {
          final added = await repository.addPlayer(
            Player(
              id: player.id,
              name: player.name,
              role: player.role,
              teamId: widget.teamId,
              createdAt: DateTime.now(),
            ),
          );
          _show(() => row.state = added ? _State.added : _State.present);
        } catch (error) {
          _show(() {
            row
              ..state = _State.failed
              ..error = friendlyError(error);
          });
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < workers; i++) work(),
    ]);
    final saved = {
      for (final row in _rows)
        if (row.done && row.player.phone != null)
          row.player.id: row.player.phone!,
    };
    await PlayerPhones.saveNumbers(saved);
    await _keep();
    _show(() {
      _numbers = {..._numbers, ...saved};
      _saving = false;
    });
  }

  /// The work goes on when the captain leaves this page.
  void _show(VoidCallback change) {
    if (mounted) {
      setState(change);
    } else {
      change();
    }
  }

  Future<void> _share(_Row row) async {
    if (_sharing != null) return;
    final player = row.player;
    setState(() => _sharing = player.id);
    try {
      final link = await TeamMembersApi(AppScope.of(context).repository.client)
          .invite(
            widget.teamId,
            'player',
            playerId: player.id,
            phone: _onlyThisNumber ? player.phone : null,
          );
      if (!mounted) return;
      await shareWithPlayer(
        context,
        phone: player.phone,
        name: player.name,
        text: teamInviteText(widget.teamName, 'player', link),
        open: widget.openLink,
      );
    } catch (error) {
      if (mounted) _snack(friendlyError(error));
    } finally {
      if (mounted) setState(() => _sharing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final open = _open.length;
    final failed = _rows.where((row) => row.state == _State.failed).length;
    final done = _rows.where((row) => row.done).toList();
    final small = TextStyle(
      fontSize: 11.5,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: Text('Add players to ${widget.teamName}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _picking || _saving ? null : _pick,
                  icon: const Icon(Icons.contacts_outlined, size: 18),
                  label: const Text('From contacts'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _picking || _saving ? null : _type,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Type a player'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Only names and roles are added to the team. Phone numbers stay on '
            'this phone, and nobody gets a message unless you send it.',
            style: small,
          ),
          const SizedBox(height: 12),
          if (_rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Text(
                'Choose players one by one. You can check the list before it is saved.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ),
          for (final row in _rows) _tile(row, scheme),
          if (done.any((row) => row.player.phone != null))
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _onlyThisNumber,
              onChanged: (value) => setState(() => _onlyThisNumber = value),
              title: const Text(
                'Link works only for this number',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'The number is then sent to ActiScore together with the link. '
                'Off: any one person who opens the link can use it.',
                style: small,
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: _saving || _picking
                ? null
                : open == 0
                ? () => Navigator.of(context).pop()
                : _saveAll,
            child: Text(
              _saving
                  ? 'Adding…'
                  : open == 0
                  ? 'Done'
                  : failed == open
                  ? 'Try again for $open'
                  : open == 1
                  ? 'Add 1 player'
                  : 'Add $open players',
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(_Row row, ColorScheme scheme) {
    final player = row.player;
    final warning = row.done || row.state == _State.saving
        ? null
        : sameAsWarning(
            player,
            others: _rows.map((other) => other.player),
            squad: widget.squad,
            numbers: _numbers,
          );
    final phone = player.phone;
    final status = switch (row.state) {
      _State.waiting => 'Saved on this phone, not in the team yet',
      _State.saving => 'Adding…',
      _State.added => 'Added to the team',
      _State.present => 'Already in the team',
      _State.failed => 'Saved on this phone. ${row.error}',
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        key: ValueKey(player.id),
        onTap: row.done || _saving ? null : () => _type(row: row),
        contentPadding: const EdgeInsets.only(left: 14, right: 4),
        title: Text(
          player.name,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${player.role.label} · ${phone == null ? 'No number' : maskedPhone(phone)}',
              style: const TextStyle(fontSize: 12),
            ),
            Text(
              status,
              style: TextStyle(
                fontSize: 11.5,
                color: switch (row.state) {
                  _State.failed => scheme.error,
                  _State.added || _State.present => scheme.primary,
                  _ => scheme.onSurfaceVariant,
                },
              ),
            ),
            if (warning != null)
              Text(
                warning,
                style: TextStyle(fontSize: 11.5, color: scheme.error),
              ),
          ],
        ),
        trailing: switch (row.state) {
          _State.saving => const Padding(
            padding: EdgeInsets.all(14),
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          _State.added || _State.present => TextButton(
            onPressed: _sharing != null ? null : () => _share(row),
            child: Text(_sharing == player.id ? 'Opening…' : 'Send link'),
          ),
          _ => IconButton(
            tooltip: 'Remove ${player.name}',
            onPressed: _saving ? null : () => _remove(row),
            icon: const Icon(Icons.close_rounded),
          ),
        },
      ),
    );
  }
}

class _PlayerForm extends StatefulWidget {
  const _PlayerForm({
    required this.player,
    required this.name,
    required this.phone,
    required this.note,
  });

  final ContactPlayer? player;
  final String name;
  final String phone;
  final String? note;

  @override
  State<_PlayerForm> createState() => _PlayerFormState();
}

class _PlayerFormState extends State<_PlayerForm> {
  late final _name = TextEditingController(
    text: widget.player?.name ?? widget.name,
  );
  late final _phone = TextEditingController(
    text: widget.player?.phone ?? widget.phone,
  );
  late PlayerRole _role = widget.player?.role ?? PlayerRole.batter;
  String? _phoneError;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    // A name needs at least one letter. A number typed here by mistake moves
    // to the phone field, so nothing is lost.
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(name)) {
      final digits = name.replaceAll(RegExp(r'[^0-9+]'), '');
      final moved = _phone.text.trim().isEmpty && digits.replaceAll('+', '').length >= 6;
      setState(() {
        if (moved) {
          _phone.text = name;
          _name.clear();
          _phoneError = null;
        }
        _nameError = moved
            ? 'That looks like a phone number, so it is in the phone field now. Type the player\'s name here.'
            : 'Enter the player\'s name (letters, not only numbers).';
      });
      return;
    }
    final typed = _phone.text.trim();
    final phone = typed.isEmpty ? null : phoneE164(typed);
    if (typed.isNotEmpty && phone == null) {
      setState(() => _phoneError = 'Enter a complete phone number.');
      return;
    }
    Navigator.of(context).pop(
      ContactPlayer(
        id: widget.player?.id,
        name: name,
        phone: phone,
        role: _role,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = widget.note;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        2,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.player == null ? 'Add a player' : 'Change player',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(
              note,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: _name.text.isEmpty,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Player name',
              counterText: '',
              errorText: _nameError,
              errorMaxLines: 3,
            ),
            onChanged: (_) => setState(() => _nameError = null),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: 'Phone number (optional)',
              helperText: 'Outside India, start with + and the country code.',
              errorText: _phoneError,
            ),
            onChanged: (_) {
              if (_phoneError != null) setState(() => _phoneError = null);
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final role in PlayerRole.values)
                ChoiceChip(
                  label: Text(role.label),
                  selected: _role == role,
                  onSelected: (_) => setState(() => _role = role),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _name.text.trim().isEmpty ? null : _submit,
            child: Text(widget.player == null ? 'Add to list' : 'Save'),
          ),
        ],
      ),
    );
  }
}
