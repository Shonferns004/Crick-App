import 'dart:async';

import 'package:flutter/material.dart';

import '../data/cricket_career.dart';
import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/player_api.dart';
import '../data/repository.dart';
import '../data/shared_link.dart';
import '../state/app_state.dart';
import 'chat_screen.dart';
import 'community_request.dart';
import 'cricket_profile_screen.dart';
import 'person_avatar.dart';
import 'player_performance_screen.dart';
import 'share_sheet.dart';
import 'theme.dart';

/// What is known about a player and everything they have done.
typedef PlayerFacts = ({PlayerCard card, CricketCareer career});

/// Without a connection the scorecards on this phone are still shown.
Future<PlayerFacts> loadPlayer(
  CricketRepository repo, {
  required String playerId,
  required String name,
  PlayerApi api = const PlayerApi(),
}) async {
  PlayerCard card;
  try {
    card = await api.card(playerId);
  } catch (_) {
    card = PlayerCard(id: playerId, name: name, playerIds: {playerId});
  }
  return (
    card: card,
    career: await CricketCareer.build(
      repo: repo,
      playerId: playerId,
      samePerson: card.playerIds,
      fallbackName: name,
    ),
  );
}

/// The card that opens when a player is tapped.
Future<void> showPlayerCard(
  BuildContext context, {
  required String playerId,
  required String name,
  PlayerApi api = const PlayerApi(),
}) {
  final facts = loadPlayer(
    AppScope.of(context).repository,
    playerId: playerId,
    name: name,
    api: api,
  );
  return showDialog<void>(
    context: context,
    builder: (_) => _PlayerDialog(name: name, facts: facts),
  );
}

void openPlayerInsights(
  BuildContext context,
  PlayerCard card,
  CricketCareer career, {
  bool compare = false,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => PlayerPerformanceScreen(
      initialCareer: career,
      initialProfile: card.profile,
      compare: compare,
    ),
  ),
);

/// Opens the chat with the player, or asks them first.
Future<void> messagePlayer(BuildContext context, PlayerCard card) async {
  final known = card.conversationId;
  final navigator = Navigator.of(context);
  final chat = known != null
      ? null
      : await askPlayer(
          context,
          card.name,
          (text, clientId) =>
              const PlayerApi().message(card.id, text, clientId),
        );
  if (known == null && chat == null) return;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) =>
          ChatScreen(conversationId: known ?? chat!.id, initial: chat),
    ),
  );
}

Future<void> sharePlayer(
  BuildContext context,
  PlayerCard card,
  CricketCareer career,
) {
  final username = card.user?.username ?? '';
  return showShareSheet(
    context,
    title: card.name,
    lines: [
      [
        if (card.teamName.isNotEmpty) card.teamName,
        if (card.city.isNotEmpty) card.city,
      ].join(' · '),
      'Matches ${career.matches} · Runs ${career.runs} · '
          'Wickets ${career.bowling.wickets}',
    ],
    link: publicLink(
      username.isEmpty ? '/' : '/p/${Uri.encodeComponent(username)}',
    ),
  );
}

/// The player's photo, or the first letter of their name.
class PlayerPhoto extends StatelessWidget {
  const PlayerPhoto({super.key, required this.name, required this.url});

  final String name;
  final String url;

  @override
  Widget build(BuildContext context) {
    final letter = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2B3A44), Color(0xFF172027)],
        ),
      ),
      child: Center(
        child: Text(
          name.trim().isEmpty
              ? '?'
              : name.trim().characters.first.toUpperCase(),
          style: const TextStyle(
            fontSize: 96,
            fontWeight: FontWeight.w800,
            color: Colors.white70,
          ),
        ),
      ),
    );
    return PersonPicture(url: url, fallback: letter, animate: true);
  }
}

/// A round button that stays readable on a photo.
class PhotoButton extends StatelessWidget {
  const PhotoButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      backgroundColor: const Color(0xB3101214),
      foregroundColor: Colors.white,
    ),
    icon: Icon(icon, size: 20),
  );
}

/// The small rounded buttons beside a player's name.
class PlayerPill extends StatelessWidget {
  const PlayerPill({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      backgroundColor: AppColors.iosCardElevated,
      foregroundColor: AppColors.textPrimary,
      disabledBackgroundColor: AppColors.iosCardElevated,
      disabledForegroundColor: AppColors.grey,
      shape: StadiumBorder(
        side: BorderSide(color: AppColors.iosHairline),
      ),
      textStyle: const TextStyle(
        fontFamily: AppFonts.body,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
    ),
    child: Text(label),
  );
}

/// Follows or unfollows the account behind a player.
class PlayerFollowButton extends StatefulWidget {
  const PlayerFollowButton({super.key, required this.userId});

  final String userId;

  @override
  State<PlayerFollowButton> createState() => _PlayerFollowButtonState();
}

class _PlayerFollowButtonState extends State<PlayerFollowButton> {
  final _api = DiscoveryApi();
  bool _following = false;
  bool _busy = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_run((token) => _api.followStatus(token, widget.userId)));
  }

  Future<void> _run(
    Future<FollowStatus> Function(String token) ask, {
    bool say = false,
  }) async {
    final token = AppScope.of(context).session?.token;
    final messenger = ScaffoldMessenger.of(context);
    if (token == null) return;
    if (!_busy) setState(() => _busy = true);
    try {
      final status = await ask(token);
      if (mounted) setState(() => _following = status.isFollowing);
    } catch (error) {
      if (say && mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(error, 'Could not update this follow.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PlayerPill(
    label: _following ? 'Following' : 'Follow',
    onPressed: _busy
        ? null
        : () => _run(
            (token) => _following
                ? _api.unfollow(token, widget.userId)
                : _api.follow(token, widget.userId),
            say: true,
          ),
  );
}

class _PlayerDialog extends StatelessWidget {
  const _PlayerDialog({required this.name, required this.facts});

  final String name;
  final Future<PlayerFacts> facts;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: AppColors.iosCard,
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: FutureBuilder(
        future: facts,
        builder: (context, answer) =>
            SingleChildScrollView(child: _content(context, answer.data)),
      ),
    ),
  );

  Widget _content(BuildContext context, PlayerFacts? facts) {
    final card = facts?.card;
    final career = facts?.career;
    final about = [
      if (card != null && card.city.isNotEmpty) card.city,
      if (card != null && card.views > 0)
        '${card.views} view${card.views == 1 ? '' : 's'}',
    ].join('  |  ');
    // Over the page the person came from, so "back" returns there.
    void leave(void Function(BuildContext page) open) {
      final navigator = Navigator.of(context);
      navigator.pop();
      open(navigator.context);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: (MediaQuery.sizeOf(context).height * 0.36).clamp(170, 330),
          child: Stack(
            fit: StackFit.expand,
            children: [
              PlayerPhoto(name: name, url: card?.avatarUrl ?? ''),
              if (card != null && career != null)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Row(
                    children: [
                      if (card.canBeContacted)
                        PhotoButton(
                          icon: Icons.chat_outlined,
                          tooltip: 'Message',
                          onPressed: () => messagePlayer(context, card),
                        ),
                      PhotoButton(
                        icon: Icons.reply_rounded,
                        tooltip: 'Share',
                        onPressed: () => sharePlayer(context, card, career),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (about.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  about,
                  style: TextStyle(fontSize: 12, color: AppColors.grey2),
                ),
              ],
              const SizedBox(height: 12),
              if (card == null || career == null)
                const Padding(
                  padding: EdgeInsets.all(36),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (card.canBeContacted)
                      PlayerFollowButton(userId: card.user!.id),
                    PlayerPill(
                      label: 'Insights',
                      onPressed: () => leave(
                        (page) => openPlayerInsights(page, card, career),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final (i, (label, value)) in [
                      ('Matches', career.matches),
                      ('Runs', career.runs),
                      ('Wickets', career.bowling.wickets),
                    ].indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _Number(label: label, value: value),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          backgroundColor: AppColors.iosCardElevated,
                          foregroundColor: AppColors.textPrimary,
                        ),
                        onPressed: () => leave(
                          (page) => openPlayerInsights(
                            page,
                            card,
                            career,
                            compare: true,
                          ),
                        ),
                        child: const Text('Compare', maxLines: 1),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 46),
                        ),
                        onPressed: () => leave(
                          (page) => Navigator.of(page).push(
                            MaterialPageRoute<void>(
                              builder: (_) => CricketProfileScreen(
                                player: card,
                                career: career,
                              ),
                            ),
                          ),
                        ),
                        child: const Text('Full stats', maxLines: 1),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Number extends StatelessWidget {
  const _Number({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.iosHairline),
    ),
    child: Column(
      children: [
        FittedBox(
          child: Text(
            '$value',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: AppColors.grey2),
        ),
      ],
    ),
  );
}
