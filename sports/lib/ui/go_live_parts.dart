import 'dart:async';

import 'package:flutter/material.dart';

import 'support_sheet.dart';
import 'theme.dart';

/// Pieces that the "Go live" pages share.

/// A part of the page with a heading in the middle.
class LiveSection extends StatelessWidget {
  const LiveSection({
    super.key,
    required this.title,
    this.accent = '',
    this.text,
    required this.child,
  });

  final String title;

  /// The last words of the heading, in the colour of the app.
  final String accent;
  final String? text;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Text.rich(
                TextSpan(
                  text: title,
                  children: [
                    if (accent.isNotEmpty)
                      TextSpan(
                        text: ' $accent',
                        style: TextStyle(color: AppColors.teal),
                      ),
                  ],
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (text case final text?) ...[
                const SizedBox(height: 6),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        child,
      ],
    ),
  );
}

typedef LivePicture = ({String asset, String label});

/// What the ActiScore overlay looks like on a stream: pictures of the real one.
const overlayPictures = <LivePicture>[
  (asset: 'assets/live/overlay-score.webp', label: 'Score bar and ticker'),
  (asset: 'assets/live/overlay-six.webp', label: 'SIX'),
  (asset: 'assets/live/overlay-four.webp', label: 'FOUR'),
  (asset: 'assets/live/overlay-out.webp', label: 'WICKET'),
];

/// Pictures that move on by themselves, in the frame of a phone.
class PictureCarousel extends StatefulWidget {
  const PictureCarousel({
    super.key,
    required this.pictures,
    this.aspectRatio = 16 / 9,
  });

  final List<LivePicture> pictures;
  final double aspectRatio;

  @override
  State<PictureCarousel> createState() => _PictureCarouselState();
}

class _PictureCarouselState extends State<PictureCarousel> {
  final _pages = PageController();
  Timer? _next;
  int _at = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _wait();
  }

  @override
  void dispose() {
    _next?.cancel();
    _pages.dispose();
    super.dispose();
  }

  /// A swipe starts the time anew. Nothing moves for people who asked their
  /// phone for less motion.
  void _wait() {
    _next?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) return;
    _next = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted || !_pages.hasClients) return;
      _pages.animateToPage(
        (_at + 1) % widget.pictures.length,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
      _wait();
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFF4A5450), width: 2),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: widget.aspectRatio,
            child: PageView(
              controller: _pages,
              onPageChanged: (at) {
                setState(() => _at = at);
                _wait();
              },
              children: [
                for (final picture in widget.pictures)
                  Image.asset(
                    picture.asset,
                    fit: BoxFit.cover,
                    semanticLabel: picture.label,
                  ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        widget.pictures[_at].label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.pictures.length; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: i == _at ? 18 : 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: i == _at ? AppColors.teal : AppColors.iosHairline,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    ],
  );
}

/// What somebody has to bring: two pictures beside each other, a few words
/// under each.
class NeedPictures extends StatelessWidget {
  const NeedPictures(this.needs, {super.key});

  /// Name of the picture in assets/live, and the words.
  final List<(String, String)> needs;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      children: [
        for (var from = 0; from < needs.length; from += 2)
          Padding(
            padding: EdgeInsets.only(top: from == 0 ? 0 : 12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (picture, words))
                      in needs.skip(from).take(2).indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: _card(picture, words)),
                  ],
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _card(String picture, String words) => Container(
    padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
    decoration: BoxDecoration(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      border: Border.all(color: AppColors.iosHairline),
    ),
    child: Column(
      children: [
        Image.asset(
          'assets/live/$picture.webp',
          height: 104,
          excludeFromSemantics: true,
        ),
        const SizedBox(height: 14),
        Text(
          words,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

/// "Contact us" at the top of the page.
class LiveContactButton extends StatelessWidget {
  const LiveContactButton({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 12),
    child: Center(
      child: FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        onPressed: () => showSupportContact(context),
        child: const Text('Contact us', textScaler: TextScaler.noScaling),
      ),
    ),
  );
}

/// Questions that open to their answer.
class LiveQuestions extends StatelessWidget {
  const LiveQuestions(this.questions, {super.key});

  final List<(String, String)> questions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Material(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Column(
          children: [
            for (final (i, (question, answer)) in questions.indexed) ...[
              if (i > 0) Divider(height: 1, color: AppColors.iosHairline),
              ExpansionTile(
                iconColor: AppColors.teal,
                textColor: AppColors.textPrimary,
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: Text(
                  question,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                children: [
                  Text(
                    answer,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// The two buttons that stay at the bottom of the page.
class LiveBottomBar extends StatelessWidget {
  const LiveBottomBar({
    super.key,
    required this.other,
    required this.onOther,
    required this.main,
    required this.onMain,
  });

  final String other;
  final VoidCallback onOther;
  final String main;
  final VoidCallback onMain;

  Widget _label(String text) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.iosCard,
      border: Border(top: BorderSide(color: AppColors.iosHairline)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.iosCardElevated,
                  foregroundColor: AppColors.textPrimary,
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: onOther,
                child: _label(other),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: onMain,
                child: _label(main),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
