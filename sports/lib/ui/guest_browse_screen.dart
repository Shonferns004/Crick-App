import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'app_link.dart';
import 'live_videos.dart';
import 'match_video_screen.dart';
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
    if (route == null ||
        route.startsWith('/invite') ||
        route.contains('?scorer=')) {
      return;
    }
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
    await Future.wait([future, LiveVideos.refresh(force: true)]);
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
        child: LiveVideosBuilder(builder: (context, videos) => FutureBuilder<List<RemoteLive>>(
          future: _live,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final live = snapshot.data ?? const <RemoteLive>[];
            // Matches with a video that are not being scored are shown too.
            final scored = {for (final match in live) match.matchId};
            final others = [
              for (final video in videos.values)
                if (!scored.contains(video.matchId)) video,
            ];
            if (live.isEmpty && others.isEmpty) {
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
              itemCount: live.length + others.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                if (index >= live.length) {
                  final video = others[index - live.length];
                  return _card(
                    title: video.title,
                    subtitle: 'Live video',
                    video: true,
                    onTap: () => openMatchVideo(context, video),
                  );
                }
                final match = live[index];
                final video = videos[match.matchId];
                final title = '${match.teamA} vs ${match.teamB}';
                return _card(
                  title: title,
                  subtitle: '${match.score} (${match.overs} ov) · RR ${match.runRate.toStringAsFixed(2)}',
                  video: video != null,
                  onTap: () => video != null
                      ? openMatchVideo(context, video)
                      : Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MatchVideoScreen(matchId: match.matchId, title: title),
                          ),
                        ),
                );
              },
            );
          },
        )),
      ),
    );
  }

  Widget _card({
    required String title,
    required String subtitle,
    required bool video,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.circle, size: 10, color: AppColors.liveRed),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (video) const VideoTag() else Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
