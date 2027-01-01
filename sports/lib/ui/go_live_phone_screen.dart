import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/guides.dart';
import 'go_live_chooser.dart';
import 'go_live_parts.dart';
import 'guide_film.dart';
import 'phone_go_live_screen.dart';
import 'support_sheet.dart';
import 'theme.dart';

/// "Via Mobile Phone": how to stream a match with a phone, and where to start.
class GoLivePhoneScreen extends StatefulWidget {
  const GoLivePhoneScreen({super.key});

  @override
  State<GoLivePhoneScreen> createState() => _GoLivePhoneScreenState();
}

class _GoLivePhoneScreenState extends State<GoLivePhoneScreen> {
  bool _inHindi = false;

  static const _needs = [
    ('need-power', 'A power bank'),
    ('need-internet', 'Stable internet'),
    ('need-tripod', 'A tripod'),
    ('need-camera', 'A good phone camera'),
  ];

  static const _looks = <LivePicture>[
    (asset: 'assets/live/look-watch.webp', label: 'The match page, with score'),
    (asset: 'assets/live/look-home.webp', label: 'Live on Home for everyone'),
    (asset: 'assets/live/look-clips.webp', label: 'Highlights to share'),
  ];

  static const _questions = [
    (
      'Do I need a YouTube channel?',
      'Yes, the video is sent with YouTube. YouTube asks for a channel with a '
          'verified phone number, and for at least 50 subscribers to go live '
          'from a phone. The first time it can take up to 24 hours until '
          'YouTube allows it, so set it up the day before.',
    ),
    (
      'How fast should the internet be?',
      'For HD, about 4 Mbps upload. That is close to 2 GB in an hour. Test it '
          'at the ground before the toss.',
    ),
    (
      'Is the score on the video?',
      'In ActiScore the live score is right below the video. To put it on the '
          'video itself, use Via Professional Camera with a computer.',
    ),
    (
      'Can somebody else look after the video?',
      'Yes. Add them to your tournament as a streamer. The second film above '
          'shows how.',
    ),
    (
      'Can people watch it later?',
      'Yes. YouTube keeps the recording on your channel, and it stays on the '
          'match page.',
    ),
    (
      'What is "Record video"?',
      'It films the match on this phone with the score on the picture. The '
          'video is saved on the phone and is not live.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    Guide.load();
  }

  void _start() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _StartSheet(page: context),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: const Text('Via Mobile Phone'),
      actions: const [LiveContactButton()],
    ),
    bottomNavigationBar: LiveBottomBar(
      other: 'Record video',
      onOther: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const PhoneMatchPickerScreen())),
      main: 'Start streaming',
      onMain: _start,
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _inHindi ? 'लाइव जाने की गाइड' : 'Your guide to going live',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  height: 1.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Center(
                child: TextButton.icon(
                  onPressed: () => setState(() => _inHindi = !_inHindi),
                  icon: const Icon(Icons.translate_rounded, size: 18),
                  label: Text(
                    _inHindi ? 'Watch in English' : 'Watch in Hindi · हिन्दी',
                  ),
                ),
              ),
              const SizedBox(height: 6),
              GuideFilmCard(
                guide: Guide.goLive,
                inHindi: _inHindi,
                number: '01',
              ),
              GuideFilmCard(
                guide: Guide.addStreamers,
                inHindi: _inHindi,
                number: '02',
              ),
            ],
          ),
        ),
        const LiveSection(
          title: 'All you',
          accent: 'need is',
          text: 'Also a second phone to score, and a YouTube channel.',
          child: NeedPictures(_needs),
        ),
        const LiveSection(
          title: 'How does it',
          accent: 'look?',
          text: 'What everyone sees in ActiScore while you stream.',
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: PictureCarousel(pictures: _looks, aspectRatio: 4 / 3),
          ),
        ),
        const LiveSection(title: 'FAQ\'s', child: LiveQuestions(_questions)),
        const LiveSection(
          title: 'Contact us',
          text: 'Stuck at the ground? Write to us.',
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SupportOptions(),
          ),
        ),
      ],
    ),
  );
}

/// The two things to do, in their order.
class _StartSheet extends StatelessWidget {
  const _StartSheet({required this.page});

  /// The page below, which is still there when the sheet has closed.
  final BuildContext page;

  Future<void> _openYouTube(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(page);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse('https://www.youtube.com/'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // No app and no browser.
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('YouTube did not open. Open it yourself.'),
        ),
      );
    }
  }

  Widget _step({
    required String number,
    required String title,
    required String text,
    required IconData icon,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: AppColors.iosCardElevated,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Text(
          number,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            color: AppColors.teal,
          ),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(text),
        trailing: Icon(icon, color: AppColors.textMuted),
        onTap: onTap,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Start streaming',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          _step(
            number: '1',
            title: 'Go live in YouTube',
            text:
                'Tap +, then Go live. After that tap Share and copy the link.',
            icon: Icons.open_in_new_rounded,
            onTap: () => _openYouTube(context),
          ),
          _step(
            number: '2',
            title: 'Link it to your match',
            text: 'Choose the match and paste the link. Everyone can watch.',
            icon: Icons.link_rounded,
            onTap: () {
              Navigator.of(context).pop();
              openVideoLinkPicker(page);
            },
          ),
        ],
      ),
    ),
  );
}
