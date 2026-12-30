import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'app_link.dart';
import 'theme.dart';

/// Read-only public surface for guests. No protected operations are available
/// until the visitor signs in with WhatsApp OTP.
class GuestBrowseScreen extends StatefulWidget {
  const GuestBrowseScreen({super.key});

  @override
  State<GuestBrowseScreen> createState() => _GuestBrowseScreenState();
}

class _GuestBrowseScreenState extends State<GuestBrowseScreen> {
  late Future<List<RemoteLive>> _live;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs again whenever the app state changes, also for a link tapped while
    // the app is open.
    final state = AppScope.of(context);
    final route = state.pendingRoute;
    // Invitations need an account; they wait for the sign-in.
    if (route == null || route.startsWith('/invite')) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || state.pendingRoute != route) return;
      state.consumePendingRoute();
      final page = pageForLink(route);
      if (page == null) return;
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    });
  }

  @override
  void initState() {
    super.initState();
    _live = ApiClient().live();
  }

  Future<void> _reload() async {
    final future = ApiClient().live();
    setState(() => _live = future);
    await future;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('ActiScore — Live'),
        actions: [
          TextButton(
            onPressed: state.leaveGuest,
            child: const Text('Sign in'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: FutureBuilder<List<RemoteLive>>(
          future: _live,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final live = snapshot.data ?? const <RemoteLive>[];
            if (live.isEmpty) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 60),
                  const Icon(Icons.sports_cricket_rounded, size: 52),
                  const SizedBox(height: 12),
                  const Text(
                    'No live matches right now',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Sign in to follow teams, view scorecards and get match updates.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: live.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final match = live[index];
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.circle, size: 10, color: AppColors.liveRed),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${match.teamA} vs ${match.teamB}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${match.score} (${match.overs} ov) · RR ${match.runRate.toStringAsFixed(2)}',
                              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
