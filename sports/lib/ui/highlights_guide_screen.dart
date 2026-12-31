import 'package:flutter/material.dart';

import '../data/highlight_api.dart';
import 'highlight_widgets.dart';
import 'theme.dart';

/// How a match becomes a list of short videos, in four steps.
class HighlightsGuideScreen extends StatelessWidget {
  const HighlightsGuideScreen({super.key, this.onStart});

  /// Picks a match to add highlights to; null when nobody is signed in.
  final VoidCallback? onStart;

  static const _steps = [
    (
      Icons.podcasts_rounded,
      'Put the match on YouTube',
      'Go live with YouTube, or upload the recording later. Then add the '
          'video link to the match.',
    ),
    (
      Icons.sports_cricket_rounded,
      'Score ball by ball',
      'Every ball you score keeps its time, so its place in the video is '
          'found for you.',
    ),
    (
      Icons.star_rounded,
      'Tap the star on a big moment',
      'Choose what happened, who did it, and where the clip starts at and '
          'ends at.',
    ),
    (
      Icons.ios_share_rounded,
      'Watch and share',
      'The clip shows in the match, in the tournament and here. Send it on '
          'WhatsApp with one tap.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('How highlights work')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.xl),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const MomentPicture(
                      event: HighlightEvent.six,
                      asset: 'assets/live/mobile.webp',
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 14,
                      child: const Text(
                        'Your big moments,\nready to share',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          height: 1.15,
                          fontWeight: FontWeight.w900,
                          shadows: [Shadow(blurRadius: 12)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            for (final (i, (icon, title, text)) in _steps.indexed)
              _Step(
                number: i + 1,
                icon: icon,
                title: title,
                text: text,
                last: i == _steps.length - 1,
              ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.iosCard,
                borderRadius: BorderRadius.circular(AppRadii.lg),
                border: Border.all(color: AppColors.iosHairline),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    size: 20,
                    color: AppColors.teal,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No video yet? Mark the moments while you score. They '
                      'start to play as soon as the video link is added.',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (onStart case final start?) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: start,
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('Add highlights to a match'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.icon,
    required this.title,
    required this.text,
    required this.last,
  });

  final int number;
  final IconData icon;
  final String title;
  final String text;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.tealSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 21, color: AppColors.teal),
              ),
              if (!last)
                Expanded(
                  child: Container(width: 2, color: AppColors.iosHairline),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$number. $title',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
