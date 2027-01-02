import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/community_api.dart';
import '../data/friendly_error.dart';
import '../data/picture_api.dart';
import '../data/v1_api.dart';
import '../state/app_state.dart';
import 'city_picker_screen.dart';
import 'community_cards.dart' show PlacePhoto;
import 'picture_picker.dart';
import 'theme.dart';
import 'widgets.dart';

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// What this person has put into the Community: themselves, and their places.
class MyListingsScreen extends StatefulWidget {
  const MyListingsScreen({super.key, this.api = const CommunityApi()});

  final CommunityApi api;

  @override
  State<MyListingsScreen> createState() => _MyListingsScreenState();
}

class _MyListingsScreenState extends State<MyListingsScreen> {
  MyCommunity? _mine;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final mine = await widget.api.mine();
      if (mounted) {
        setState(() {
          _mine = mine;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) await _load();
  }

  Future<void> _remove(CommunityPlace place) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this place?'),
        content: Text('${place.name} will no longer be shown.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await widget.api.removePlace(place.id);
    } catch (error) {
      if (mounted) _say(context, friendlyError(error, 'Could not remove it.'));
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    return Scaffold(
      appBar: AppBar(title: const Text('Your listings')),
      body: mine != null
          ? RefreshIndicator(onRefresh: _load, child: _list(mine))
          : _error == null
          ? const Center(child: CircularProgressIndicator())
          : communityMissing(_error!)
          ? const EmptyState(
              icon: Icons.badge_outlined,
              title: 'Coming soon',
              body: 'Listings open with the next update of the ActiScore server.',
            )
          : EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load your listings',
              body: friendlyError(_error!, 'Please try again.'),
              action: FilledButton(
                onPressed: () {
                  setState(() => _error = null);
                  _load();
                },
                child: const Text('Retry'),
              ),
            ),
    );
  }

  Widget _list(MyCommunity mine) {
    final person = mine.person;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        const SectionHeader(title: 'You'),
        if (person == null)
          _Box(
            onTap: () => _open(PersonForm(api: widget.api)),
            title: 'List yourself',
            text: mine.suggested.isEmpty
                ? 'As a scorer, umpire, commentator or streamer'
                : [
                    for (final (:role, :matches) in mine.suggested)
                      'You have ${role.did} $matches '
                          '${matches == 1 ? 'match' : 'matches'}',
                  ].join('\n'),
            trailing: Icon(Icons.add_rounded, color: AppColors.teal),
          )
        else
          _Box(
            onTap: () => _open(PersonForm(api: widget.api)),
            title: [for (final role in person.roles) role.label].join(', '),
            text: person.city,
            status: person.suspended
                ? Pill(text: 'Stopped by an admin', color: AppColors.red)
                : person.visible
                ? Pill(text: 'Shown', color: AppColors.teal)
                : Pill(text: 'Hidden', color: AppColors.amber),
            trailing: const Icon(Icons.edit_outlined),
          ),
        const SizedBox(height: 14),
        const SectionHeader(title: 'Your places'),
        for (final place in mine.places)
          _Box(
            onTap: () =>
                _open(PlaceForm(kind: place.kind, place: place, api: widget.api)),
            title: place.name,
            text: '${place.kind.label} · ${place.city}',
            status: switch (place.status) {
              PlaceStatus.approved => Pill(
                text: 'Shown',
                color: AppColors.teal,
              ),
              PlaceStatus.pending => Pill(
                text: 'Waiting for approval',
                color: AppColors.amber,
              ),
              PlaceStatus.rejected => Pill(
                text: 'Not approved',
                color: AppColors.red,
              ),
            },
            trailing: IconButton(
              tooltip: 'Remove',
              onPressed: () => _remove(place),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ),
        for (final kind in PlaceKind.values)
          _Box(
            onTap: () => _open(PlaceForm(kind: kind, api: widget.api)),
            title: kind == PlaceKind.academy
                ? 'Add an academy'
                : 'Add box cricket or nets',
            text: 'Shown after an admin has checked it',
            trailing: Icon(Icons.add_rounded, color: AppColors.teal),
          ),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.title,
    required this.text,
    required this.trailing,
    required this.onTap,
    this.status,
  });

  final String title;
  final String text;
  final Widget trailing;
  final VoidCallback onTap;
  final Widget? status;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: AppColors.textMuted,
                      ),
                    ),
                    if (status != null) ...[const SizedBox(height: 8), status!],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        ),
      ),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(text, style: AppText.titleMd),
  );
}

/// Opens the list of cities.
class _CityField extends StatelessWidget {
  const _CityField({required this.city, required this.onChanged});

  final String city;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      backgroundColor: AppColors.iosCard,
      alignment: Alignment.centerLeft,
    ),
    onPressed: () async {
      final picked = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => CityPickerScreen(selected: city.isEmpty ? null : city),
        ),
      );
      if (picked != null) onChanged(picked);
    },
    icon: const Icon(Icons.place_outlined, size: 20),
    label: Text(city.isEmpty ? 'Choose your city' : city),
  );
}

/// The form of both kinds of listing: fields, an error and one button.
class _FormPage extends StatelessWidget {
  const _FormPage({
    required this.title,
    required this.children,
    required this.saving,
    required this.error,
    required this.button,
    required this.onSave,
  });

  final String title;
  final List<Widget> children;
  final bool saving;
  final String? error;
  final String button;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      error!,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.red,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed: saving ? null : onSave,
                  child: Text(saving ? 'Saving…' : button),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Lists this person for one or more jobs, or changes their listing.
class PersonForm extends StatefulWidget {
  const PersonForm({super.key, this.first, this.api = const CommunityApi()});

  /// Chosen from the start when there is no listing yet.
  final CommunityRole? first;
  final CommunityApi api;

  @override
  State<PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<PersonForm> {
  final _years = TextEditingController();
  final _about = TextEditingController();
  final Set<CommunityRole> _roles = {};
  final Set<int> _days = {};
  final Set<DayTime> _times = {};
  Map<CommunityRole, int> _done = const {};
  String _city = '';
  bool _visible = true;
  bool _suspended = false;
  bool _new = true;
  bool _loading = true;
  bool _saving = false;
  Object? _loadError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _years.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final mine = await widget.api.mine();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _done = {
          ...?mine.person?.matches,
          for (final (:role, :matches) in mine.suggested) role: matches,
        };
        final person = mine.person;
        if (widget.first case final role?) _roles.add(role);
        if (person == null) return;
        _new = false;
        _roles.addAll(person.roles);
        _days.addAll(person.days);
        _times.addAll(person.times);
        _city = person.city;
        _visible = person.visible;
        _suspended = person.suspended;
        _years.text = person.experienceYears?.toString() ?? '';
        _about.text = person.about;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = error;
        });
      }
    }
  }

  Future<void> _save() async {
    final missing = _roles.isEmpty
        ? 'Choose at least one job.'
        : _city.isEmpty
        ? 'Choose your city.'
        : null;
    setState(() {
      _error = missing;
      _saving = missing == null;
    });
    if (missing != null) return;
    try {
      await widget.api.savePerson(
        roles: _roles.toList(),
        city: _city,
        days: _days.toList()..sort(),
        times: _times.toList(),
        experienceYears: int.tryParse(_years.text),
        about: _about.text.trim(),
        visible: _visible,
      );
      if (!mounted) return;
      _say(
        context,
        _visible ? 'You are in the list now.' : 'Saved. You are hidden.',
      );
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(error, 'Could not save. Please try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const title = 'List yourself';
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError case final error?) {
      return Scaffold(
        appBar: AppBar(title: const Text(title)),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: communityMissing(error) ? 'Coming soon' : 'Could not open this',
          body: communityMissing(error)
              ? 'Listings open with the next update of the ActiScore server.'
              : friendlyError(error, 'Please try again.'),
          action: FilledButton(onPressed: _load, child: const Text('Retry')),
        ),
      );
    }
    return _FormPage(
      title: _new ? title : 'Your listing',
      saving: _saving,
      error: _error,
      button: 'Save',
      onSave: _save,
      children: [
        if (_suspended)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'An admin has stopped this listing, so nobody sees it.',
              style: TextStyle(fontSize: 13, color: AppColors.red),
            ),
          ),
        const _Label('I can work as'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final role in CommunityRole.values)
              FilterChip(
                label: Text(
                  switch (_done[role]) {
                    final n? => '${role.label} · $n ${n == 1 ? 'match' : 'matches'}',
                    null => role.label,
                  },
                ),
                selected: _roles.contains(role),
                onSelected: (on) =>
                    setState(() => on ? _roles.add(role) : _roles.remove(role)),
              ),
          ],
        ),
        const _Label('City'),
        _CityField(
          city: _city,
          onChanged: (city) => setState(() => _city = city),
        ),
        const _Label('Days I am free'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (i, day) in weekDays.indexed)
              FilterChip(
                label: Text(day),
                selected: _days.contains(i + 1),
                onSelected: (on) =>
                    setState(() => on ? _days.add(i + 1) : _days.remove(i + 1)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final time in DayTime.values)
              FilterChip(
                label: Text(time.label),
                selected: _times.contains(time),
                onSelected: (on) =>
                    setState(() => on ? _times.add(time) : _times.remove(time)),
              ),
          ],
        ),
        const _Label('Experience'),
        TextField(
          controller: _years,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(2),
          ],
          decoration: const InputDecoration(
            labelText: 'Years (optional)',
            helperText: 'Shown as “self-declared”. Matches in ActiScore are counted by the app.',
            helperMaxLines: 3,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _about,
          minLines: 3,
          maxLines: 6,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'About you (optional)',
            alignLabelWithHint: true,
            helperText: 'Without phone numbers and links; share those in the chat.',
            helperMaxLines: 2,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Show me in Community'),
          subtitle: const Text(
            'Everybody sees your name, photo, city and this page. Never your number.',
          ),
          value: _visible,
          onChanged: (value) => setState(() => _visible = value),
        ),
      ],
    );
  }
}

/// Adds an academy or a place for box cricket and nets, or changes one.
class PlaceForm extends StatefulWidget {
  const PlaceForm({
    super.key,
    required this.kind,
    this.place,
    this.api = const CommunityApi(),
  });

  final PlaceKind kind;

  /// Null for a new one.
  final CommunityPlace? place;
  final CommunityApi api;

  @override
  State<PlaceForm> createState() => _PlaceFormState();
}

class _PlaceFormState extends State<PlaceForm> {
  late final _name = TextEditingController(text: widget.place?.name);
  late final _address = TextEditingController(text: widget.place?.address);
  late final _phone = TextEditingController(text: widget.place?.phone);
  late final _about = TextEditingController(text: widget.place?.about);
  late String _city = widget.place?.city ?? '';
  late String _photoUrl = widget.place?.photoUrl ?? '';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final field in [_name, _address, _phone, _about]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final missing = _name.text.trim().length < 3
        ? 'Enter the name.'
        : _city.isEmpty
        ? 'Choose the city.'
        : null;
    setState(() {
      _error = missing;
      _saving = missing == null;
    });
    if (missing != null) return;
    try {
      await widget.api.savePlace(
        id: widget.place?.id,
        kind: widget.kind,
        name: _name.text.trim(),
        city: _city,
        address: _address.text.trim(),
        phone: _phone.text.trim(),
        about: _about.text.trim(),
        photoUrl: _photoUrl,
      );
      if (!mounted) return;
      _say(context, 'Saved. New details are shown after an admin has checked them.');
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = communityMissing(error) && widget.place == null
            ? 'This opens with the next update of the ActiScore server.'
            : friendlyError(error, 'Could not save. Please try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: widget.kind.label,
    saving: _saving,
    error: _error,
    button: 'Save',
    onSave: _save,
    children: [
      const SizedBox(height: 12),
      _PhotoField(
        url: _photoUrl,
        onChanged: (url) => setState(() => _photoUrl = url),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _name,
        maxLength: 80,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Name', counterText: ''),
      ),
      const _Label('City'),
      _CityField(
        city: _city,
        onChanged: (city) => setState(() => _city = city),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _address,
        maxLength: 200,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Address (optional)',
          counterText: '',
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        maxLength: 16,
        decoration: const InputDecoration(
          labelText: 'Phone for customers (optional)',
          helperText: 'Everybody can see this number.',
          counterText: '',
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _about,
        minLines: 3,
        maxLines: 6,
        maxLength: 500,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Timings, facilities (optional)',
          alignLabelWithHint: true,
        ),
      ),
    ],
  );
}

/// A photo of the place, across the form. Tapping chooses another one.
class _PhotoField extends StatelessWidget {
  const _PhotoField({required this.url, required this.onChanged});

  final String url;
  final ValueChanged<String> onChanged;

  Future<void> _pick(BuildContext context) async {
    final chosen = await pickPicture(
      context,
      PictureKind.banner,
      hasOne: url.isNotEmpty,
    );
    if (chosen != null && context.mounted) onChanged(chosen);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: AppColors.iosCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.iosHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _pick(context),
        child: AspectRatio(
          aspectRatio: 16 / 7,
          child: url.isEmpty
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 30,
                      color: AppColors.teal,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Add a photo (optional)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    PlacePhoto(url: url),
                    const Positioned(
                      right: 10,
                      bottom: 10,
                      child: CircleAvatar(
                        radius: 17,
                        backgroundColor: Color(0xB3101214),
                        child: Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: Colors.white,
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

/// Adds a ground to the list everybody chooses from.
class GroundForm extends StatefulWidget {
  const GroundForm({super.key});

  @override
  State<GroundForm> createState() => _GroundFormState();
}

class _GroundFormState extends State<GroundForm> {
  final _name = TextEditingController();
  String _city = '';
  String _photoUrl = '';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final missing = name.length < 3
        ? 'Enter the name.'
        : _city.isEmpty
        ? 'Choose the city.'
        : null;
    setState(() {
      _error = missing;
      _saving = missing == null;
    });
    if (missing != null) return;
    try {
      await V1Api().addGround(
        accessToken: AppScope.of(context).accessToken,
        name: name,
        city: _city,
        photoUrl: _photoUrl,
      );
      if (!mounted) return;
      _say(context, '$name is in the list now.');
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(error, 'Could not save. Please try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: 'Add a ground',
    saving: _saving,
    error: _error,
    button: 'Save',
    onSave: _save,
    children: [
      const SizedBox(height: 12),
      _PhotoField(
        url: _photoUrl,
        onChanged: (url) => setState(() => _photoUrl = url),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _name,
        maxLength: 80,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Name of the ground',
          counterText: '',
        ),
      ),
      const _Label('City'),
      _CityField(
        city: _city,
        onChanged: (city) => setState(() => _city = city),
      ),
    ],
  );
}
