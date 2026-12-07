import 'package:flutter/material.dart';

import 'community_screen.dart';
import 'cricket_screen.dart';
import 'floating_tab_bar.dart';
import 'home_screen.dart';
import 'store_screen.dart';
import 'watch_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final ValueNotifier<bool> _navCompact = ValueNotifier(false);

  @override
  void dispose() {
    _navCompact.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i == _index) return;
    setState(() => _index = i);
    _navCompact.value = false;
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    _navCompact.value = notification.metrics.pixels > 24;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // Order must match kFloatingTabs: Home, Cricket, Watch, Community, Store.
    final pages = <Widget>[
      const HomeScreen(),
      const CricketScreen(),
      WatchScreen(isActive: _index == 2),
      const CommunityScreen(),
      const StoreScreen(),
    ];
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: IndexedStack(
                index: _index,
                children: [
                  for (var i = 0; i < pages.length; i++)
                    // Pause pulses/tickers in tabs that are not visible.
                    TickerMode(
                      enabled: i == _index,
                      child: RepaintBoundary(child: pages[i]),
                    ),
                ],
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _navCompact,
            builder: (context, compact, _) => FloatingTabBar(
              index: _index,
              compact: compact,
              onSelect: _select,
            ),
          ),
        ],
      ),
    );
  }
}
