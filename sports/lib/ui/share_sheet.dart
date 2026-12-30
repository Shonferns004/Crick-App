import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'qr_code.dart';
import 'theme.dart';

/// Hands [text], and [image] when there is one, to the phone's own share
/// sheet. False when it could not open.
Future<bool> shareWithPhone(
  String text, {
  Uint8List? image,
  String imageName = 'actiscore.png',
}) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        files: image == null
            ? null
            : [
                XFile.fromData(
                  image,
                  mimeType: imageName.endsWith('.png')
                      ? 'image/png'
                      : 'image/jpeg',
                ),
              ],
        fileNameOverrides: image == null ? null : [imageName],
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Shares the photo at [url] itself, with [text] beside it.
Future<bool> sharePhotoFrom(String url, String text) async {
  try {
    final res = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) return false;
    return await shareWithPhone(
      text,
      image: res.bodyBytes,
      imageName: 'actiscore-photo.jpg',
    );
  } catch (_) {
    return false;
  }
}

/// Everything there is to share a page of the app: WhatsApp, copy, a picture
/// with the QR code and the phone's own share sheet.
Future<void> showShareSheet(
  BuildContext context, {
  required String title,
  List<String> lines = const [],
  required String link,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _ShareSheet(
    title: title.trim(),
    lines: [
      for (final line in lines)
        if (line.trim().isNotEmpty) line.trim(),
    ],
    link: link,
  ),
);

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({
    required this.title,
    required this.lines,
    required this.link,
  });

  final String title;
  final List<String> lines;
  final String link;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  final _card = GlobalKey();
  bool _busy = false;

  /// Said inside the sheet: a snack bar would be hidden behind it.
  String? _note;

  String get _text => [widget.title, ...widget.lines, widget.link].join('\n');

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.link));
    if (mounted) setState(() => _note = 'Link copied');
  }

  Future<void> _whatsApp() async {
    final opened = await launchUrl(
      Uri.https('wa.me', '/', {'text': _text}),
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!opened && mounted) setState(() => _note = 'WhatsApp could not open.');
  }

  Future<Uint8List?> _picture() async {
    final card =
        _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await card.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _share({required bool image}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    var shared = false;
    try {
      final picture = image ? await _picture() : null;
      shared = await shareWithPhone(_text, image: picture);
    } catch (_) {
      // Said below.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!shared) _note = 'Sharing could not open. You can copy the link.';
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            key: _card,
            child: _ShareCard(
              title: widget.title,
              lines: widget.lines,
              link: widget.link,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Action(
                icon: Icons.chat_rounded,
                label: 'WhatsApp',
                onTap: _whatsApp,
              ),
              _Action(
                icon: Icons.link_rounded,
                label: 'Copy link',
                onTap: _copy,
              ),
              _Action(
                icon: Icons.image_outlined,
                label: 'Image',
                onTap: _busy ? null : () => _share(image: true),
              ),
              _Action(
                icon: Icons.more_horiz_rounded,
                label: 'More',
                onTap: _busy ? null : () => _share(image: false),
              ),
            ],
          ),
          if (_note != null) ...[
            const SizedBox(height: 12),
            Text(
              _note!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ],
      ),
    ),
  );
}

/// What the picture shows.
class _ShareCard extends StatelessWidget {
  const _ShareCard({
    required this.title,
    required this.lines,
    required this.link,
  });

  final String title;
  final List<String> lines;
  final String link;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppColors.iosBg,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.iosHairline),
    ),
    child: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/branding/logo.png',
                width: 24,
                height: 24,
                cacheWidth: 96,
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'ActiScore',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 18,
            height: 1.25,
            fontWeight: FontWeight.w800,
          ),
        ),
        for (final line in lines) ...[
          const SizedBox(height: 4),
          Text(
            line,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
        ],
        const SizedBox(height: 16),
        QrCodeView(data: link),
        const SizedBox(height: 8),
        const Text(
          'Scan to open',
          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(
                color: AppColors.iosCardElevated,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 22, color: AppColors.lime),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    ),
  );
}
