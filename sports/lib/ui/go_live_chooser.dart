import 'package:flutter/material.dart';

import 'go_live_camera_screen.dart';
import 'go_live_capture_screen.dart';
import 'go_live_phone_screen.dart';
import 'phone_go_live_screen.dart';
import 'theme.dart';
import 'video_link_screen.dart';

/// Every "Go live" button opens the chooser: phone, camera or capture device.
Future<void> showGoLive(BuildContext context) {
  return Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const GoLiveChooserScreen()));
}

/// Pick a match, then add its YouTube link.
void openVideoLinkPicker(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PhoneMatchPickerScreen(
        title: 'Link YouTube live',
        hint: 'Select the match that is on YouTube',
        pageFor: (match) => VideoLinkScreen(
          matchId: match.matchId,
          title: '${match.teamAName} vs ${match.teamBName}',
        ),
      ),
    ),
  );
}

class GoLiveChooserScreen extends StatelessWidget {
  const GoLiveChooserScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'How do you plan to live stream?',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            _Way(
              title: 'Via Mobile Phone',
              text: 'Two phones and YouTube are enough. We show you how.',
              picture: 'assets/live/mobile.webp',
              onTap: () => open(const GoLivePhoneScreen()),
            ),
            _Way(
              title: 'Via Professional Camera',
              text: 'Stream with OBS on a computer, with the score overlay.',
              picture: 'assets/live/camera.webp',
              onTap: () => open(const GoLiveCameraScreen()),
            ),
            _Way(
              title: 'Via Capture',
              text: 'Bring any HDMI camera into your stream.',
              picture: 'assets/live/capture.webp',
              onTap: () => open(const GoLiveCaptureScreen()),
            ),
            Material(
              color: AppColors.iosCard,
              borderRadius: BorderRadius.circular(AppRadii.lg),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Icon(
                  Icons.smart_display_rounded,
                  color: AppColors.liveRed,
                ),
                title: const Text(
                  'Link YouTube live',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Already streaming? Paste the link and everyone can watch it '
                  'on the match page.',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                onTap: () => openVideoLinkPicker(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One way to stream: a photo with its name below.
class _Way extends StatelessWidget {
  const _Way({
    required this.title,
    required this.text,
    required this.picture,
    required this.onTap,
  });

  final String title;
  final String text;
  final String picture;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Material(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1000 / 500,
              child: Ink.image(image: AssetImage(picture), fit: BoxFit.cover),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
