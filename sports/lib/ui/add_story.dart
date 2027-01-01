import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/friendly_error.dart';
import '../data/stories_api.dart';
import '../state/app_state.dart';
import 'flow_glass.dart';
import 'story_screen.dart';
import 'theme.dart';

/// Lets the signed-in person put something in their story: their year in
/// cricket, or a photo. True when something was shared.
Future<bool> addToStory(
  BuildContext context, {
  StoriesApi api = const StoriesApi(),
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _AddSheet(),
  );
  if (choice == null || !context.mounted) return false;
  if (choice == 'year') return _shareYear(context, api);
  final XFile? photo;
  try {
    photo = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
    );
  } catch (_) {
    if (context.mounted) {
      flowWarn(
        context,
        choice == 'camera'
            ? 'The camera could not be opened. Please allow it in the settings of the phone.'
            : 'The photos of this phone could not be opened.',
      );
    }
    return false;
  }
  if (photo == null || !context.mounted) return false;
  final path = photo.path;
  return await Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => StoryPhotoScreen(path: path, api: api),
        ),
      ) ??
      false;
}

Future<bool> _shareYear(BuildContext context, StoriesApi api) async {
  final state = AppScope.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final waiting = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );
  navigator.push(waiting);
  final CricketYear year;
  try {
    year = await api.myYear();
  } catch (error) {
    if (waiting.isActive) navigator.removeRoute(waiting);
    if (context.mounted) {
      flowWarn(
        context,
        friendlyError(error, 'Your year could not be loaded.'),
      );
    }
    return false;
  }
  if (waiting.isActive) navigator.removeRoute(waiting);
  if (!context.mounted) return false;
  if (year.cards.isEmpty) {
    await showFlowAnswers(
      context,
      title: 'Nothing to show yet',
      text:
          'There is no finished match of yours in ${year.year}. After a match '
          'your runs, wickets and catches are counted here. You have to be in '
          'a team with your own account for that.',
      answers: const [('Ok', true)],
    );
    return false;
  }
  final shared = await previewStory(
    context,
    person: StoryPerson(
      id: state.userId,
      name: state.userName,
      avatarUrl: state.avatarUrl,
      me: true,
      stories: [
        Story(
          id: 'preview',
          createdAt: DateTime.now(),
          year: year.year,
          cards: year.cards,
        ),
      ],
    ),
    onShare: () => api.shareYear(year.year),
  );
  if (shared && context.mounted) {
    flowToast(context, 'Your ${year.year} in cricket is in your story');
  }
  return shared;
}

class _AddSheet extends StatelessWidget {
  const _AddSheet();

  @override
  Widget build(BuildContext context) {
    Widget option(IconData icon, String title, String text, String value) =>
        ListTile(
          leading: CircleAvatar(
            backgroundColor: AppColors.neonSoft,
            child: Icon(icon, color: AppColors.limeVolt, size: 22),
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
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Add to your story',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
              child: Text(
                'The people who follow you see it for 24 hours.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: AppColors.textMuted),
              ),
            ),
            option(
              Icons.insights_rounded,
              'My year in cricket',
              'Your runs, wickets and catches as cards. You see them first.',
              'year',
            ),
            option(Icons.photo_camera_outlined, 'Take a photo', '', 'camera'),
            option(
              Icons.photo_library_outlined,
              'Photo from the gallery',
              '',
              'gallery',
            ),
          ],
        ),
      ),
    );
  }
}

/// The chosen photo with a line of text, before it is shared. Pops true after.
class StoryPhotoScreen extends StatefulWidget {
  const StoryPhotoScreen({
    super.key,
    required this.path,
    this.api = const StoriesApi(),
  });

  final String path;
  final StoriesApi api;

  @override
  State<StoryPhotoScreen> createState() => _StoryPhotoScreenState();
}

class _StoryPhotoScreenState extends State<StoryPhotoScreen> {
  final _caption = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await widget.api.sharePhoto(widget.path, _caption.text.trim());
      if (!mounted) return;
      flowToast(context, 'Your photo is in your story');
      Navigator.pop(context, true);
    } on FormatException {
      _failed('This file is not a photo that can be used.');
    } catch (error) {
      _failed(friendlyError(error, 'The photo could not be shared.'));
    }
  }

  void _failed(String why) {
    if (!mounted) return;
    setState(() => _busy = false);
    flowWarn(context, why);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('New story')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.file(
                      File(widget.path),
                      cacheWidth: 1200,
                      semanticLabel: 'Your photo',
                      errorBuilder: (_, _, _) => const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'This photo cannot be shown here, but it can be shared.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _caption,
                enabled: !_busy,
                maxLength: 140,
                maxLines: 2,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Write something (optional)',
                  counterText: '',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _share,
                  child: _busy
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : const Text('Share to my story'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
