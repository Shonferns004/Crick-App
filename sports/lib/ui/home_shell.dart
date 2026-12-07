import 'package:flutter/material.dart';

import 'community_screen.dart';
import 'cricket_screen.dart';
import 'home_screen.dart';
import 'store_screen.dart';
import 'staggered.dart';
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
    const pages = <Widget>[
      HomeScreen(),
      WatchScreen(),
      CricketScreen(),
      CommunityScreen(),
      StoreScreen(),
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
          _buildFloatingNav(),
        ],
      ),
    );
  }

  /// Solid black floating pill, matching the Movie-Booking admin bar.
  Widget _buildFloatingNav() {
    return ValueListenableBuilder<bool>(
      valueListenable: _navCompact,
      builder: (context, compact, _) {
        const barColor = Color(0xFF080A0D);
        const activeColor = Color(0xFFC8FF1F);
        const inactiveColor = Color(0xFFB5AFA6);

        final width = MediaQuery.sizeOf(context).width;
        final baseHorizontal = width >= 700 ? 64.0 : 30.0;
        final horizontal = baseHorizontal + (compact ? 22.0 : 0.0);
        final barHeight = compact ? 50.0 : 54.0;
        // Taller phones get a little more breathing room under the bar.
        final screenHeight = MediaQuery.sizeOf(context).height;
        final baseBottom = screenHeight >= 800 ? 30.0 : 22.0;
        final bottomMargin = baseBottom + (compact ? -4.0 : 0.0);

        Widget item(
          IconData outline,
          IconData filled,
          String label,
          int index,
        ) {
          final active = _index == index;
          return Expanded(
            child: Tooltip(
              message: label,
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => _select(index),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    width: active ? 46 : 38,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active
                          ? activeColor.withValues(alpha: 0.16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutBack,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(scale: animation, child: child),
                      ),
                      child: Icon(
                        active ? filled : outline,
                        key: ValueKey<bool>(active),
                        size: 23,
                        color: active ? activeColor : inactiveColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 10),
            child: Theme(
              data: Theme.of(context).copyWith(
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
              ),
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.fromLTRB(
                  horizontal,
                  0,
                  horizontal,
                  bottomMargin,
                ),
                child: StaggeredEntrance(
                  index: 0,
                  offset: 24,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    height: barHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: BorderRadius.circular(barHeight / 2),
                      border: Border.all(color: const Color(0xFF262C33)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 18,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        item(
                          Icons.home_outlined,
                          Icons.home_rounded,
                          'Home',
                          0,
                        ),
                        item(
                          Icons.smart_display_outlined,
                          Icons.smart_display_rounded,
                          'Watch',
                          1,
                        ),
                        item(
                          Icons.sports_cricket_outlined,
                          Icons.sports_cricket_rounded,
                          'Cricket',
                          2,
                        ),
                        item(
                          Icons.groups_outlined,
                          Icons.groups_rounded,
                          'Community',
                          3,
                        ),
                        item(
                          Icons.storefront_outlined,
                          Icons.storefront_rounded,
                          'Store',
                          4,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
