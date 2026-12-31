import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/api_client.dart';
import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/picture_api.dart';
import '../data/shared_link.dart';
import '../state/app_state.dart';
import 'cricketer_avatar.dart';
import 'person_avatar.dart';
import 'picture_picker.dart';
import 'theme.dart';

/// Lets the signed-in person change their profile picture: a photo, or one of
/// the cartoon cricketers. True when it was changed.
Future<bool> changeProfilePhoto(
  BuildContext context, {
  PictureApi api = const PictureApi(),
}) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _PhotoSheet(name: state.userName, url: state.avatarUrl),
  );
  if (choice == null || !context.mounted) return false;
  final String? url;
  switch (choice) {
    case 'remove':
      url = '';
    case 'avatar':
      url = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => ChooseAvatarScreen(current: state.avatarUrl),
        ),
      );
    default:
      url = await uploadFromPhone(
        context,
        PictureKind.avatar,
        api: api,
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      );
  }
  if (url == null || url == state.avatarUrl) return false;
  try {
    await saveProfilePhoto(state, url);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          url.isEmpty ? 'Profile picture removed' : 'Profile picture changed',
        ),
      ),
    );
    return true;
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          friendlyError(error, 'The profile picture could not be saved.'),
        ),
      ),
    );
    return false;
  }
}

/// Saves [url] on the account, for everybody to see.
Future<void> saveProfilePhoto(AppState state, String url) async {
  if (state.v1User == null) {
    // Older accounts, made with an email address.
    await DiscoveryApi()
        .updateCricketProfile(state.session!.token, {'avatarUrl': url});
  } else {
    await ApiClient().v1('PATCH', '/me', {'avatarUrl': url});
  }
  await state.setAvatarUrl(url);
}

class _PhotoSheet extends StatelessWidget {
  const _PhotoSheet({required this.name, required this.url});

  final String name;
  final String url;

  @override
  Widget build(BuildContext context) {
    Widget option(IconData icon, String title, String text, String value) =>
        ListTile(
          leading: Icon(
            icon,
            color: value == 'remove' ? AppColors.liveRed : AppColors.limeVolt,
          ),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: text.isEmpty ? null : Text(text),
          onTap: () => Navigator.pop(context, value),
        );
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PersonAvatar(name: name, url: url, radius: 44, animate: true),
            const SizedBox(height: 10),
            const Text(
              'Profile picture',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            option(
              Icons.face_rounded,
              'Choose a cricket avatar',
              'Male and female cricketers that move',
              'avatar',
            ),
            option(Icons.photo_camera_outlined, 'Take a photo', '', 'camera'),
            option(
              Icons.photo_library_outlined,
              'Upload from phone',
              '',
              'phone',
            ),
            if (url.isNotEmpty)
              option(
                Icons.delete_outline_rounded,
                'Remove picture',
                '',
                'remove',
              ),
          ],
        ),
      ),
    );
  }
}

/// The cartoon cricketers, to choose one. Pops its web address.
class ChooseAvatarScreen extends StatefulWidget {
  const ChooseAvatarScreen({super.key, this.current = ''});

  final String current;

  @override
  State<ChooseAvatarScreen> createState() => _ChooseAvatarScreenState();
}

class _ChooseAvatarScreenState extends State<ChooseAvatarScreen> {
  late String _id =
      CricketerAvatars.idOf(widget.current) ?? CricketerAvatars.male.first;
  late bool _female = CricketerAvatars.female.contains(_id);

  void _show(bool female) => setState(() {
    if (_female == female) return;
    _female = female;
    _id = (female ? CricketerAvatars.female : CricketerAvatars.male).first;
  });

  @override
  Widget build(BuildContext context) {
    final ids = _female ? CricketerAvatars.female : CricketerAvatars.male;
    return Scaffold(
      appBar: AppBar(title: const Text('Choose your avatar')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: Tween(begin: 0.86, end: 1.0).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: Container(
                        key: ValueKey(_id),
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.limeVolt, width: 3),
                        ),
                        child: CricketerAvatar(_id, size: 172, animate: true),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    CricketerAvatars.label(_id),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('Male')),
                        ButtonSegment(value: true, label: Text('Female')),
                      ],
                      selected: {_female},
                      onSelectionChanged: (choice) => _show(choice.first),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: GridView.count(
                        crossAxisCount: 3,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        children: [
                          for (final id in ids)
                            _Choice(
                              id: id,
                              selected: id == _id,
                              onTap: () => setState(() => _id = id),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context)
                      .pop(publicLink('/avatars/$_id.webp')),
                  child: const Text('Use this avatar'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.id,
    required this.selected,
    required this.onTap,
  });

  final String id;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppColors.limeVolt : Colors.transparent,
                width: 3,
              ),
            ),
            child: LayoutBuilder(
              builder: (_, box) => CricketerAvatar(id, size: box.maxWidth),
            ),
          ),
          if (selected)
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppColors.neon,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.iosBg, width: 2),
                ),
                child: Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: AppColors.onNeon,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
