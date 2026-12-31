import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/shared_link.dart';
import '../state/app_state.dart';
import 'cricketer_avatar.dart';
import 'person_avatar.dart';
import 'qr_code.dart';
import 'share_sheet.dart';
import 'support_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shares [text]; without a share sheet it is copied.
Future<void> shareText(BuildContext context, String text) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await shareWithPhone(text)) return;
  await Clipboard.setData(ClipboardData(text: text));
  messenger.showSnackBar(const SnackBar(content: Text('Link copied')));
}

/// The page of ActiScore in the Play Store, where people can rate it.
Future<void> openStorePage(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  const id = 'com.actiscore.acticos';
  for (final link in const [
    'market://details?id=$id',
    'https://play.google.com/store/apps/details?id=$id',
  ]) {
    try {
      final opened = await launchUrl(
        Uri.parse(link),
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // Without the store app the web page opens.
    }
  }
  messenger.showSnackBar(
    const SnackBar(content: Text('The Play Store could not be opened.')),
  );
}

/// A QR code that opens the person's page.
Future<void> showMyQrCode(
  BuildContext context, {
  required String name,
  required String username,
  required String avatarUrl,
}) {
  final link = publicLink('/p/${Uri.encodeComponent(username)}');
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PersonAvatar(name: name, url: avatarUrl, radius: 32, animate: true),
            const SizedBox(height: 8),
            Text(
              name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text('@$username', style: TextStyle(color: AppColors.limeVolt)),
            const SizedBox(height: 14),
            QrCodeView(data: link, size: 210),
            const SizedBox(height: 12),
            Text(
              'Scan it with a phone camera to open this player\'s page.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => shareText(
                  sheetContext,
                  'See $name on ActiScore: $link',
                ),
                icon: const Icon(Icons.share_rounded, size: 18),
                label: const Text('Share my page'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showWhatsNew(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "What's New",
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 64,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final id in const [
                  'female-2',
                  'male-3',
                  'female-1',
                  'male-6',
                  'female-5',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: CricketerAvatar(id, size: 60, animate: true),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const InfoSection(
            title: 'Your cricket avatar',
            body: 'Choose a male or female cricketer as your profile picture, or use your own photo.',
          ),
          const InfoSection(
            title: 'Light, dark and five neon colours',
            body: 'Open Appearance and make the app look the way you like.',
          ),
          const InfoSection(
            title: 'Highlights with start and end',
            body: 'Mark where a moment starts and ends in the video. Everyone sees just that clip.',
          ),
          const InfoSection(
            title: 'Live video on every phone',
            body: 'Link your YouTube live to a match and people can watch it from Home and from the match page.',
          ),
          const InfoSection(
            title: 'Create your team',
            body: 'Add a team with its logo, city and captain, and share a squad banner.',
          ),
        ],
      ),
    ),
  ),
);

class InfoSection extends StatelessWidget {
  const InfoSection({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.iosCardElevated,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 3),
        Text(
          body,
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

/// A page of text with a heading for every part.
class InfoScreen extends StatelessWidget {
  const InfoScreen({
    super.key,
    required this.title,
    required this.icon,
    required this.intro,
    required this.sections,
    this.withSupport = false,
  });

  final String title;
  final IconData icon;
  final String intro;
  final List<InfoSection> sections;

  /// Shows how to reach support below the text.
  final bool withSupport;

  static const about = InfoScreen(
    title: 'About Us',
    icon: Icons.info_outline_rounded,
    intro: 'ActiScore is a cricket scoring and live streaming app for players, clubs, scorers and streamers.',
    sections: [
      InfoSection(
        title: 'Score every ball',
        body: 'Run the scorecard from your phone with squads, toss, extras, wickets and undo.',
      ),
      InfoSection(
        title: 'Show the game',
        body: 'Share a live scorecard, link a YouTube live, and put the score on your video with OBS.',
      ),
      InfoSection(
        title: 'Built for clubs',
        body: 'Teams, tournaments, leaderboards and match history stay together in one place.',
      ),
    ],
  );

  static const privacy = InfoScreen(
    title: 'Privacy Policy',
    icon: Icons.privacy_tip_outlined,
    intro: 'ActiScore stores the match, team and profile data needed to run scoring and live video.',
    sections: [
      InfoSection(
        title: 'What we store',
        body: 'Account details, your profile picture, teams, players, matches and ball-by-ball events. Scores you publish can be seen by everybody.',
      ),
      InfoSection(
        title: 'What we do not do',
        body: 'We do not sell personal data. We only use your data to run the features you use.',
      ),
      InfoSection(
        title: 'Deleting your data',
        body: 'You can delete your account yourself: Settings, Account Settings, Delete account. For a copy of your data, write to support.',
      ),
    ],
    withSupport: true,
  );

  static const terms = InfoScreen(
    title: 'Terms of Service',
    icon: Icons.description_outlined,
    intro: 'By using ActiScore you agree to score fairly and keep your account secure.',
    sections: [
      InfoSection(
        title: 'Using the app',
        body: 'Scores and posts you publish are your responsibility. Do not enter content that is abusive, misleading or unlawful.',
      ),
      InfoSection(
        title: 'Match data',
        body: 'Ball-by-ball data powers the scorecard, app and overlays. Keep a stable connection while scoring live.',
      ),
      InfoSection(
        title: 'Live video',
        body: 'Only link or stream matches that you may show. The rules of YouTube apply to videos there.',
      ),
      InfoSection(
        title: 'Account',
        body: 'You are responsible for activity on your account. Contact support if you believe somebody else uses it.',
      ),
    ],
    withSupport: true,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.neonSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: AppColors.limeVolt, size: 25),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                intro,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...sections,
        if (withSupport) ...[const SizedBox(height: 8), const SupportOptions()],
      ],
    ),
  );
}

/// What the server may tell this person about. The switches are kept there,
/// because it writes the notifications.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  static const _kinds = [
    ('matches', 'Matches', 'Fixtures, results and scorers of your matches'),
    ('tournaments', 'Tournaments', 'Registrations and changes of tournaments'),
    ('teams', 'Teams', 'Invitations and changes in your teams'),
    ('officials', 'Officials', 'When you are asked to umpire, score or comment'),
    ('messages', 'Messages', 'Message requests and new messages'),
    ('follows', 'Followers', 'When somebody follows you'),
    ('badges', 'Badges', 'When you unlock a badge'),
  ];

  /// Null until the server has answered.
  Map<String, bool>? _categories;
  bool _whatsApp = true;
  Object? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _problem = null);
    try {
      final json = await ApiClient().v1('GET', '/me/notification-preferences');
      final saved = json['preferences'] as Map;
      final categories = saved['categories'];
      if (!mounted) return;
      setState(() {
        _whatsApp = saved['whatsapp'] != false;
        _categories = {
          if (categories is Map)
            for (final entry in categories.entries)
              '${entry.key}': entry.value != false,
        };
      });
    } catch (error) {
      if (mounted) setState(() => _problem = error);
    }
  }

  Future<void> _save(
    Map<String, dynamic> change,
    VoidCallback show,
    VoidCallback undo,
  ) async {
    setState(show);
    try {
      await ApiClient().v1('PATCH', '/me/notification-preferences', change);
    } catch (error) {
      if (!mounted) return;
      setState(undo);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  Future<void> _set(String kind, bool value) => _save(
    {
      'categories': {..._categories!, kind: value},
    },
    () => _categories = {..._categories!, kind: value},
    () => _categories = {..._categories!, kind: !value},
  );

  Widget _switch(
    String title,
    String text,
    bool value,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile(
    value: value,
    onChanged: onChanged,
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(text),
  );

  @override
  Widget build(BuildContext context) {
    final categories = _categories;
    return Scaffold(
      appBar: AppBar(title: const Text('Notification Settings')),
      body: categories == null
          ? Center(
              child: _problem == null
                  ? const CircularProgressIndicator()
                  : SingleChildScrollView(
                      child: EmptyState(
                        icon: Icons.cloud_off_rounded,
                        title: 'Could not load your settings',
                        body: friendlyError(_problem!),
                        action: FilledButton(
                          onPressed: _load,
                          child: const Text('Try again'),
                        ),
                      ),
                    ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                for (final (kind, title, text) in _kinds)
                  _switch(
                    title,
                    text,
                    categories[kind] ?? true,
                    (value) => _set(kind, value),
                  ),
                const Divider(),
                _switch(
                  'Also on WhatsApp',
                  'Important updates to your verified number',
                  _whatsApp,
                  (value) => _save(
                    {'whatsapp': value},
                    () => _whatsApp = value,
                    () => _whatsApp = !value,
                  ),
                ),
              ],
            ),
    );
  }
}

/// Explains what deleting the account does, and does it.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  bool _sure = false;
  bool _busy = false;
  String? _error;
  late final _support = TapGestureRecognizer()
    ..onTap = () => showSupportContact(context);

  @override
  void dispose() {
    _support.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final state = AppScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient().v1('DELETE', '/me', {'confirm': 'DELETE'});
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = friendlyError(error, 'Your account could not be deleted.');
      });
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    await state.clearLocalData();
    messenger.showSnackBar(
      const SnackBar(content: Text('Your account is deleted.')),
    );
  }

  Widget _line(IconData icon, Color color, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 14, height: 1.35)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    const heading = TextStyle(fontSize: 15, fontWeight: FontWeight.w800);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Delete account')),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              const Text(
                'We are sorry to see you go',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Deleting cannot be undone. Please read what happens.',
                style: TextStyle(fontSize: 14, color: AppColors.textMuted),
              ),
              const SizedBox(height: 20),
              const Text('This is deleted for good', style: heading),
              const SizedBox(height: 10),
              for (final text in const [
                'Your name, phone number, email address and profile picture',
                'Your cricket profile, followers and people you follow',
                'Your posts, comments and messages',
                'Your badges, settings and memberships in teams',
              ])
                _line(Icons.remove_circle_rounded, AppColors.red, text),
              const SizedBox(height: 10),
              const Text('This stays', style: heading),
              const SizedBox(height: 10),
              for (final text in const [
                'Scorecards, with the player names that were typed in them, because they belong to both teams',
                'Tournaments and teams you made, for the people who play in them',
              ])
                _line(Icons.check_circle_rounded, AppColors.green, text),
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(
                  text: 'Is something not working? ',
                  children: [
                    TextSpan(
                      text: 'Write to us first',
                      style: TextStyle(
                        color: AppColors.limeVolt,
                        fontWeight: FontWeight.w700,
                      ),
                      recognizer: _support,
                    ),
                    const TextSpan(text: ', we are glad to help.'),
                  ],
                ),
                style: const TextStyle(fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 14),
              CheckboxListTile(
                value: _sure,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _sure = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'I understand that my account cannot be brought back.',
                  style: TextStyle(fontSize: 14),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(_error!, style: TextStyle(color: AppColors.red)),
                ),
              const SizedBox(height: 6),
              FilledButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('No, keep my account'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.red,
                  side: BorderSide(
                    color: AppColors.red.withValues(alpha: _sure ? 1 : 0.35),
                  ),
                ),
                onPressed: _sure && !_busy ? _delete : null,
                child: Text(_busy ? 'Deleting…' : 'Yes, delete my account'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
