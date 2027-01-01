import 'package:flutter/material.dart';

import 'community_list_screen.dart';
import 'go_live_camera_screen.dart';
import 'go_live_phone_screen.dart';
import 'phone_go_live_screen.dart';
import 'theme.dart';
import 'video_link_screen.dart';

/// Every "Go live" button opens the chooser: phone or camera.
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
              picture: 'assets/live/mobile.webp',
              onTap: () => open(const GoLivePhoneScreen()),
            ),
            _Way(
              title: 'Via Professional Camera',
              picture: 'assets/live/camera.webp',
              onTap: () => open(const GoLiveCameraScreen()),
            ),
            Material(
              color: AppColors.iosCard,
              shape: StadiumBorder(
                side: BorderSide(color: AppColors.iosHairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => open(
                  const CommunityListScreen(
                    category: CommunityCategory.streamers,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 15,
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Looking for live streamers?',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Find here',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.teal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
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

/// One way to stream: a photo with its name on it.
class _Way extends StatelessWidget {
  const _Way({
    required this.title,
    required this.picture,
    required this.onTap,
  });

  final String title;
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
        child: AspectRatio(
          aspectRatio: 1000 / 560,
          child: Ink.image(
            image: AssetImage(picture),
            fit: BoxFit.cover,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0x00000000), Color(0xB8000000)],
                  begin: Alignment(0, 0.1),
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 12, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 28,
                      color: Colors.white,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
