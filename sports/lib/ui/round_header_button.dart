import 'package:flutter/material.dart';

import '../state/unread.dart';
import 'messages_screen.dart';
import 'person_avatar.dart';
import 'theme.dart';

/// A round button in the header of a main page, with a number on it when there
/// is something new.
class RoundHeaderButton extends StatelessWidget {
  const RoundHeaderButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.background,
    this.foreground,
    this.outlined = true,
    this.badge = false,
    this.count = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  /// A card with the normal text colour when left out.
  final Color? background;
  final Color? foreground;
  final bool outlined;

  /// A dot, when there is no [count].
  final bool badge;
  final int count;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      boxShadow: background == AppColors.neon ? AppColors.glow : null,
    ),
    child: Material(
    color: background ?? AppColors.iosCard,
    shape: const CircleBorder(),
    child: Tooltip(
      message: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: outlined ? Border.all(color: AppColors.iosHairline) : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Icon(icon, size: 21, color: foreground ?? AppColors.textPrimary),
              if (count > 0)
                Positioned(
                  top: -5,
                  right: -5,
                  child: MediaQuery.withNoTextScaling(child: CountBadge(count)),
                )
              else if (badge)
                Positioned(
                  top: 2,
                  right: 2,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: AppColors.limeVolt,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.iosBg, width: 2),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    ),
  );
}

/// Opens the chats; the number on it is what is new there.
class MessagesHeaderButton extends StatelessWidget {
  const MessagesHeaderButton({super.key, this.background});

  final Color? background;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: unread,
    builder: (context, count, _) => RoundHeaderButton(
      icon: Icons.chat_bubble_rounded,
      label: 'Messages',
      background: background,
      count: count.messages + count.requests,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MessagesScreen(
            startWithRequests: count.messages == 0 && count.requests > 0,
          ),
        ),
      ),
    ),
  );
}

/// The signed-in person's picture or first letter; opens their profile.
class ProfileHeaderButton extends StatelessWidget {
  const ProfileHeaderButton({
    super.key,
    required this.name,
    required this.onTap,
    this.url = '',
  });

  final String name;
  final String url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: Tooltip(
      message: 'Profile',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.full),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.iosCardElevated,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.iosHairline),
          ),
          child: PersonPicture(
            url: url,
            cacheWidth: 160,
            fallback: Center(
              child: MediaQuery.withNoTextScaling(
                child: Text(
                  name.isEmpty ? 'D' : name.characters.first.toUpperCase(),
                  style: AppText.titleMd.copyWith(
                    fontFamily: AppFonts.display,
                    color: AppColors.limeVolt,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
