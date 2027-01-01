import 'package:flutter/material.dart';

import '../data/looking_api.dart';
import 'ball_icon.dart';
import 'flow_glass.dart';
import 'person_avatar.dart';
import 'start_match_shared.dart';

/// The drawing of a kind, pale on its cards.
IconData lookingIcon(LookingKind kind) => switch (kind) {
  LookingKind.match => Icons.sports_cricket_outlined,
  LookingKind.team => Icons.groups_outlined,
  LookingKind.player => Icons.person_outline_rounded,
  LookingKind.tournament => Icons.emoji_events_outlined,
  LookingKind.teams => Icons.diversity_3_outlined,
  LookingKind.ground => Icons.stadium_outlined,
  LookingKind.umpire => Icons.sports_outlined,
  LookingKind.scorer => Icons.scoreboard_outlined,
  LookingKind.commentator => Icons.mic_none_rounded,
  LookingKind.streamer => Icons.live_tv_rounded,
};

/// "2 hours ago".
String lookingAge(DateTime? at, {DateTime? now}) {
  if (at == null) return 'Just now';
  final past = (now ?? DateTime.now()).difference(at);
  String ago(int n, String what) => '$n $what${n == 1 ? '' : 's'} ago';
  if (past.inMinutes < 1) return 'Just now';
  if (past.inMinutes < 60) return ago(past.inMinutes, 'minute');
  if (past.inHours < 24) return ago(past.inHours, 'hour');
  return ago(past.inDays, 'day');
}

/// One post of the "Looking for" page.
class LookingCard extends StatelessWidget {
  const LookingCard({
    super.key,
    required this.post,
    this.mine = false,
    this.onTap,
    this.onAnswer,
  });

  final LookingPost post;
  final bool mine;
  final VoidCallback? onTap;

  /// Message or Contact; without it there is no button.
  final VoidCallback? onAnswer;

  @override
  Widget build(BuildContext context) {
    final facts = post.details == null
        ? [if (post.body != post.title) post.body]
        : post.facts;
    final shape = BorderRadius.circular(16);
    return Material(
      color: flowSurface,
      shape: RoundedRectangleBorder(
        borderRadius: shape,
        side: BorderSide(color: flowLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned(
              top: 12,
              right: 12,
              child: Icon(
                lookingIcon(post.kind),
                size: 62,
                color: flowText.withValues(alpha: 0.06),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 15, 14, 12),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PersonAvatar(
                        name: post.author,
                        url: post.avatarUrl,
                        radius: 19,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              // Clear of the drawing.
                              padding: const EdgeInsets.only(right: 60),
                              child: flowWords(
                                post.sentence,
                                const TextStyle(fontSize: 14, height: 1.35),
                              ),
                            ),
                            const SizedBox(height: 11),
                            for (final fact in facts) _Fact(fact),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (lookingBalls[post.details?.ball] case final ball?) ...[
                        BallIcon(ball, size: 15),
                        Container(
                          width: 1,
                          height: 12,
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          color: flowLine,
                        ),
                      ],
                      Expanded(
                        child: Text(
                          [
                            lookingAge(post.createdAt),
                            if (post.city.isNotEmpty) post.city,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: flowMuted),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (mine)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Text(
                            'Your post',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: flowTeal,
                            ),
                          ),
                        )
                      else if (onAnswer != null)
                        _AnswerPill(
                          icon: post.byWhatsApp
                              ? Icons.call_outlined
                              : Icons.chat_outlined,
                          label: post.byWhatsApp ? 'Contact' : 'Message',
                          onTap: onAnswer!,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('•', style: TextStyle(height: 1.35, color: flowMuted)),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
        ),
      ],
    ),
  );
}

class _AnswerPill extends StatelessWidget {
  const _AnswerPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          color: flowSurfaceHigh,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: flowLine),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: flowText),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ),
  );
}
