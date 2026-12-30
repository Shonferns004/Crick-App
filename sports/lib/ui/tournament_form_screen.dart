import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'ball_icon.dart';
import 'city_picker_screen.dart';
import 'ground_picker_screen.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';

const _categories = [
  'OPEN',
  'CORPORATE',
  'COMMUNITY',
  'SCHOOL',
  'SERIES',
  'COLLEGE',
  'UNIVERSITY',
  'OTHER',
];

const _ballTypes = ['Tennis', 'Leather', 'Other'];
const _pitchTypes = ['Rough', 'Cement', 'Turf', 'Astroturf', 'Matting'];
const _matchTypeOptions = [
  'Limited Overs',
  'Box/Turf Cricket',
  'Pair Cricket',
  'Test Match',
  'The Hundred',
];

class TournamentFormScreen extends StatefulWidget {
  const TournamentFormScreen({super.key, this.existing});

  final Tournament? existing;

  @override
  State<TournamentFormScreen> createState() => _TournamentFormScreenState();
}

class _TournamentFormScreenState extends State<TournamentFormScreen> {
  final _api = TournamentApi();
  late final TextEditingController _name;
  late final TextEditingController _city;
  late List<String> _grounds;
  late final TextEditingController _organiserName;
  late final TextEditingController _organiserNumber;
  late final TextEditingController _organiserEmail;
  late final TextEditingController _teamTarget;

  late DateTime? _startDate;
  late DateTime? _endDate;
  late DateTime? _closesAt;
  late String _category;
  late String _ballType;
  late String _pitchType;
  late Set<String> _matchTypes;
  late bool _needTeams;
  late bool _needOfficials;
  late String _bannerUrl;
  late String _logoUrl;
  bool _saving = false;
  bool _appliedDefaults = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final t = widget.existing;
    _name = TextEditingController(text: t?.name ?? '');
    _city = TextEditingController(text: t?.city ?? '');
    _grounds = splitGrounds(t?.ground ?? '');
    _organiserName = TextEditingController(text: t?.organiserName ?? '');
    _organiserNumber = TextEditingController(text: t?.organiserNumber ?? '');
    _organiserEmail = TextEditingController(text: t?.organiserEmail ?? '');
    _teamTarget = TextEditingController(
      text: (t?.teamTarget ?? 0) > 0 ? '${t!.teamTarget}' : '',
    );
    _startDate = t?.startDate;
    _endDate = t?.endDate;
    _closesAt = t?.registrationClosesAt;
    _category = t?.category ?? 'OPEN';
    _ballType = t?.ballType ?? 'Tennis';
    _pitchType = t?.pitchType ?? 'Turf';
    _matchTypes = {...?t?.matchTypes};
    _needTeams = (t?.teamTarget ?? 0) > 0;
    _needOfficials = t?.needsOfficials ?? false;
    _bannerUrl = t?.bannerUrl ?? '';
    _logoUrl = t?.logoUrl ?? '';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_appliedDefaults) return;
    _appliedDefaults = true;
    final app = AppScope.of(context);
    if (_organiserName.text.isEmpty) _organiserName.text = app.userName;
    if (_organiserNumber.text.isEmpty) {
      final digits = app.phone.replaceAll(RegExp(r'\D'), '');
      _organiserNumber.text = digits.length == 12 && digits.startsWith('91')
          ? digits.substring(2)
          : digits;
    }
    if (_organiserEmail.text.isEmpty) {
      _organiserEmail.text = app.email;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _organiserName.dispose();
    _organiserNumber.dispose();
    _organiserEmail.dispose();
    _teamTarget.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final initial = (start ? _startDate : _endDate) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _startDate = picked;
        if (_endDate != null && _endDate!.isBefore(picked)) _endDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  /// Entries stay open until the end of the chosen day.
  Future<void> _pickLastDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _closesAt;
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null || current.isBefore(today) ? today : current,
      firstDate: today,
      lastDate: DateTime(now.year + 5),
      helpText: 'Last date for team entries',
    );
    if (picked == null || !mounted) return;
    setState(
      () => _closesAt = DateTime(picked.year, picked.month, picked.day, 23, 59),
    );
  }

  Future<void> _pickCity() async {
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CityPickerScreen(
          selected: _city.text.trim().isEmpty ? null : _city.text.trim(),
        ),
      ),
    );
    if (city == null || !mounted) return;
    setState(() => _city.text = city);
  }

  Future<void> _pickGround() async {
    final city = _city.text.trim();
    if (city.isEmpty) {
      _snack('Select a city first.');
      return;
    }
    final ground = await Navigator.of(context).push<GroundOption>(
      MaterialPageRoute(
        builder: (_) => GroundPickerScreen(city: city),
      ),
    );
    if (ground == null || !mounted) return;
    final name = ground.name.replaceAll('|', ' ').trim();
    if (name.isEmpty) return;
    if (_grounds.any((g) => g.toLowerCase() == name.toLowerCase())) {
      _snack('$name is already added.');
      return;
    }
    if (joinGrounds([..._grounds, name]).length > kGroundFieldMax) {
      _snack('That is too many ground names to save. Remove one first.');
      return;
    }
    setState(() {
      final first = _grounds.isEmpty;
      _grounds = [..._grounds, name];
      // The first ground suggests the pitch; later ones leave it alone.
      if (first && _pitchTypes.contains(ground.recommendedPitch)) {
        _pitchType = ground.recommendedPitch;
      }
    });
  }

  Widget _groundsField() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Grounds',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const Text(
                ' *',
                style: TextStyle(fontSize: 11, color: AppColors.red),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final ground in _grounds)
                InputChip(
                  avatar: const Icon(Icons.stadium_outlined, size: 16),
                  label: Text(ground, style: const TextStyle(fontSize: 12.5)),
                  onDeleted: () => setState(
                    () => _grounds = [
                      for (final g in _grounds)
                        if (g != ground) g,
                    ],
                  ),
                ),
              ActionChip(
                avatar: const Icon(
                  Icons.add_location_alt_outlined,
                  size: 16,
                  color: AppColors.teal,
                ),
                label: Text(
                  _grounds.isEmpty ? 'Select ground' : 'Add another ground',
                  style: const TextStyle(fontSize: 12.5),
                ),
                onPressed: _pickGround,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Matches can be played on any of these grounds.',
            style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
          ),
          Divider(height: 14, color: scheme.outlineVariant),
        ],
      ),
    );
  }

  Future<void> _pickImage({required bool banner}) async {
    final controller = TextEditingController(
      text: banner ? _bannerUrl : _logoUrl,
    );
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(banner ? 'Banner image URL' : 'Logo image URL'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://…',
            helperText: 'Paste a link to the image',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Use image'),
          ),
        ],
      ),
    );
    if (!mounted || value == null) return;
    setState(() {
      if (banner) {
        _bannerUrl = value;
      } else {
        _logoUrl = value;
      }
    });
  }

  Future<void> _next() async {
    final app = AppScope.of(context);
    final token = app.session?.token;
    if (_name.text.trim().length < 3) {
      _snack('Enter a tournament name (3+ characters).');
      return;
    }
    if (_city.text.trim().isEmpty) {
      _snack('City is required.');
      return;
    }
    if (_grounds.isEmpty) {
      _snack('Select at least one ground.');
      return;
    }
    if (_organiserName.text.trim().isEmpty ||
        _organiserNumber.text.trim().isEmpty) {
      _snack('Organiser name and number are required.');
      return;
    }
    if (_startDate == null || _endDate == null) {
      _snack('Pick the start and end dates.');
      return;
    }
    if (_matchTypes.isEmpty) {
      _snack('Select at least one match type.');
      return;
    }
    if (token == null) {
      _snack('Sign in to create a tournament.');
      return;
    }

    final payload = <String, dynamic>{
      'name': _name.text.trim(),
      'city': _city.text.trim(),
      'ground': joinGrounds(_grounds),
      'organiserName': _organiserName.text.trim(),
      'organiserNumber': _organiserNumber.text.trim(),
      'organiserEmail': _organiserEmail.text.trim(),
      'startDate': _startDate!.millisecondsSinceEpoch,
      'endDate': _endDate!.millisecondsSinceEpoch,
      'registrationClosesAt': _closesAt?.millisecondsSinceEpoch,
      'category': _category,
      'ballType': _ballType,
      'pitchType': _pitchType,
      'matchTypes': _matchTypes.toList(),
      'bannerUrl': _bannerUrl,
      'logoUrl': _logoUrl,
      'teamTarget': int.tryParse(_teamTarget.text) ?? 0,
      'needsOfficials': _needOfficials,
    };

    setState(() => _saving = true);
    try {
      final state = AppScope.of(context);
      final saved = await withV1AuthRetry(
        state,
        (t) => _editing
            ? _api.update(t, widget.existing!.id, payload)
            : _api.create(t, payload),
      );
      if (!mounted) return;
      if (_editing) {
        Navigator.pop(context, saved);
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TournamentDetailScreen(tournament: saved),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      _snack(
        error is TournamentApiException
            ? error.message
            : 'Could not save the tournament.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF101214),
      appBar: AppBar(
        backgroundColor: AppColors.red,
        foregroundColor: Colors.white,
        title: Text(
          _editing ? 'Edit tournament / series' : 'Add a tournament / series',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Save',
            onPressed: _saving ? null : _next,
            icon: const Icon(Icons.send_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
        children: [
          Center(
            child: _imagePicker(
              context,
              banner: true,
              url: _bannerUrl,
              label: 'Add banner',
            ),
          ),
          const SizedBox(height: 18),
          _imagePicker(
            context,
            banner: false,
            url: _logoUrl,
            label: 'Add logo',
          ),
          const SizedBox(height: 22),
          _field(_name, 'Tournament / series name', required: true),
          _field(
            _city,
            'City',
            required: true,
            hint: 'Select city',
            readOnly: true,
            onTap: _pickCity,
            suffixIcon: Icons.chevron_right_rounded,
          ),
          _groundsField(),
          _field(_organiserName, 'Organiser name', required: true),
          _field(
            _organiserNumber,
            'Organiser number',
            required: true,
            keyboard: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          _field(
            _organiserEmail,
            'Organiser email',
            keyboard: TextInputType.emailAddress,
            helper: 'Used only for updates about this tournament.',
          ),
          const SizedBox(height: 6),
          const _SectionLabel('Tournament dates'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _dateField(
                  'Start date',
                  _startDate,
                  () => _pickDate(start: true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _dateField(
                  'End date',
                  _endDate,
                  () => _pickDate(start: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _dateField(
                  'Last date for team entries',
                  _closesAt,
                  _pickLastDate,
                  required: false,
                ),
              ),
              if (_closesAt != null)
                IconButton(
                  tooltip: 'Remove last date',
                  onPressed: () => setState(() => _closesAt = null),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Teams whose players have not all registered by this date are not entered. Captains get a reminder 24 hours before.',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Tournament category', required: true),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in _categories)
                _chip(
                  label: category,
                  selected: _category == category,
                  onTap: () => setState(() => _category = category),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Select ball type', required: true),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final type in _ballTypes)
                Expanded(
                  child: _ballTypeOption(
                    type,
                    selected: _ballType == type,
                    onTap: () => setState(() => _ballType = type),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Pitch type'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final pitch in _pitchTypes)
                _chip(
                  label: pitch,
                  selected: _pitchType == pitch,
                  onTap: () => setState(() => _pitchType = pitch),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Match type', required: true),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in _matchTypeOptions)
                _chip(
                  label: type,
                  selected: _matchTypes.contains(type),
                  onTap: () => setState(() {
                    if (_matchTypes.contains(type)) {
                      _matchTypes.remove(type);
                    } else {
                      _matchTypes.add(type);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _checkbox(
            'Do you need more teams for your tournament?',
            _needTeams,
            (value) => setState(() => _needTeams = value),
          ),
          if (_needTeams)
            Padding(
              padding: const EdgeInsets.only(left: 34, bottom: 6, top: 2),
              child: TextField(
                controller: _teamTarget,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Total number of teams',
                  isDense: true,
                ),
              ),
            ),
          _checkbox(
            'Do you need officials? (e.g. Umpire, Scorer)',
            _needOfficials,
            (value) => setState(() => _needOfficials = value),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.teal,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              onPressed: _saving ? null : _next,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Next',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Your organiser email is only used for tournament updates.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _imagePicker(
    BuildContext context, {
    required bool banner,
    required String url,
    required String label,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final content = banner
        ? Container(
            width: 120,
            height: 84,
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: scheme.outlineVariant),
              image: url.isEmpty
                  ? null
                  : DecorationImage(
                      image: NetworkImage(url),
                      fit: BoxFit.cover,
                    ),
            ),
            child: url.isEmpty
                ? Icon(
                    Icons.image_outlined,
                    size: 30,
                    color: scheme.onSurfaceVariant,
                  )
                : null,
          )
        : Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outlineVariant),
              image: url.isEmpty
                  ? null
                  : DecorationImage(
                      image: NetworkImage(url),
                      fit: BoxFit.cover,
                    ),
            ),
            child: url.isEmpty
                ? Icon(
                    Icons.person_outline_rounded,
                    size: 30,
                    color: scheme.onSurfaceVariant,
                  )
                : null,
          );

    return GestureDetector(
      onTap: () => _pickImage(banner: banner),
      child: Column(
        crossAxisAlignment: banner
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              content,
              Positioned(
                right: banner ? 0 : -2,
                bottom: banner ? -2 : 0,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(
                    color: AppColors.red,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.photo_camera_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    String? hint,
    String? helper,
    TextInputType? keyboard,
    List<TextInputFormatter>? inputFormatters,
    bool readOnly = false,
    VoidCallback? onTap,
    IconData? suffixIcon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              if (required)
                const Text(
                  ' *',
                  style: TextStyle(fontSize: 11, color: AppColors.red),
                ),
            ],
          ),
          TextField(
            controller: controller,
            keyboardType: keyboard,
            inputFormatters: inputFormatters,
            readOnly: readOnly,
            onTap: onTap,
            style: const TextStyle(fontSize: 14.5),
            decoration: InputDecoration(
              hintText: hint,
              isDense: true,
              filled: false,
              contentPadding: const EdgeInsets.only(top: 6, bottom: 8),
              suffixIcon: suffixIcon == null
                  ? null
                  : Icon(suffixIcon, size: 19, color: scheme.onSurfaceVariant),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: scheme.outlineVariant),
              ),
              focusedBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: AppColors.teal),
              ),
            ),
          ),
          if (helper != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                helper,
                style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dateField(
    String label,
    DateTime? value,
    VoidCallback onTap, {
    bool required = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
            if (required)
              const Text(
                ' *',
                style: TextStyle(fontSize: 11, color: AppColors.red),
              ),
          ],
        ),
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value == null ? '' : _dayLabel(value),
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
                Icon(
                  Icons.calendar_today_outlined,
                  size: 17,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
      ],
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? scheme.surfaceContainerHighest
              : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.teal : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _ballTypeOption(
    String type, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? scheme.primary : Colors.transparent,
                    width: 2.5,
                  ),
                ),
                child: BallIcon(type, size: 54),
              ),
              if (selected)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: CircleAvatar(
                    radius: 11,
                    backgroundColor: scheme.primary,
                    child: Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            type,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _checkbox(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 26,
          height: 26,
          child: Checkbox(
            value: value,
            visualDensity: VisualDensity.compact,
            onChanged: (next) => onChanged(next ?? false),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: () => onChanged(!value),
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(label, style: const TextStyle(fontSize: 12.5)),
            ),
          ),
        ),
      ],
    );
  }

  String _dayLabel(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]} ${date.year}';
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.required = false});

  final String text;
  final bool required;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          text,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        if (required)
          const Text(
            ' *',
            style: TextStyle(fontSize: 12.5, color: AppColors.red),
          ),
      ],
    );
  }
}
