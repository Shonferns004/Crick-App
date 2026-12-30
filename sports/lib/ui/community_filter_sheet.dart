import 'package:flutter/material.dart';

import 'city_picker_screen.dart' show pickerCities;
import 'theme.dart';

/// Asks for the cities a Community list is about. Null: nothing was changed.
Future<List<String>?> pickCommunityCities(
  BuildContext context, {
  required String title,
  required List<String> chosen,
}) => showModalBottomSheet<List<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: AppColors.iosCard,
  clipBehavior: Clip.antiAlias,
  builder: (_) => _FilterSheet(title: title, chosen: chosen),
);

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.title, required this.chosen});

  final String title;
  final List<String> chosen;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  final _search = TextEditingController();
  late final Set<String> _chosen = {...widget.chosen};

  /// The chosen ones first. They stay in place while the sheet is open.
  late final List<String> _cities = [
    ...widget.chosen,
    for (final city in [...pickerCities]..sort())
      if (!widget.chosen.contains(city)) city,
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final cities = [
      for (final city in _cities)
        if (city.toLowerCase().contains(query)) city,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                Expanded(child: Text(widget.title, style: AppText.headlineMd)),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: _side()),
                const VerticalDivider(width: 1),
                Expanded(flex: 6, child: _list(cities)),
              ],
            ),
          ),
          const Divider(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setState(_chosen.clear),
                      child: const Text('Clear all'),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, _chosen.toList()),
                      child: const Text('Apply'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _side() => Align(
    alignment: Alignment.topCenter,
    child: Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.tealSoft,
        border: Border(bottom: BorderSide(color: AppColors.teal, width: 1.5)),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Location',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          ),
          if (_chosen.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.teal,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                '${_chosen.length}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.iosBg,
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _list(List<String> cities) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search',
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 11),
            filled: true,
            fillColor: AppColors.iosCardElevated,
            prefixIcon: const Icon(Icons.search_rounded),
            border: _round,
            enabledBorder: _round,
          ),
        ),
      ),
      Expanded(
        child: cities.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'No city found',
                  style: TextStyle(color: AppColors.textMuted),
                ),
              )
            : ListView.builder(
                itemCount: cities.length,
                itemBuilder: (context, i) => CheckboxListTile(
                  key: ValueKey(cities[i]),
                  value: _chosen.contains(cities[i]),
                  onChanged: (on) => setState(
                    () => on == true
                        ? _chosen.add(cities[i])
                        : _chosen.remove(cities[i]),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  horizontalTitleGap: 4,
                  dense: true,
                  activeColor: AppColors.teal,
                  checkColor: AppColors.iosBg,
                  title: Text(
                    cities[i],
                    style: const TextStyle(fontSize: 14.5),
                  ),
                ),
              ),
      ),
    ],
  );

  static final _round = OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide.none,
  );
}
