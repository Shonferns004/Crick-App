import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/picture_api.dart';
import '../data/shared_link.dart';
import '../state/app_state.dart';
import 'cricketer_avatar.dart';
import 'person_avatar.dart';
import 'picture_picker.dart';
import 'theme.dart';

/// The wide picture behind a person's profile picture: the one they chose, or
/// a photo of a cricket ground.
class ProfileCover extends StatelessWidget {
  const ProfileCover({super.key, required this.url, required this.person});

  final String url;

  /// Their name or username: everybody keeps the same ground.
  final String person;

  /// Photographs on the server, see PHOTO_CREDITS.md there.
  static const _grounds = [
    'evening-stadium',
    'floodlights',
    'sunset-ground',
    'mountain-ground',
  ];

  static String groundOf(String person) {
    final sum = person
        .trim()
        .toLowerCase()
        .codeUnits
        .fold<int>(0, (sum, unit) => sum + unit);
    return publicLink('/designs/banner-${_grounds[sum % _grounds.length]}.webp');
  }

  @override
  Widget build(BuildContext context) {
    final avatar = CricketerAvatars.idOf(url);
    if (avatar != null) return CricketerCover(avatar);
    Widget photo(String address, Widget Function() otherwise) => Image.network(
      address,
      fit: BoxFit.cover,
      cacheWidth: 1280,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      frameBuilder: (_, child, frame, now) => AnimatedOpacity(
        opacity: now || frame != null ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        child: child,
      ),
      errorBuilder: (_, _, _) => otherwise(),
    );
    Widget ground() =>
        photo(groundOf(person), () => const SizedBox.shrink());
    return DecoratedBox(
      // Before the photo has come, and without a connection.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.hero,
        ),
      ),
      child: SizedBox.expand(child: url.isEmpty ? ground() : photo(url, ground)),
    );
  }
}

/// The cover with the round profile picture over its lower edge.
class CoverHeader extends StatelessWidget {
  const CoverHeader({
    super.key,
    required this.coverUrl,
    required this.person,
    required this.name,
    required this.avatarUrl,
    this.radius = 44,
    this.belowStatusBar = false,
    this.background,
    this.onAvatar,
    this.onChangeCover,
    this.canChangeAvatar = false,
    this.action,
  });

  final String coverUrl;
  final String person;
  final String name;
  final String avatarUrl;
  final double radius;

  /// The cover reaches the top of the screen: the clock and the buttons lie
  /// on it.
  final bool belowStatusBar;

  /// The page behind the header; the ring around the picture has its colour.
  final Color? background;
  final VoidCallback? onAvatar;
  final VoidCallback? onChangeCover;

  /// Shows a small camera on the picture.
  final bool canChangeAvatar;

  /// Below the cover, across from the picture.
  final Widget? action;

  static const _ring = 4.0;

  /// How much of the picture hangs below the cover.
  static double hangOf(double radius) => radius + _ring - 6;

  @override
  Widget build(BuildContext context) {
    final back = background ?? AppColors.iosBg;
    final hang = hangOf(radius);
    return ColoredBox(
      color: back,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: hang,
            child: ProfileCover(url: coverUrl, person: person),
          ),
          if (belowStatusBar)
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 110,
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x99000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
          if (onChangeCover != null)
            Positioned(
              right: 10,
              bottom: hang + 6,
              child: IconButton(
                tooltip: 'Change cover photo',
                onPressed: onChangeCover,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xB3101214),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.photo_camera_outlined, size: 19),
              ),
            ),
          if (action != null)
            Positioned(right: 12, bottom: 0, height: hang, child: Center(child: action)),
          Positioned(
            left: 14,
            bottom: 0,
            child: Semantics(
              button: onAvatar != null,
              label: canChangeAvatar ? 'Change profile picture' : null,
              child: GestureDetector(
                onTap: onAvatar,
                child: Stack(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(_ring),
                      decoration: BoxDecoration(
                        color: back,
                        shape: BoxShape.circle,
                      ),
                      child: PersonAvatar(
                        name: name,
                        url: avatarUrl,
                        radius: radius,
                        animate: true,
                      ),
                    ),
                    if (canChangeAvatar)
                      Positioned(
                        right: 2,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: AppColors.neon,
                            shape: BoxShape.circle,
                            border: Border.all(color: back, width: 2),
                          ),
                          child: Icon(
                            Icons.photo_camera_rounded,
                            size: 13,
                            color: AppColors.onNeon,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The title of a [SliverAppBar] that shows once its picture is scrolled away.
class CollapsedTitle extends StatelessWidget {
  const CollapsedTitle(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final space = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final shown =
        space == null || space.currentExtent <= space.minExtent + 12;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      child: shown
          ? Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Lets the signed-in person change their cover. True when it was changed.
/// [profile] is their cricket profile as the server gave it.
Future<bool> changeProfileCover(
  BuildContext context,
  Map<String, dynamic> profile, {
  PictureApi api = const PictureApi(),
  Future<void> Function(String url)? save,
}) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));
  final token = state.session?.token;
  if (token == null) {
    say('Sign in to change your cover photo.');
    return false;
  }
  if (!profile.containsKey('coverUrl')) {
    // Without a connection there is no profile; an older server has no covers.
    say(
      profile.isEmpty
          ? 'No connection. Please try again.'
          : 'Cover photos work as soon as the server has the new version.',
    );
    return false;
  }
  final current = profile['coverUrl']?.toString() ?? '';
  final avatar = profile['avatarUrl']?.toString() ?? state.avatarUrl;
  final url = await pickPicture(
    context,
    PictureKind.cover,
    hasOne: current.isNotEmpty,
    avatarUrl: CricketerAvatars.idOf(avatar) == null ? '' : avatar,
    api: api,
  );
  if (url == null || url == current) return false;
  try {
    if (save != null) {
      await save(url);
    } else {
      await DiscoveryApi().updateCricketProfile(token, {'coverUrl': url});
    }
    say(url.isEmpty ? 'Cover photo removed' : 'Cover photo changed');
    return true;
  } catch (error) {
    say(friendlyError(error, 'The cover photo could not be saved.'));
    return false;
  }
}
