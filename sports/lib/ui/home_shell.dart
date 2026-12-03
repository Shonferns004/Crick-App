import 'package:flutter/material.dart';

import 'community_screen.dart';
import 'cricket_screen.dart';
import 'home_screen.dart';
import 'looking_screen.dart';
import 'store_screen.dart';
import 'theme.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  int _generation = 0;

  void _select(int i) {
    if (i == _index) {
      setState(() => _generation++);
      return;
    }
    setState(() {
      _index = i;
      _generation++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(key: ValueKey('home$_generation')),
      LookingScreen(key: ValueKey('looking$_generation')),
      CricketScreen(key: ValueKey('cricket$_generation')),
      CommunityScreen(key: ValueKey('community$_generation')),
      StoreScreen(key: ValueKey('store$_generation')),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: [
            const NavigationDestination(
                icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            const NavigationDestination(
                icon: Icon(Icons.person_search_outlined), selectedIcon: Icon(Icons.person_search_rounded), label: 'Looking'),
            NavigationDestination(
                icon: const Icon(Icons.sports_cricket_outlined),
                selectedIcon: const Icon(Icons.sports_cricket_rounded, color: AppColors.red),
                label: 'Cricket'),
            const NavigationDestination(
                icon: Icon(Icons.people_outline_rounded), selectedIcon: Icon(Icons.people_rounded), label: 'Community'),
            const NavigationDestination(
                icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront_rounded), label: 'Store'),
          ],
        ),
      ),
    );
  }
}
