import 'package:flutter/material.dart';

import '../data/guides.dart';
import '../data/shared_link.dart';
import 'go_live_parts.dart';
import 'guide_film.dart';
import 'obs_dashboard_screen.dart';
import 'support_sheet.dart';
import 'theme.dart';

/// "Via Capture": any camera with HDMI, through a small USB capture card.
class GoLiveCaptureScreen extends StatefulWidget {
  const GoLiveCaptureScreen({super.key});

  @override
  State<GoLiveCaptureScreen> createState() => _GoLiveCaptureScreenState();
}

class _GoLiveCaptureScreenState extends State<GoLiveCaptureScreen> {
  static const _features = [
    (
      'Your own camera',
      'A handycam, a DSLR or an action camera. It only needs an HDMI output.',
    ),
    (
      'Plug it in',
      'The capture card turns HDMI into USB. The computer sees it like a '
          'webcam.',
    ),
    (
      'Cricket score on top',
      'Score bar, ticker, FOUR, SIX and OUT come from your scorer, ball by '
          'ball.',
    ),
    (
      'More than one camera',
      'Add a second card for the other end and switch between them in OBS.',
    ),
  ];

  static const _people = [
    (
      'banner-mountain-ground',
      'Ground owners & venue managers',
      'One fixed camera at your ground, and every booking can be a live match.',
    ),
    (
      'banner-floodlights',
      'Tournament organisers',
      'All matches of the cup in one place, live and to watch again.',
    ),
    (
      'banner-batter',
      'Clubs & academies',
      'Families watch from home, and players look at their game again.',
    ),
    (
      'banner-sunset-ground',
      'Streaming teams',
      'Your cameras and mixer, with the ActiScore overlay as one more source.',
    ),
  ];

  static const _needs = [
    (Icons.videocam_rounded, 'Camera with HDMI'),
    (Icons.cable_rounded, 'HDMI cable'),
    (Icons.usb_rounded, 'USB capture card'),
    (Icons.laptop_rounded, 'Computer with OBS'),
    (Icons.wifi_rounded, 'Fast internet'),
    (Icons.power_rounded, 'Power at the ground'),
  ];

  @override
  void initState() {
    super.initState();
    Guide.load();
  }

  void _start() => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => const ObsDashboardScreen(embedded: true)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Via Capture')),
    bottomNavigationBar: LiveBottomBar(
      other: 'Ask us',
      onOther: () => showSupportContact(context),
      main: 'Start streaming',
      onMain: _start,
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        const _Hero(),
        LiveSection(
          title: 'Features that matter',
          child: _CardRow(
            children: [
              for (final (i, (title, text)) in _features.indexed)
                _FeatureCard(number: '0${i + 1}', title: title, text: text),
            ],
          ),
        ),
        LiveSection(
          title: 'Designed for everyone',
          child: _CardRow(
            children: [
              for (final (photo, title, text) in _people)
                _PhotoCard(photo: photo, title: title, text: text),
            ],
          ),
        ),
        const LiveSection(
          title: 'How to install',
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: GuideFilmCard(guide: Guide.captureSetup, inHindi: false),
          ),
        ),
        const LiveSection(
          title: 'What you need',
          text: 'Any brand works. ActiScore does not sell these.',
          child: NeedTiles(_needs),
        ),
      ],
    ),
  );
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: Image.asset('assets/live/capture.webp', fit: BoxFit.cover),
      ),
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0x33000000), Color(0xE6000000)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 120, 20, 22),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              Text(
                'Cricket, captured right',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 27,
                  height: 1.15,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Use the camera you already have. A small capture card brings '
                'it into your computer, and ActiScore adds the score.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: Color(0xFFE4EAE6),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// Cards to swipe through, all as high as the highest.
class _CardRow extends StatelessWidget {
  const _CardRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            child,
          ],
        ],
      ),
    ),
  );
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.number,
    required this.title,
    required this.text,
  });

  final String number;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: 190,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      border: Border.all(color: AppColors.iosHairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          number,
          style: TextStyle(
            fontSize: 34,
            height: 1.1,
            fontWeight: FontWeight.w900,
            color: AppColors.teal.withValues(alpha: 0.55),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        Text(
          text,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppColors.textMuted,
          ),
        ),
      ],
    ),
  );
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({
    required this.photo,
    required this.title,
    required this.text,
  });

  final String photo;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppRadii.lg),
    child: SizedBox(
      width: 240,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF14352A))),
          Positioned.fill(
            child: Image.network(
              publicLink('/designs/$photo.webp'),
              fit: BoxFit.cover,
              cacheHeight: 900,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0x00000000), Color(0xE6000000)],
                  begin: Alignment(0, -0.4),
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 300),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 150, 16, 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    text,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: Color(0xFFE4EAE6),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
