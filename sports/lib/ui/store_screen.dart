import 'dart:io';

import 'package:flutter/material.dart';

import '../data/social_store.dart';
import '../data/v1_api.dart';
import '../state/app_state.dart';
import 'coming_soon.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'theme.dart';

class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key});

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  final _store = SocialStore();
  final Map<String, int> _cart = {};
  List<Product> _products = SocialStore.products;
  String _category = 'All';
  bool _loading = true;
  bool _started = false;

  bool get _testMode =>
      Platform.environment['FLUTTER_TEST'] == 'true' ||
      Platform.executable.toLowerCase().contains('flutter_tester');

  Product _productById(String id) => _products.firstWhere(
    (p) => p.id == id,
    orElse: () => SocialStore.products.firstWhere(
      (p) => p.id == id,
      orElse: () => Product(id: id, name: 'Item', category: 'Other', price: 0, icon: '🏏'),
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final cart = await _store.cart();
    var products = SocialStore.products;
    if (!_testMode) {
      try {
        final rows = await V1Api().fetchProducts();
        if (rows.isNotEmpty) {
          products = rows
              .map(
                (m) => Product(
                  id: m['id']?.toString() ?? '',
                  name: m['name']?.toString() ?? 'Product',
                  category: m['category']?.toString() ?? 'Other',
                  price: (m['price'] as num?)?.toInt() ?? 0,
                  icon: m['icon']?.toString() ?? '🏏',
                ),
              )
              .where((p) => p.id.isNotEmpty)
              .toList();
        }
      } catch (_) {
        // Offline: keep the bundled catalogue as a fallback.
      }
    }
    if (!mounted) return;
    setState(() {
      _products = products;
      final valid = _products.map((p) => p.id).toSet();
      _cart
        ..clear()
        ..addAll(cart..removeWhere((key, _) => !valid.contains(key)));
      _loading = false;
    });
  }

  List<String> get _categories => [
    'All',
    ...{for (final p in _products) p.category},
  ];

  List<Product> get _visible => _category == 'All'
      ? _products
      : _products.where((p) => p.category == _category).toList();

  int get _count => _cart.values.fold(0, (a, b) => a + b);
  int get _total => _cart.entries.fold(
    0,
    (sum, e) => sum + (_productById(e.key).price * e.value),
  );

  Future<void> _soon() => showComingSoon(
    context,
    feature: 'ActiScore Store',
    body:
        'Kits, balls and gear will be on sale here soon. Browse what is '
        'coming, and we will let you know in the app when the Store opens.',
  );

  Future<void> _add(Product p) async {
    setState(() => _cart[p.id] = (_cart[p.id] ?? 0) + 1);
    await _store.saveCart(_cart);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('${p.name} added'),
          duration: const Duration(milliseconds: 900),
        ),
      );
  }

  Future<void> _openCart() async {
    final isPro = AppScope.of(context).isPro;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: StatefulBuilder(
          builder: (context, setSheet) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Your cart',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '${_cart.values.fold(0, (a, b) => a + b)} items',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_cart.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      'Cart is empty.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else ...[
                  ..._cart.entries.map((e) {
                    final p = _productById(e.key);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Text(p.icon, style: const TextStyle(fontSize: 22)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  '₹${p.price}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () async {
                              setState(() {
                                final q = (_cart[e.key] ?? 1) - 1;
                                if (q <= 0) {
                                  _cart.remove(e.key);
                                } else {
                                  _cart[e.key] = q;
                                }
                              });
                              await _store.saveCart(_cart);
                              setSheet(() {});
                            },
                            icon: const Icon(
                              Icons.remove_circle_outline,
                              size: 18,
                            ),
                          ),
                          Text(
                            '${e.value}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    );
                  }),
                  const Divider(height: 24),
                  Row(
                    children: [
                      Text(
                        'Delivery',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        isPro ? 'Free (Pro)' : '₹49',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isPro ? AppColors.green : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Text(
                        'Total',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      Text(
                        '₹${_total + (isPro ? 0 : 49)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      final messenger = ScaffoldMessenger.of(context);
                      Map<String, dynamic>? order;
                      try {
                        order = await _store.checkoutDemo(
                          Map<String, int>.from(_cart),
                        );
                      } catch (_) {
                        // Offline / guest: fall through to the local demo message.
                      }
                      _cart.clear();
                      await _store.saveCart(_cart);
                      navigator.pop();
                      if (mounted) {
                        setState(() {});
                        final total = order?['total'];
                        final message = total != null
                            ? 'Demo order placed · total ₹$total (no payment taken)'
                            : 'Order placed (demo checkout — no payment wired)';
                        messenger.showSnackBar(SnackBar(content: Text(message)));
                      }
                    },
                    child: const Text('Place order'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isPro = AppScope.of(context).isPro;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Store'),
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                tooltip: kStoreLive ? 'Cart' : 'Cart (coming soon)',
                onPressed: kStoreLive ? _openCart : _soon,
                icon: const Icon(Icons.shopping_bag_outlined),
              ),
              if (kStoreLive && _count > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.red,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$_count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: _loading
          ? const StoreSkeleton()
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                16,
                4,
                16,
                AppLayout.navClearance,
              ),
              children: staggeredChildren([
                if (!kStoreLive) ...[
                  Container(
                    key: const Key('store-coming-soon'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.amber.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.amber.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_clock_rounded,
                          color: AppColors.amber,
                          size: 26,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'The Store opens soon. Have a look at what is coming; '
                            'ordering will be live in an upcoming update.',
                            style: TextStyle(
                              color: scheme.onSurface,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: isPro
                      ? null
                      : () => showComingSoon(context, feature: 'ActiScore PRO'),
                  child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.workspace_premium_rounded,
                        color: AppColors.amber,
                        size: 30,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isPro
                                  ? 'Pro member pricing'
                                  : 'Go Pro for free delivery',
                              style: TextStyle(
                                color: scheme.onSurface,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Member discounts on kits and match balls.',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!isPro) const SoonTag(),
                    ],
                  ),
                ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: _categories
                        .map(
                          (c) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(c),
                              selected: _category == c,
                              onSelected: (_) => setState(() => _category = c),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: _visible.length,
                  itemBuilder: (context, i) {
                    final p = _visible[i];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Center(
                                child: Text(
                                  p.icon,
                                  style: const TextStyle(fontSize: 40),
                                ),
                              ),
                            ),
                            Text(
                              p.category.toUpperCase(),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              p.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Text(
                                  '₹${p.price}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                  ),
                                ),
                                const Spacer(),
                                SizedBox(
                                  height: 28,
                                  child: IconButton.filled(
                                    padding: EdgeInsets.zero,
                                    tooltip: kStoreLive
                                        ? 'Add ${p.name}'
                                        : '${p.name} (coming soon)',
                                    style: IconButton.styleFrom(
                                      backgroundColor: kStoreLive
                                          ? AppColors.red
                                          : scheme.surfaceContainerHighest,
                                      foregroundColor: kStoreLive
                                          ? Colors.white
                                          : scheme.onSurfaceVariant,
                                    ),
                                    onPressed: kStoreLive
                                        ? () => _add(p)
                                        : _soon,
                                    icon: Icon(
                                      kStoreLive
                                          ? Icons.add
                                          : Icons.lock_rounded,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ]),
            ),
    );
  }
}
