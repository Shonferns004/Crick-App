import 'dart:async';

import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../state/chat_outbox.dart';
import '../state/gallery_uploads.dart';
import '../state/unread.dart';
import 'app_link.dart';
import 'community_screen.dart';
import 'cricket_screen.dart';
import 'floating_tab_bar.dart';
import 'home_screen.dart';
import 'poll_while_visible.dart';
import 'store_screen.dart';
import 'watch_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with PollWhileVisible {
  int _index = 0;
  final ValueNotifier<bool> _navCompact = ValueNotifier(false);
  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!identical(state, _state)) {
      _state?.removeListener(_onStateChanged);
      _state = state;
      state.addListener(_onStateChanged);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingRoute());
  }

  @override
  Duration get pollEvery => const Duration(minutes: 1);

  /// The badges, and whatever still has to be sent: at the start, each time
  /// the person comes back here or to the app, and once a minute.
  @override
  Future<void> poll() async {
    unawaited(ChatOutbox.instance.wake());
    unawaited(GalleryUploads.instance.wake());
    await refreshUnread();
  }

  void _onStateChanged() {
    if (_state?.pendingRoute != null) _openPendingRoute();
  }

  /// Opens an allowlisted deep-link destination after login/onboarding.
  Future<void> _openPendingRoute() async {
    if (!mounted) return;
    final state = _state;
    if (state == null) return;
    final route = state.pendingRoute;
    if (route == null) return;
    final page = pageForLink(route);
    // Consumed in any case, so that a link without a page does not loop.
    state.consumePendingRoute();
    if (page == null) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  void dispose() {
    _state?.removeListener(_onStateChanged);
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
