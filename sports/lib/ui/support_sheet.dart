import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/support.dart';
import 'theme.dart';

/// Opens [link] in the app it belongs to: WhatsApp, or the mail app. When the
/// phone has none, [copy] is copied and the person is told.
Future<void> openSupportLink(
  BuildContext context,
  Uri link, {
  required String copy,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(link, mode: LaunchMode.externalApplication);
  } catch (_) {
    // No app for it.
  }
  if (opened) return;
  await Clipboard.setData(ClipboardData(text: copy));
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          link.scheme == 'mailto'
              ? 'No mail app was found. The address $copy is copied.'
              : 'WhatsApp could not open. The number $copy is copied.',
        ),
      ),
    );
}

/// WhatsApp and email of ActiScore; a tap opens the app itself.
class SupportOptions extends StatefulWidget {
  const SupportOptions({super.key, this.onOpened});

  /// Before the other app opens, for a sheet that should close.
  final VoidCallback? onOpened;

  @override
  State<SupportOptions> createState() => _SupportOptionsState();
}

class _SupportOptionsState extends State<SupportOptions> {
  @override
  void initState() {
    super.initState();
    SupportContact.load();
  }

  Widget _option(IconData icon, Color color, String title, String text, Uri link) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: AppColors.iosCardElevated,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, size: 21, color: Colors.white),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            // A long address gets a little smaller; it never breaks in a word.
            subtitle: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(text, maxLines: 1, softWrap: false),
              ),
            ),
            onTap: () {
              // The sheet may be gone when the answer comes.
              final page = Navigator.of(context, rootNavigator: true).context;
              widget.onOpened?.call();
              openSupportLink(page, link, copy: text);
            },
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SupportContact.now,
    builder: (context, contact, _) {
      final chat = contact.whatsApp();
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (chat != null)
            _option(
              Icons.chat_rounded,
              const Color(0xFF128C4B),
              'Chat on WhatsApp',
              contact.phone,
              chat,
            ),
          _option(
            Icons.mail_rounded,
            const Color(0xFF1A66C9),
            'Send an email',
            contact.email,
            contact.mail(),
          ),
        ],
      );
    },
  );
}

Future<void> showSupportContact(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Contact support',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Tap to write to us. It opens the app directly.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              SupportOptions(onOpened: () => Navigator.of(sheetContext).pop()),
            ],
          ),
        ),
      ),
    );
