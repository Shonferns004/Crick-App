import 'package:flutter/material.dart';

import '../data/guides.dart';
import 'go_live_chooser.dart';
import 'go_live_parts.dart';
import 'guide_film.dart';
import 'obs_dashboard_screen.dart';
import 'theme.dart';

/// "Via Professional Camera": the overlay for OBS on a computer.
class GoLiveCameraScreen extends StatelessWidget {
  const GoLiveCameraScreen({super.key});

  static const _facts = [
    (
      Icons.scoreboard_outlined,
      'Score bar and ticker',
      'They change with every ball the scorer enters.',
    ),
    (
      Icons.bolt_rounded,
      'FOUR, SIX and OUT',
      'They play on their own, a few seconds after the ball.',
    ),
    (
      Icons.link_rounded,
      'One link for the match',
      'Paste it in OBS once. There is nothing to change during the game.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: AppColors.textMuted,
    );
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('Via Professional Camera'),
        ),
        actions: const [LiveContactButton()],
      ),
      bottomNavigationBar: LiveBottomBar(
        other: 'Link YouTube live',
        onOther: () => openVideoLinkPicker(context),
        main: 'Start streaming',
        onMain: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const ObsDashboardScreen(embedded: true),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          const Text(
            'You have access to',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          Text(
            'ActiScore Ticker',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 31,
              height: 1.2,
              fontWeight: FontWeight.w900,
              color: AppColors.teal,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Broadcast-style overlays for cricket streams',
            textAlign: TextAlign.center,
            style: muted,
          ),
          const SizedBox(height: 18),
          const PictureCarousel(pictures: overlayPictures),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
            decoration: BoxDecoration(
              color: AppColors.iosCard,
              borderRadius: BorderRadius.circular(AppRadii.lg),
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: Column(
              children: [
                for (final (icon, title, text) in _facts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 22, color: AppColors.teal),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(text, style: muted),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      const GuideFilmScreen(guide: Guide.captureSetup),
                ),
              ),
              child: const Text('Know more'),
            ),
          ),
          Text(
            'You need a computer with OBS Studio. Only the organiser of a '
            'match, or a streamer they added, can show its video in ActiScore.',
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
      ),
    );
  }
}
