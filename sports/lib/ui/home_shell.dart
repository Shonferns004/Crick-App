import 'package:flutter/material.dart';

import 'community_screen.dart';
import 'cricket_screen.dart';
import 'home_screen.dart';
import 'looking_screen.dart';
import 'store_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  int _generation = 0;
  bool _floating = false;

  void _select(int i) {
    if (i == _index) {
      setState(() => _generation++);
      return;
    }
    setState(() {
      _index = i;
      _generation++;
      _floating = false;
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final floating = n.metrics.pixels > 12;
    if (floating != _floating) {
      setState(() => _floating = floating);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final pages = [
      HomeScreen(key: ValueKey('home$_generation')),
      LookingScreen(key: ValueKey('looking$_generation')),
      CricketScreen(key: ValueKey('cricket$_generation')),
      CommunityScreen(key: ValueKey('community$_generation')),
      StoreScreen(key: ValueKey('store$_generation')),
    ];
    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        margin: EdgeInsets.fromLTRB(
          _floating ? 16 : 0,
          0,
          _floating ? 16 : 0,
          _floating ? 10 + bottomInset : 0,
        ),
        padding: EdgeInsets.only(bottom: _floating ? 0 : bottomInset),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(_floating ? 24 : 0),
          border: Border.all(
            color: _floating ? scheme.outlineVariant.withValues(alpha: 0.9) : Colors.transparent,
          ),
          boxShadow: _floating
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : const [],
        ),
        child: MediaQuery.removePadding(
          context: context,
          removeBottom: true,
          child: NavigationBar(
            height: 66,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            selectedIndex: _index,
            onDestinationSelected: _select,
            destinations: [
              const NavigationDestination(
                  icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
              const NavigationDestination(
                  icon: Icon(Icons.person_search_outlined),
                  selectedIcon: Icon(Icons.person_search_rounded),
                  label: 'Looking'),
              const NavigationDestination(
                  icon: Icon(Icons.sports_cricket_outlined),
                  selectedIcon: Icon(Icons.sports_cricket_rounded),
                  label: 'Cricket'),
              const NavigationDestination(
                  icon: Icon(Icons.people_outline_rounded),
                  selectedIcon: Icon(Icons.people_rounded),
                  label: 'Community'),
              const NavigationDestination(
                  icon: Icon(Icons.storefront_outlined),
                  selectedIcon: Icon(Icons.storefront_rounded),
                  label: 'Store'),
            ],
          ),
        ),
      ),
    );
  }
}
