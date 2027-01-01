import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/friendly_error.dart';
import '../data/picture_api.dart';
import 'theme.dart';
import 'widgets.dart';

/// Lets the person choose a banner, a logo or a cover: a photo of their phone,
/// or a ready-made one. Answers its web address, '' to remove the current one,
/// or null when nothing was chosen. With [avatarUrl], a cover can go with that
/// cartoon cricketer.
Future<String?> pickPicture(
  BuildContext context,
  PictureKind kind, {
  bool hasOne = false,
  String avatarUrl = '',
  PictureApi api = const PictureApi(),
}) async {
  final cover = kind == PictureKind.cover;
  final what = cover ? 'cover photo' : kind.name;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      Widget option(IconData icon, String title, String text, String value) =>
          ListTile(
            leading: Icon(
              icon,
              color: value == 'remove' ? AppColors.liveRed : AppColors.teal,
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: text.isEmpty ? null : Text(text),
            onTap: () => Navigator.pop(sheetContext, value),
          );
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option(
                Icons.upload_rounded,
                'Upload from device',
                'A photo saved on this phone',
                'device',
              ),
              option(
                Icons.photo_library_outlined,
                'Select from gallery',
                cover
                    ? 'Photos of cricket grounds from ActiScore'
                    : 'Ready-made ${what}s from ActiScore',
                'gallery',
              ),
              if (avatarUrl.isNotEmpty)
                option(
                  Icons.face_rounded,
                  'Match my avatar',
                  'In the colours of your cricket avatar',
                  'avatar',
                ),
              if (hasOne)
                option(
                  Icons.delete_outline_rounded,
                  'Remove $what',
                  '',
                  'remove',
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
    },
  );
  if (!context.mounted) return null;
  switch (choice) {
    case 'remove':
      return '';
    case 'avatar':
      return avatarUrl;
    case 'gallery':
      return Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => DesignsScreen(kind: kind, api: api)),
      );
    case 'device':
      return uploadFromPhone(context, kind, api: api);
  }
  return null;
}

/// Uploads a photo of this phone, or a new one from its camera. Answers its web
/// address, or null when nothing was chosen or it did not work; the person has
/// been told why.
Future<String?> uploadFromPhone(
  BuildContext context,
  PictureKind kind, {
  PictureApi api = const PictureApi(),
  ImageSource source = ImageSource.gallery,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  void say(String text) => messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));
  final XFile? chosen;
  try {
    chosen = await ImagePicker().pickImage(
      source: source,
      preferredCameraDevice: CameraDevice.front,
    );
  } catch (_) {
    say(
      source == ImageSource.camera
          ? 'The camera could not be opened. Please allow it in the settings of the phone.'
          : 'The photos of this phone could not be opened.',
    );
    return null;
  }
  if (chosen == null || !context.mounted) return null;
  final waiting = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(width: 18),
            Expanded(child: Text('Uploading your photo...')),
          ],
        ),
      ),
    ),
  );
  navigator.push(waiting);
  try {
    return await api.upload(kind, chosen.path);
  } on FormatException {
    say('This file is not a photo that can be used.');
  } catch (error) {
    say(friendlyError(error, 'The photo could not be uploaded.'));
  } finally {
    if (waiting.isActive) navigator.removeRoute(waiting);
  }
  return null;
}

/// "Select from gallery": ready-made banners, covers or logos. Pops the address.
class DesignsScreen extends StatefulWidget {
  const DesignsScreen({
    super.key,
    required this.kind,
    this.api = const PictureApi(),
  });

  final PictureKind kind;
  final PictureApi api;

  @override
  State<DesignsScreen> createState() => _DesignsScreenState();
}

class _DesignsScreenState extends State<DesignsScreen> {
  late Future<List<Design>> _designs = widget.api.designs(widget.kind);

  void _again() => setState(() => _designs = widget.api.designs(widget.kind));

  @override
  Widget build(BuildContext context) {
    final wide = widget.kind != PictureKind.logo;
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (widget.kind) {
          PictureKind.cover => 'Select a cover photo',
          final kind => 'Select a ${kind.name}',
        }),
      ),
      body: FutureBuilder(
        future: _designs,
        builder: (context, answer) {
          if (answer.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final designs = answer.data ?? const <Design>[];
          if (designs.isEmpty) {
            return Center(
              child: SingleChildScrollView(
                child: EmptyState(
                  icon: Icons.photo_library_outlined,
                  title: 'Could not load the gallery',
                  body: friendlyError(
                    answer.error ?? '',
                    'Please check your connection and try again.',
                  ),
                  action: FilledButton(
                    onPressed: _again,
                    child: const Text('Try again'),
                  ),
                ),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: wide ? 260 : 180,
              mainAxisExtent: wide ? 158 : 176,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: designs.length,
            itemBuilder: (context, i) => _DesignTile(
              design: designs[i],
              onTap: () => Navigator.of(context).pop(designs[i].url),
            ),
          );
        },
      ),
    );
  }
}

class _DesignTile extends StatelessWidget {
  const _DesignTile({required this.design, required this.onTap});

  final Design design;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.iosCard,
    borderRadius: BorderRadius.circular(AppRadii.md),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Image.network(
              design.url,
              fit: BoxFit.cover,
              cacheWidth: 520,
              errorBuilder: (_, _, _) => ColoredBox(
                color: AppColors.iosCardElevated,
                child: Icon(
                  Icons.image_not_supported_outlined,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(9),
            child: Text(
              design.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
      ),
    ),
  );
}
