import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/squad_photos.dart';
import 'flow_glass.dart';
import 'person_avatar.dart';
import 'start_match_shared.dart';
import 'theme.dart';

export 'flow_glass.dart';

/// The pieces that the pages from "Start a match" to the last ball share.

/// Two flat buttons over the whole width at the bottom of a page or a sheet:
/// a quiet one and the one that goes on. Without [quiet] only the second.
class FlowSplitBar extends StatelessWidget {
  const FlowSplitBar({
    super.key,
    this.quiet,
    this.onQuiet,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.danger = false,
    this.safe = true,
  });

  final String? quiet;
  final VoidCallback? onQuiet;
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  /// Red instead of neon, for an out.
  final bool danger;

  /// Keeps clear of the home bar of the phone.
  final bool safe;

  @override
  Widget build(BuildContext context) {
    final bottom = safe ? MediaQuery.paddingOf(context).bottom : 0.0;
    final off = loading || onPressed == null;
    final back = danger ? AppColors.redDark : AppColors.neon;
    final front = danger ? Colors.white : AppColors.onNeon;
    Widget button(
      String text,
      Color color,
      Color ink,
      VoidCallback? onTap, {
      bool busy = false,
    }) => Expanded(
      child: Material(
        color: color,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.only(bottom: bottom),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: Center(
                child: busy
                    ? SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: ink,
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        child: Text(
                          text,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (quiet != null)
            button(
              quiet!,
              flowSurfaceHigh,
              flowText,
              loading ? null : onQuiet,
            ),
          button(
            label,
            off && !loading ? Color.lerp(back, flowBg, 0.55)! : back,
            front,
            off ? null : onPressed,
            busy: loading,
          ),
        ],
      ),
    );
  }
}

/// A question with two answers, as the iPhone asks it. True for [yes]. Words
/// of [text] between two `**` are bold.
Future<bool> flowAsk(
  BuildContext context, {
  String title = '',
  required String text,
  String no = 'No',
  String yes = 'Yes',
}) async =>
    await showFlowAnswers(
      context,
      title: title,
      text: text,
      answers: [(no, false), (yes, true)],
    ) ??
    false;

/// Tells something that has to be read before going on. With [must] only the
/// button closes it, not a tap beside it.
Future<void> flowTell(
  BuildContext context,
  String text, {
  String title = '',
  String ok = 'OK',
  bool must = false,
}) => showFlowAnswers(
  context,
  title: title,
  text: text,
  answers: [(ok, true)],
  dismissible: !must,
);

/// A window to fill something in, made with [FlowForm].
Future<T?> showFlowForm<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool canCancel = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: canCancel,
  builder: (_) => FlowTheme(child: Builder(builder: builder)),
);

/// A heading, something to fill in, Cancel and Ok.
class FlowForm extends StatelessWidget {
  const FlowForm({
    super.key,
    required this.title,
    required this.children,
    required this.onOk,
    this.ok = 'Ok',
    this.danger = false,
    this.canCancel = true,
  });

  final String title;
  final List<Widget> children;

  /// An answer is needed when it is false.
  final bool canCancel;

  /// Null while something is missing.
  final VoidCallback? onOk;
  final String ok;
  final bool danger;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ...children,
                ],
              ),
            ),
          ),
          FlowSplitBar(
            safe: false,
            quiet: canCancel ? 'Cancel' : null,
            onQuiet: () => Navigator.pop(context),
            label: ok,
            danger: danger,
            onPressed: onOk,
          ),
        ],
      ),
    ),
  );
}

/// A card with an icon and a few words; chosen it is tinted.
class FlowIconCard extends StatelessWidget {
  const FlowIconCard({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.width = 100,
    this.picture,
  });

  final String label;
  final IconData icon;

  /// A drawing in place of [icon].
  final Widget? picture;
  final bool selected;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: width,
        // Room for two lines, so cards side by side are equally high.
        constraints: BoxConstraints(
          minHeight: 64 + MediaQuery.textScalerOf(context).scale(30),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? AppColors.neonSoft : flowSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: 30,
              child: Center(
                child:
                    picture ??
                    Icon(icon, size: 30, color: selected ? flowTeal : flowText),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: flowText,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A sheet of this flow: its own colours, above the keyboard, and never higher
/// than the page.
Future<T?> showFlowSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  isDismissible: dismissible,
  useSafeArea: true,
  // A scorer waits for these after every ball: quick in, quicker out.
  sheetAnimationStyle: const AnimationStyle(
    duration: Duration(milliseconds: 200),
    reverseDuration: Duration(milliseconds: 150),
  ),
  backgroundColor: flowBg,
  // The line sets it apart from a dark page.
  shape: RoundedRectangleBorder(
    side: BorderSide(color: flowLine),
    borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
  ),
  clipBehavior: Clip.antiAlias,
  builder: (sheetContext) => FlowTheme(
    child: Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: Builder(builder: builder),
    ),
  ),
);

/// The heading of a sheet, with an optional button at its right.
class FlowSheetTitle extends StatelessWidget {
  const FlowSheetTitle(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
    child: Row(
      children: [
        if (trailing != null) const SizedBox(width: 40),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        if (trailing != null)
          SizedBox(width: 40, child: Align(child: trailing)),
      ],
    ),
  );
}

/// A picture with a name under it. Chosen: a veil and a tick over the picture
/// and a line around the card.
class FlowPickCard extends StatelessWidget {
  const FlowPickCard({
    super.key,
    required this.label,
    required this.picture,
    required this.onTap,
    this.selected = false,
    this.width = 120,
    this.caption,
    this.twoLines = false,
  });

  final String label;
  final Widget picture;
  final VoidCallback? onTap;
  final bool selected;
  final double width;

  /// Small words under the name: "Striker", "10(8)".
  final String? caption;

  /// Room for two lines, so that cards side by side are equally high.
  final bool twoLines;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: flowSurface,
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [picture, FlowTickVeil(shown: selected)],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Column(
                children: [
                  Container(
                    alignment: Alignment.center,
                    height: twoLines
                        ? MediaQuery.textScalerOf(context).scale(12.5) * 2.45
                        : null,
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (caption != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        caption!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: flowMuted),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The veil with a tick over a chosen picture.
class FlowTickVeil extends StatelessWidget {
  const FlowTickVeil({super.key, required this.shown, this.round = false});

  final bool shown;
  final bool round;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: shown ? 1 : 0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: round ? BoxShape.circle : BoxShape.rectangle,
          // A deep shade of the neon, so that the white tick can be read.
          color: Color.lerp(
            const Color(0xFF0C0F13),
            AppColors.neon,
            0.34,
          )!.withValues(alpha: 0.86),
        ),
        child: LayoutBuilder(
          builder: (context, box) => Icon(
            Icons.check_rounded,
            color: Colors.white,
            size: box.maxWidth * (round ? 0.7 : 0.5),
          ),
        ),
      ),
    ),
  );
}

/// The logo of [team] filling a square, or its letters.
class FlowTeamPicture extends StatelessWidget {
  const FlowTeamPicture(this.team, {super.key});

  final Team team;

  @override
  Widget build(BuildContext context) {
    final letters = ColoredBox(
      color: team.color,
      child: Center(
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              (team.shortName.isEmpty ? flowShortName(team.name) : team.shortName)
                  .toUpperCase(),
              style: TextStyle(
                fontFamily: AppFonts.display,
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: AppColors.textOn(team.color),
              ),
            ),
          ),
        ),
      ),
    );
    if (team.logoUrl.isEmpty) return letters;
    return ColoredBox(
      color: Colors.white,
      child: Image.network(
        team.logoUrl,
        fit: BoxFit.cover,
        cacheWidth: 360,
        errorBuilder: (_, _, _) => letters,
      ),
    );
  }
}

/// The picture of a player filling a square, or the first letter.
class FlowPlayerPicture extends StatelessWidget {
  const FlowPlayerPicture({super.key, required this.id, required this.name});

  final String id;
  final String name;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: SquadPhotos.instance,
    builder: (context, _) => PersonPicture(
      url: SquadPhotos.instance.of(id),
      cacheWidth: 360,
      fallback: ColoredBox(
        color: AppColors.neonSoft,
        child: Center(
          child: Text(
            name.trim().isEmpty
                ? '?'
                : name.trim().characters.first.toUpperCase(),
            style: TextStyle(
              fontFamily: AppFonts.display,
              fontSize: 42,
              fontWeight: FontWeight.w700,
              color: flowTeal,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The round picture of a player; chosen with a veil and a tick.
class FlowPlayerAvatar extends StatelessWidget {
  const FlowPlayerAvatar({
    super.key,
    required this.id,
    required this.name,
    this.radius = 20,
    this.selected = false,
  });

  final String id;
  final String name;
  final double radius;
  final bool selected;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: radius * 2,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ListenableBuilder(
          listenable: SquadPhotos.instance,
          builder: (context, _) => PersonAvatar(
            name: name,
            url: SquadPhotos.instance.of(id),
            radius: radius,
          ),
        ),
        FlowTickVeil(shown: selected, round: true),
      ],
    ),
  );
}

/// One person in a list: picture, name, a line under it, and what is at the
/// right.
class FlowPlayerRow extends StatelessWidget {
  const FlowPlayerRow({
    super.key,
    required this.id,
    required this.name,
    this.note,
    this.noteLit = false,
    this.selected = false,
    this.onTap,
    this.trailing,
    this.badges = const [],
  });

  final String id;
  final String name;
  final String? note;

  /// The note in the colour of the app instead of grey.
  final bool noteLit;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// "C", "WK".
  final List<String> badges;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Opacity(
      opacity: onTap == null && trailing == null ? 0.45 : 1,
      child: Material(
        color: flowSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 8, 10, 8),
            child: Row(
              children: [
                FlowPlayerAvatar(id: id, name: name, selected: selected),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (final badge in badges)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.neonSoft,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                badge,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: flowTeal,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (note != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            note!,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: noteLit ? flowTeal : flowMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A line with a switch, in a card of its own.
class FlowSwitchRow extends StatelessWidget {
  const FlowSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => FlowRowCard(
    onTap: () => onChanged(!value),
    child: Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
        const SizedBox(width: 8),
        Switch(value: value, onChanged: onChanged),
      ],
    ),
  );
}

class FlowRowCard extends StatelessWidget {
  const FlowRowCard({
    super.key,
    required this.child,
    this.onTap,
    this.lit = false,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Filled with neon: this is the line somebody came for.
  final bool lit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: lit ? AppColors.neon : flowSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: lit ? AppColors.neon : flowLine),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: lit ? AppColors.onNeon : flowText,
                  fontWeight: lit ? FontWeight.w700 : FontWeight.w500,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  heightFactor: 1,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Minus, a number, plus.
class FlowCounter extends StatelessWidget {
  const FlowCounter({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 20,
    this.color,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tip, int next) {
      final possible = next >= min && next <= max;
      return IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        onPressed: possible ? () => onChanged(next) : null,
        color: color ?? flowTeal,
        icon: Icon(icon, size: 24),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove_circle_outline_rounded, 'Less', value - 1),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 22),
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
        button(Icons.add_circle_outline_rounded, 'More', value + 1),
      ],
    );
  }
}

/// A round button of a choice, with its words.
class FlowRadio extends StatelessWidget {
  const FlowRadio({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 21,
            color: selected ? flowTeal : flowMuted,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(label, style: const TextStyle(fontSize: 14)),
          ),
        ],
      ),
    ),
  );
}

/// A box to tick, with its words.
class FlowCheck extends StatelessWidget {
  const FlowCheck({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => onChanged(!value),
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
      child: Row(
        children: [
          Icon(
            value
                ? Icons.check_box_rounded
                : Icons.check_box_outline_blank_rounded,
            size: 21,
            color: value ? flowTeal : flowMuted,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
        ],
      ),
    ),
  );
}

/// The small type of a remark: "*You cannot change ...".
class FlowSmallPrint extends StatelessWidget {
  const FlowSmallPrint(this.text, {super.key, this.align = TextAlign.start});

  final String text;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: align,
    style: TextStyle(fontSize: 12, height: 1.4, color: flowMuted),
  );
}

/// One of the drawings of people and things at a match.
class FlowMatchIcon extends StatelessWidget {
  const FlowMatchIcon(this.name, {super.key, required this.size, this.color});

  /// The file without its ending: umpires, select_striker, out/bowled.
  final String name;
  final double size;

  /// For a drawing of lines only.
  final Color? color;

  String get _file => name.contains('/') ? name : 'icons/$name';

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/match/$_file.webp',
    width: size,
    height: size,
    color: color,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}

/// A drawing in black and white that fills a card: black on light paper, and
/// in the Dark look in the chosen colour on dark paper.
class FlowDrawing extends StatelessWidget {
  const FlowDrawing(this.name, {super.key});

  final String name;

  static Color get paper => Appearance.palette.isDark
      ? const Color(0xFF24282D)
      : const Color(0xFFEDEFF2);

  /// The drawing itself. What is white on it becomes the dark paper, and what
  /// is black becomes [flowIconInk].
  static Widget ink(String name, double size) {
    final icon = FlowMatchIcon(name, size: size);
    if (!Appearance.palette.isDark) return icon;
    final ink = flowIconInk;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix([
        paper.r - ink.r, 0, 0, 0, 255 * ink.r, //
        0, paper.g - ink.g, 0, 0, 255 * ink.g, //
        0, 0, paper.b - ink.b, 0, 255 * ink.b, //
        0, 0, 0, 1, 0,
      ]),
      child: icon,
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: paper,
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: LayoutBuilder(
        builder: (_, box) => Center(child: ink(name, box.biggest.shortestSide)),
      ),
    ),
  );
}

/// An icon in a round grey shield that catches the light in its middle.
class FlowIconDisc extends StatelessWidget {
  const FlowIconDisc(
    this.name, {
    super.key,
    required this.size,
    this.chosen = false,
  });

  final String name;
  final double size;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final dark = Appearance.palette.isDark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          stops: const [0.45, 1],
          colors: dark
              ? const [Color(0xFF3B444D), Color(0xFF272D34)]
              : const [Color(0xFFF1F2F4), Color(0xFFC9CCD1)],
        ),
        border: Border.all(
          color: chosen
              ? flowTeal
              : dark
              ? const Color(0xFF4A545E)
              : const Color(0xFFBCC0C6),
          width: chosen ? 1.6 : 0.8,
        ),
      ),
      child: FlowMatchIcon(name, size: size * 0.58, color: flowIconInk),
    );
  }
}

/// "Tournament" or "Individual": a big card with an icon.
class FlowModeCard extends StatelessWidget {
  const FlowModeCard({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.fromLTRB(10, 22, 10, 18),
        decoration: BoxDecoration(
          color: selected ? AppColors.neonSoft : flowSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: selected ? AppColors.neon : flowSurfaceHigh,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                icon,
                size: 28,
                color: selected ? AppColors.onNeon : flowText,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A tournament or a team in a list: its logo, its name and a few lines.
class FlowLogoCard extends StatelessWidget {
  const FlowLogoCard({
    super.key,
    required this.picture,
    required this.title,
    this.lines = const [],
    this.trailing,
    required this.selected,
    required this.onTap,
  });

  final Widget picture;
  final String title;

  /// Small lines under the name; empty ones are left out.
  final List<String> lines;
  final Widget? trailing;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: flowSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 11, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: SizedBox.square(dimension: 52, child: picture),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 3),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      for (final line in lines)
                        if (line.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: flowMuted),
                            ),
                          ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The one button of a page, floating over the end of its list.
class FlowFloatingButton extends StatelessWidget {
  const FlowFloatingButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;

  /// Grey while it is null.
  final VoidCallback? onPressed;
  final bool loading;

  /// What a list under the button has to leave free at its end.
  static const room = 88.0;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton(
          onPressed: loading ? null : onPressed,
          child: loading
              ? SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: flowMuted,
                  ),
                )
              : Text(label),
        ),
      ),
    ),
  );
}

/// Grey cards in the place of a list that is still on its way.
class FlowWaitingCards extends StatelessWidget {
  const FlowWaitingCards({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    Widget block(double width, double height, [double radius = 5]) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: flowSurfaceHigh,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    return Semantics(
      label: 'Loading',
      child: Column(
        children: [
          for (var i = 0; i < count; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: flowSurface,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: flowLine),
              ),
              child: Row(
                children: [
                  block(52, 52, 11),
                  const SizedBox(width: 13),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(150, 12),
                      const SizedBox(height: 9),
                      block(90, 10),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A field to look for a name in a list.
class FlowSearchField extends StatelessWidget {
  const FlowSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hint = 'Quick search',
    this.focusNode,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
    style: const TextStyle(fontSize: 14),
    decoration: InputDecoration(
      isDense: true,
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(vertical: 11),
      prefixIcon: Icon(Icons.search_rounded, size: 20, color: flowMuted),
      prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 40),
    ),
  );
}

/// The logo of a tournament filling a square, or its letters.
class FlowCupPicture extends StatelessWidget {
  const FlowCupPicture({super.key, required this.name, required this.logoUrl});

  final String name;
  final String logoUrl;

  @override
  Widget build(BuildContext context) {
    final letters = ColoredBox(
      color: AppColors.neonSoft,
      child: Center(
        child: Text(
          flowShortName(name),
          // It has to fit in the square.
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: AppFonts.display,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: flowTeal,
          ),
        ),
      ),
    );
    if (logoUrl.isEmpty) return letters;
    return ColoredBox(
      color: Colors.white,
      child: Image.network(
        logoUrl,
        fit: BoxFit.cover,
        cacheWidth: 200,
        errorBuilder: (_, _, _) => letters,
      ),
    );
  }
}

/// A few words side by side; the light part follows the finger over the pages
/// of [controller].
class FlowSlider extends StatelessWidget {
  const FlowSlider({
    super.key,
    required this.labels,
    required this.controller,
    required this.page,
    required this.onTap,
  });

  final List<String> labels;
  final PageController controller;
  final int page;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Container(
    height: 22 + MediaQuery.textScalerOf(context).scale(16),
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: flowSurfaceHigh,
      borderRadius: BorderRadius.circular(30),
    ),
    child: Stack(
      children: [
        AnimatedBuilder(
          animation: controller,
          builder: (context, child) {
            final at = controller.hasClients && controller.position.haveDimensions
                ? controller.page ?? page.toDouble()
                : page.toDouble();
            return Align(
              alignment: Alignment(at / (labels.length - 1) * 2 - 1, 0),
              child: child,
            );
          },
          child: FractionallySizedBox(
            widthFactor: 1 / labels.length,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.neon,
                borderRadius: BorderRadius.circular(30),
              ),
            ),
          ),
        ),
        Row(
          children: [
            for (final (i, label) in labels.indexed)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == page,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(i),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: i == page ? AppColors.onNeon : flowMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}
