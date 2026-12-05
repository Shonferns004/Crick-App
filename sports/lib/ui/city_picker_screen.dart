import 'package:flutter/material.dart';

import 'start_match_shared.dart';

class CityPickerScreen extends StatefulWidget {
  const CityPickerScreen({super.key, this.selected});

  final String? selected;

  @override
  State<CityPickerScreen> createState() => _CityPickerScreenState();
}

class _CityPickerScreenState extends State<CityPickerScreen> {
  final _search = TextEditingController();
  String _query = '';

  static const _cities = [
    'Ahmedabad',
    'Surat',
    'Vadodara',
    'Rajkot',
    'Bhavnagar',
    'Jamnagar',
    'Junagadh',
    'Gandhidham',
    'Nadiad',
    'Gandhinagar',
    'Anand',
    'Morbi',
    'Surendranagar',
    'Mumbai',
    'Pune',
    'Thane',
    'Navi Mumbai',
    'Nagpur',
    'Nashik',
    'Aurangabad',
    'Delhi',
    'New Delhi',
    'Gurugram',
    'Noida',
    'Faridabad',
    'Bengaluru',
    'Mysuru',
    'Mangaluru',
    'Hubballi',
    'Chennai',
    'Coimbatore',
    'Madurai',
    'Hyderabad',
    'Warangal',
    'Vijayawada',
    'Visakhapatnam',
    'Kolkata',
    'Howrah',
    'Siliguri',
    'Jaipur',
    'Jodhpur',
    'Udaipur',
    'Kota',
    'Lucknow',
    'Kanpur',
    'Varanasi',
    'Agra',
    'Indore',
    'Bhopal',
    'Gwalior',
    'Chandigarh',
    'Ludhiana',
    'Amritsar',
    'Jalandhar',
    'Dehradun',
    'Haridwar',
    'Patna',
    'Ranchi',
    'Raipur',
    'Bhubaneswar',
    'Cuttack',
    'Guwahati',
    'Thiruvananthapuram',
    'Kochi',
    'Kozhikode',
    'Thrissur',
    'Goa',
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final cities = _cities
        .where((city) => query.isEmpty || city.toLowerCase().contains(query))
        .toList();

    return FlowTheme(
      child: Scaffold(
        appBar: const FlowAppBar(title: 'Select city'),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: TextField(
                controller: _search,
                autofocus: false,
                onChanged: (value) => setState(() => _query = value),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: flowMuted,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: flowMuted,
                          ),
                        ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            Expanded(
              child: cities.isEmpty
                  ? const Center(
                      child: Text(
                        'No city found',
                        style: TextStyle(color: flowMuted, fontSize: 13),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: cities.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final city = cities[index];
                        final selected = city == widget.selected;
                        return InkWell(
                          onTap: () => Navigator.of(context).pop(city),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    city,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      color: selected ? flowTeal : flowText,
                                    ),
                                  ),
                                ),
                                if (selected)
                                  const Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: flowTeal,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
