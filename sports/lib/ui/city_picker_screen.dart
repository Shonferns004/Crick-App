import 'package:flutter/material.dart';

import 'theme.dart';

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

    return Scaffold(
      backgroundColor: AppColors.iosBg,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                _header(context),
                Expanded(
                  child: cities.isEmpty
                      ? Center(
                          child: Text(
                            'No city found',
                            style: AppText.bodySm.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                          itemCount: cities.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            thickness: 1,
                            color: AppColors.iosHairline.withValues(alpha: 0.5),
                          ),
                          itemBuilder: (context, index) {
                            final city = cities[index];
                            return _CityRow(
                              city: city,
                              selected: city == widget.selected,
                              onTap: () => Navigator.of(context).pop(city),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: Color(0x6638383A))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Material(
                color: AppColors.iosCard,
                shape: const CircleBorder(),
                child: Tooltip(
                  message: 'Back',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.iosHairline),
                      ),
                      child: const Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    'Select city',
                    style: AppText.headlineMd.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 40),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value),
            textInputAction: TextInputAction.search,
            style: AppText.bodyMd.copyWith(color: AppColors.textPrimary),
            cursorColor: AppColors.limeVolt,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: AppColors.iosCard,
              hintText: 'Search',
              hintStyle: AppText.bodyMd.copyWith(color: AppColors.textMuted),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 20,
                color: AppColors.textMuted,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 44,
                minHeight: 42,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadii.full),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadii.full),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadii.full),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CityRow extends StatelessWidget {
  const _CityRow({
    required this.city,
    required this.selected,
    required this.onTap,
  });

  final String city;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                city,
                style: AppText.titleMd.copyWith(
                  color: selected ? AppColors.limeVolt : AppColors.textPrimary,
                ),
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_rounded,
                size: 17,
                color: AppColors.limeVolt,
              ),
          ],
        ),
      ),
    );
  }
}
