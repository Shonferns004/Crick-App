import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import '../state/unread.dart';
import 'chat_screen.dart';
import 'discover_screen.dart';
import 'person_avatar.dart';
import 'public_tournament_screen.dart';
import 'registration_status_screen.dart';
import 'scoring_screen.dart';
import 'tournament_detail_screen.dart';
import 'widgets.dart';

bool isRegistrationUpdate(SocialNotification item) =>
    item.type.startsWith('tournament.registration_') &&
    (item.entityId ?? '').isNotEmpty;

/// New schedule, changed match time or match reminder for a captain.
bool isScheduleUpdate(SocialNotification item) =>
    const {
      'tournament.fixtures_published',
      'tournament.fixture_changed',
      'match.reminder_due',
    }.contains(item.type) &&
    item.title.isNotEmpty &&
    (item.entityId ?? '').isNotEmpty;

/// A message request, its acceptance or a new message.
bool isMessageUpdate(SocialNotification item) =>
    item.type.startsWith('message.') && (item.entityId ?? '').isNotEmpty;

Future<void> openMessageUpdate(BuildContext context, SocialNotification item) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(conversationId: item.entityId!),
      ),
    );

/// Somebody asks this person to go on with the scoring of a match.
bool isScorerInvite(SocialNotification item) =>
    item.type == 'match.scorer_invited' && (item.entityId ?? '').isNotEmpty;

Future<void> openScorerInvite(BuildContext context, SocialNotification item) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ScoringScreen(matchId: item.entityId!)),
    );

bool isTournamentUpdate(SocialNotification item) =>
    isRegistrationUpdate(item) || isScheduleUpdate(item);

/// Opens the next step for a team entry update: the entry itself for the
/// captain, the tournament for the organiser.
Future<void> openRegistrationUpdate(
  BuildContext context,
  SocialNotification item,
) async {
  final tournamentId = item.entityId ?? '';
  final navigator = Navigator.of(context);
  if (isScheduleUpdate(item)) {
    await navigator.push(
      MaterialPageRoute(
        builder: (_) => PublicTournamentScreen(
          tournamentId: tournamentId,
          initialTab: 'fixtures',
        ),
      ),
    );
    return;
  }
  if (item.type != 'tournament.registration_submitted') {
    await navigator.push(
      MaterialPageRoute(
        builder: (_) => RegistrationStatusScreen(tournamentId: tournamentId),
      ),
    );
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  try {
    final tournament = await withV1AuthRetry(
      AppScope.of(context),
      (token) => TournamentApi().get(token, tournamentId),
    );
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute(
        builder: (_) => TournamentDetailScreen(
          tournament: tournament,
          initialTab: 'Registrations',
        ),
      ),
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open this tournament.')),
    );
  }
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _api = DiscoveryApi();
  List<SocialNotification> _items = [];
  bool _loading = true;
  String? _error;

  String? get _token => AppScope.of(context).session?.token;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _error == null) _load();
  }

  Future<void> _load() async {
    final token = _token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in required.';
      });
      return;
    }
    try {
      final items = await _api.notifications(token);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _error = null;
      });
      _api
          .markNotificationsRead(token)
          .then((_) => refreshUnread())
          .catchError((_) {});
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is DiscoveryApiException
            ? error.message
            : 'Could not load notifications.';
      });
    }
  }

  Future<void> _open(SocialNotification item) => isMessageUpdate(item)
      ? openMessageUpdate(context, item)
      : isScorerInvite(item)
      ? openScorerInvite(context, item)
      : isTournamentUpdate(item)
      ? openRegistrationUpdate(context, item)
      : _openActor(item);

  Future<void> _openActor(SocialNotification item) async {
    final token = _token;
    if (token == null || item.actorId.isEmpty) return;
    try {
      final profile = await _api.profile(token, item.actorId);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              DiscoveryProfileScreen(initial: profile, token: token),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open this profile.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Mark all read',
            onPressed: () async {
              final token = _token;
              if (token == null) return;
              await _api.markNotificationsRead(token);
              if (mounted) _load();
            },
            icon: const Icon(Icons.done_all_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ListView(
              children: [
                const SizedBox(height: 50),
                EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load notifications',
                  body: _error!,
                  action: FilledButton.icon(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                      _load();
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                  ),
                ),
              ],
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 50),
                        EmptyState(
                          icon: Icons.notifications_none_rounded,
                          title: 'All caught up',
                          body: 'New followers and cricket updates will appear here.',
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        final isFollow = item.type == 'follow';
                        return Material(
                          color: item.isRead
                              ? scheme.surfaceContainer
                              : scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _open(item),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  PersonAvatar(
                                    name: '',
                                    url: item.actorAvatarUrl,
                                    radius: 21,
                                    fallback: Icon(
                                            isFollow
                                                ? Icons.person_add_alt_1_rounded
                                                : isMessageUpdate(item)
                                                ? Icons.chat_bubble_outline_rounded
                                                : isScorerInvite(item)
                                                ? Icons.edit_note_rounded
                                                : Icons.notifications_rounded,
                                            color: scheme.primary,
                                            size: 20,
                                          ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isFollow
                                              ? '${item.actorName} started following you'
                                              : item.title.isNotEmpty
                                              ? item.title
                                              : 'New cricket update',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (!isFollow)
                                          Text(
                                            item.message.isNotEmpty
                                                ? item.message
                                                : item.actorName,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        Text(
                                          _relativeTime(item.createdAt),
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!item.isRead)
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: scheme.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }

  String _relativeTime(int millis) {
    if (millis <= 0) return '';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(millis),
    );
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${(diff.inDays / 7).floor()}w ago';
  }
}
