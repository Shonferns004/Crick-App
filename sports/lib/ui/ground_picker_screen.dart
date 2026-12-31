import 'dart:async';

import 'package:flutter/material.dart';

import '../data/v1_api.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// A cricket ground suggestion shown in the ground picker.
class GroundOption {
  const GroundOption({
    required this.name,
    required this.city,
    required this.recommendedPitch,
    this.matches = 0,
  });

  final String name;
  final String city;

  /// Empty when nobody has said what the pitch is.
  final String recommendedPitch;

  /// Matches played here on ActiScore.
  final int matches;
}

/// Same key for "Sec 9", "Sector-9" and "sector 09". The server uses the same
/// rule (backend/src/v1/grounds.js), so a ground is never listed twice.
String groundKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
    .replaceAllMapped(
      RegExp(r'(^| )sec(?:tor)?(?= |\d|$)'),
      (m) => '${m[1]}sector',
    )
    .replaceAll(RegExp(r'sector(?=\d)'), 'sector ')
    .replaceAllMapped(RegExp(r'(^| )0+(?=\d)'), (m) => m[1]!)
    .trim();

String _cityKey(String city) {
  final key = city.trim().toLowerCase();
  return key == 'new delhi' ? 'delhi' : key;
}

/// Well-known grounds, shown even when the server cannot be reached. The full
/// list comes from the server and grows as players add their own grounds.
const List<GroundOption> kKnownGrounds = [
  // Mumbai
  GroundOption(name: 'Wankhede Stadium', city: 'Mumbai', recommendedPitch: 'Turf'),
  GroundOption(name: 'Brabourne Stadium', city: 'Mumbai', recommendedPitch: 'Turf'),
  GroundOption(name: 'Shivaji Park Ground', city: 'Mumbai', recommendedPitch: 'Turf'),
  GroundOption(name: 'Azad Maidan', city: 'Mumbai', recommendedPitch: 'Matting'),
  GroundOption(name: 'Cross Maidan', city: 'Mumbai', recommendedPitch: 'Matting'),
  GroundOption(name: 'Oval Maidan', city: 'Mumbai', recommendedPitch: 'Matting'),
  GroundOption(name: 'Dadoji Kondadev Stadium', city: 'Thane', recommendedPitch: 'Turf'),
  // Pune
  GroundOption(name: 'MCA Stadium', city: 'Pune', recommendedPitch: 'Turf'),
  GroundOption(name: 'Nehru Stadium', city: 'Pune', recommendedPitch: 'Turf'),
  GroundOption(name: 'Poona Club Ground', city: 'Pune', recommendedPitch: 'Turf'),
  GroundOption(name: 'Deccan Gymkhana Ground', city: 'Pune', recommendedPitch: 'Turf'),
  // Delhi / NCR
  GroundOption(name: 'Arun Jaitley Stadium', city: 'Delhi', recommendedPitch: 'Turf'),
  GroundOption(name: 'Roshanara Club Ground', city: 'Delhi', recommendedPitch: 'Turf'),
  GroundOption(name: 'Modern School Ground', city: 'Delhi', recommendedPitch: 'Matting'),
  GroundOption(name: 'Nehru Stadium Delhi', city: 'New Delhi', recommendedPitch: 'Turf'),
  GroundOption(name: 'Tau Devi Lal Stadium', city: 'Gurugram', recommendedPitch: 'Turf'),
  // Bengaluru
  GroundOption(name: 'M. Chinnaswamy Stadium', city: 'Bengaluru', recommendedPitch: 'Turf'),
  GroundOption(name: 'KSCA Cricket Ground', city: 'Bengaluru', recommendedPitch: 'Turf'),
  GroundOption(name: 'Jain International School Ground', city: 'Bengaluru', recommendedPitch: 'Matting'),
  // Chennai
  GroundOption(name: 'MA Chidambaram Stadium', city: 'Chennai', recommendedPitch: 'Turf'),
  GroundOption(name: 'Guru Nanak College Ground', city: 'Chennai', recommendedPitch: 'Turf'),
  GroundOption(name: 'Chepauk Ground', city: 'Chennai', recommendedPitch: 'Turf'),
  // Hyderabad
  GroundOption(name: 'Rajiv Gandhi International Stadium', city: 'Hyderabad', recommendedPitch: 'Turf'),
  GroundOption(name: 'Gymkhana Ground', city: 'Hyderabad', recommendedPitch: 'Turf'),
  GroundOption(name: 'NFC Ground', city: 'Hyderabad', recommendedPitch: 'Turf'),
  // Kolkata
  GroundOption(name: 'Eden Gardens', city: 'Kolkata', recommendedPitch: 'Turf'),
  GroundOption(name: 'Vivekananda Park', city: 'Kolkata', recommendedPitch: 'Turf'),
  GroundOption(name: 'Deshbandhu Park Ground', city: 'Kolkata', recommendedPitch: 'Matting'),
  // Ahmedabad / Gujarat
  GroundOption(name: 'Narendra Modi Stadium', city: 'Ahmedabad', recommendedPitch: 'Turf'),
  GroundOption(name: 'Gujarat College Ground', city: 'Ahmedabad', recommendedPitch: 'Turf'),
  GroundOption(name: 'Sardar Vallabhbhai Patel Stadium', city: 'Ahmedabad', recommendedPitch: 'Turf'),
  // Jaipur / Rajasthan
  GroundOption(name: 'Sawai Mansingh Stadium', city: 'Jaipur', recommendedPitch: 'Turf'),
  GroundOption(name: 'KL Saini Ground', city: 'Jaipur', recommendedPitch: 'Turf'),
  // Lucknow / UP
  GroundOption(name: 'Ekana Cricket Stadium', city: 'Lucknow', recommendedPitch: 'Turf'),
  GroundOption(name: 'KD Singh Babu Stadium', city: 'Lucknow', recommendedPitch: 'Turf'),
  // Chandigarh
  GroundOption(name: 'PCA Stadium', city: 'Chandigarh', recommendedPitch: 'Turf'),
  GroundOption(name: 'Sector 16 Cricket Ground', city: 'Chandigarh', recommendedPitch: 'Turf'),
  // Indore / Nagpur / other
  GroundOption(name: 'Holkar Cricket Stadium', city: 'Indore', recommendedPitch: 'Turf'),
  GroundOption(name: 'Vidarbha Cricket Association Stadium', city: 'Nagpur', recommendedPitch: 'Turf'),
  GroundOption(name: 'Green Park Stadium', city: 'Kanpur', recommendedPitch: 'Turf'),
  GroundOption(name: 'Barabati Stadium', city: 'Cuttack', recommendedPitch: 'Turf'),
  GroundOption(name: 'ACA-VDCA Cricket Stadium', city: 'Visakhapatnam', recommendedPitch: 'Turf'),
  GroundOption(name: 'Saurashtra Cricket Association Stadium', city: 'Rajkot', recommendedPitch: 'Turf'),
  GroundOption(name: 'JSCA International Stadium', city: 'Ranchi', recommendedPitch: 'Turf'),
  GroundOption(name: 'Barsapara Cricket Stadium', city: 'Guwahati', recommendedPitch: 'Turf'),
  GroundOption(name: 'Greenfield International Stadium', city: 'Thiruvananthapuram', recommendedPitch: 'Turf'),
  GroundOption(name: 'Jawaharlal Nehru Stadium Kochi', city: 'Kochi', recommendedPitch: 'Turf'),
];

/// Searchable, city-aware ground picker with custom ground entry.
class GroundPickerScreen extends StatefulWidget {
  const GroundPickerScreen({
    super.key,
    this.city = '',
    this.selected = '',
    this.api,
  });

  final String city;
  final String selected;
  final V1Api? api;

  @override
  State<GroundPickerScreen> createState() => _GroundPickerScreenState();
}

class _GroundPickerScreenState extends State<GroundPickerScreen> {
  final _search = TextEditingController();
  late final V1Api _api = widget.api ?? V1Api();
  Timer? _debounce;
  String _query = '';
  List<GroundOption> _fromServer = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onQuery(String value) {
    setState(() => _query = value);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _fetch);
  }

  Future<void> _fetch() async {
    final query = _query.trim();
    if (!_loading) setState(() => _loading = true);
    List<GroundOption>? found;
    try {
      final items = await _api.searchGrounds(
        city: widget.city.trim(),
        query: query,
      );
      found = [
        for (final item in items)
          GroundOption(
            name: item['name']?.toString() ?? '',
            city: item['city']?.toString() ?? '',
            recommendedPitch: item['pitch']?.toString() ?? '',
            matches: (item['matches'] as num?)?.toInt() ?? 0,
          ),
      ];
    } catch (_) {
      // Offline: the well-known grounds and "Use ..." still work.
    }
    if (!mounted || query != _query.trim()) return;
    setState(() {
      _loading = false;
      if (found != null) _fromServer = found;
    });
  }

  List<GroundOption> _filtered() {
    final words = groundKey(_query).split(' ').where((w) => w.isNotEmpty);
    final city = _cityKey(widget.city);
    bool here(GroundOption g) => city.isNotEmpty && _cityKey(g.city) == city;
    final merged = <String, GroundOption>{};
    for (final g in [...kKnownGrounds, ..._fromServer]) {
      final key = groundKey(g.name);
      if (!words.every(key.contains)) continue;
      if (words.isEmpty && city.isNotEmpty && !here(g)) continue;
      final id = '${_cityKey(g.city)}|$key';
      final known = merged[id];
      merged[id] = known == null
          ? g
          : GroundOption(
              name: known.name,
              city: known.city,
              recommendedPitch: known.recommendedPitch,
              matches: g.matches,
            );
    }
    // The selected city first, then the grounds used most.
    return merged.values.toList()..sort((a, b) {
      if (here(a) != here(b)) return here(a) ? -1 : 1;
      if (a.matches != b.matches) return b.matches.compareTo(a.matches);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  void _select(GroundOption option) {
    Navigator.of(context).pop(option);
  }

  void _useCustom() {
    final name = _search.text.trim();
    final city = widget.city.trim();
    if (name.isEmpty) return;
    final token =
        context.getInheritedWidgetOfExactType<AppScope>()?.notifier?.accessToken ??
        '';
    if (token.isNotEmpty && city.isNotEmpty) {
      // Shared with other players in the background; the form does not wait.
      _api
          .addGround(accessToken: token, name: name, city: city)
          .catchError((_) {});
    }
    Navigator.of(context).pop(
      GroundOption(name: name, city: city, recommendedPitch: 'Turf'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grounds = _filtered();
    final cityLabel = widget.city.trim();
    final typed = _search.text.trim();
    // Offered first, unless this city already has exactly that ground.
    final customName =
        grounds.any(
          (g) =>
              groundKey(g.name) == groundKey(typed) &&
              _cityKey(g.city) == _cityKey(cityLabel),
        )
        ? ''
        : typed;
    final extra = customName.isEmpty ? 0 : 1;
    return Scaffold(
      backgroundColor: AppColors.iosBg,
      appBar: AppBar(
        title: const Text('Select ground'),
        backgroundColor: AppColors.iosBg,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _search,
              autofocus: false,
              decoration: InputDecoration(
                hintText: cityLabel.isEmpty
                    ? 'Search ground or city'
                    : 'Search ground in $cityLabel or type a new one',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _search.clear();
                          _onQuery('');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                filled: true,
                fillColor: scheme.surfaceContainer,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: _onQuery,
            ),
          ),
          SizedBox(
            height: 2,
            child: _loading ? const LinearProgressIndicator() : null,
          ),
          if (grounds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 6),
              child: Row(
                children: [
                  Icon(Icons.place_rounded, size: 14, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text(
                    _query.trim().isNotEmpty
                        ? 'Search results'
                        : cityLabel.isEmpty
                        ? 'Popular grounds'
                        : 'Grounds in $cityLabel',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              itemCount: grounds.length + extra,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
              itemBuilder: (context, index) {
                if (index < extra) {
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.add_location_alt_outlined, color: AppColors.teal),
                    title: Text('Use "$customName"'),
                    subtitle: const Text('Add it to the list for everyone. Write the ground name, not a home address.'),
                    onTap: _useCustom,
                  );
                }
                final ground = grounds[index - extra];
                final selected = ground.name == widget.selected;
                final pitch = ground.recommendedPitch;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.neonSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      selected ? Icons.check_rounded : Icons.stadium_outlined,
                      size: 19,
                      color: AppColors.teal,
                    ),
                  ),
                  title: Text(
                    ground.name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    [
                      ground.city,
                      if (ground.matches > 0)
                        '${ground.matches} match${ground.matches == 1 ? '' : 'es'}',
                      if (pitch.isNotEmpty) 'Suggested pitch: $pitch',
                    ].join(' · '),
                    style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                  ),
                  trailing: pitch.isEmpty
                      ? null
                      : Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            pitch,
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                        ),
                  onTap: () => _select(ground),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'Some ground names © OpenStreetMap contributors',
                style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
