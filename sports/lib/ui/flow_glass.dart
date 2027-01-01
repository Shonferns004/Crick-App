import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import 'start_match_shared.dart';
import 'theme.dart';

/// Questions, notes and menus of the match pages lie on a pane of glass.

bool get _dark => Appearance.palette.isDark;

/// A pane of frosted glass: what lies behind it shines through, blurred.
class FlowGlass extends StatelessWidget {
  const FlowGlass({
    super.key,
    required this.child,
    this.radius = 34,
    this.tint,
    this.shown = 1,
  });

  final Widget child;
  final double radius;

  /// A breath of this colour in the glass and along its edge.
  final Color? tint;

  /// 0 to 1, while the pane appears. Glass in a fading layer has nothing
  /// behind it to blur, so the pane fades by itself.
  final double shown;

  @override
  Widget build(BuildContext context) {
    final plain = _dark ? const Color(0xFF2B3138) : const Color(0xFFF4F5F7);
    final glass = tint == null
        ? plain
        : Color.lerp(plain, tint, _dark ? 0.16 : 0.24)!;
    final edge =
        tint?.withValues(alpha: 0.75) ??
        (_dark ? const Color(0x3DFFFFFF) : const Color(0x26000000));
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: (_dark ? 0.5 : 0.2) * shown),
            blurRadius: 30,
            offset: const Offset(0, 8),
            // Only around the pane: nothing dark shows through it.
            blurStyle: BlurStyle.outer,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18 * shown, sigmaY: 18 * shown),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: corners,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  glass.withValues(alpha: (_dark ? 0.84 : 0.88) * shown),
                  glass.withValues(alpha: (_dark ? 0.70 : 0.74) * shown),
                ],
              ),
              border: Border.all(
                color: edge.withValues(alpha: edge.a * shown),
                width: 0.8,
              ),
            ),
            child: Opacity(
              opacity: shown,
              child: Material(
                type: MaterialType.transparency,
                textStyle: TextStyle(
                  fontFamily: AppFonts.body,
                  color: flowText,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [text] with everything between two `**` in bold.
Widget flowWords(String text, TextStyle style) {
  if (!text.contains('**')) return Text(text, style: style);
  return Text.rich(
    TextSpan(
      children: [
        for (final (i, part) in text.split('**').indexed)
          TextSpan(
            text: part,
            style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w800) : null,
          ),
      ],
    ),
    style: style,
  );
}

/// A question or a remark with one answer or two beside each other.
Future<bool?> showFlowAnswers(
  BuildContext context, {
  required String title,
  required String text,
  required List<(String, bool)> answers,
  bool dismissible = true,
}) => showGeneralDialog<bool>(
  context: context,
  barrierDismissible: dismissible,
  barrierLabel: 'Close',
  barrierColor: Colors.black.withValues(alpha: _dark ? 0.45 : 0.26),
  transitionDuration: const Duration(milliseconds: 240),
  transitionBuilder: (_, _, _, child) => child,
  pageBuilder: (dialogContext, animation, _) => FlowTheme(
    child: AnimatedBuilder(
      animation: animation,
      builder: (_, _) {
        final shown = Curves.easeOutCubic.transform(animation.value);
        return Transform.scale(
          scale: 1.07 - 0.07 * shown,
          child: Dialog(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 322),
              child: FlowGlass(
                shown: shown,
                child: _answers(dialogContext, title, text, answers),
              ),
            ),
          ),
        );
      },
    ),
  ),
);

Widget _answers(
  BuildContext context,
  String title,
  String text,
  List<(String, bool)> answers,
) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (title.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ),
      // The answers stay in sight when the text is long.
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: flowWords(
            text,
            TextStyle(
              fontSize: title.isEmpty ? 16 : 15,
              height: 1.36,
              color: title.isEmpty
                  ? flowText
                  : Color.lerp(flowMuted, flowText, 0.25),
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
      Row(
        children: [
          for (final (i, (label, value)) in answers.indexed) ...[
            if (i > 0) const SizedBox(width: 9),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: _dark
                      ? const Color(0x29FFFFFF)
                      : const Color(0x1F15181C),
                  foregroundColor: flowText,
                  textStyle: const TextStyle(
                    fontFamily: AppFonts.body,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => Navigator.pop(context, value),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1),
                ),
              ),
            ),
          ],
        ],
      ),
    ],
  ),
);

/* ---------------------------------------------------------------- a note */

OverlayEntry? _toast;

/// Says [text] at the top of the page for a moment, over whatever page is
/// open: with a glowing tick, or in red when it is not [good].
void flowToast(BuildContext context, String text, {bool good = true}) =>
    flowToastOn(
      Navigator.of(context, rootNavigator: true).overlay!,
      text,
      good: good,
    );

/// The same for somebody whose page is gone by then.
void flowToastOn(OverlayState overlay, String text, {bool good = true}) {
  _removeToast();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Toast(
      text: text,
      good: good,
      onGone: () {
        if (identical(_toast, entry)) _removeToast();
      },
    ),
  );
  _toast = entry;
  overlay.insert(entry);
}

void _removeToast() {
  _toast
    ?..remove()
    ..dispose();
  _toast = null;
}

/// Says [text] in red for a moment: something is missing or went wrong.
void flowWarn(BuildContext context, String text) =>
    flowToast(context, text, good: false);

class _Toast extends StatefulWidget {
  const _Toast({required this.text, required this.good, required this.onGone});

  final String text;
  final bool good;
  final VoidCallback onGone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
    reverseDuration: const Duration(milliseconds: 300),
  )..forward();

  /// Long words need longer to be read.
  late final Timer _stay = Timer(
    Duration(milliseconds: 2600 + 30 * widget.text.length),
    () async {
      await _show.animateBack(0, curve: Curves.easeIn);
      if (mounted) widget.onGone();
    },
  );

  @override
  void initState() {
    super.initState();
    _stay;
  }

  @override
  void dispose() {
    _stay.cancel();
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
    top: MediaQuery.paddingOf(context).top + 12,
    left: 16,
    right: 16,
    // Whatever is under it can still be tapped.
    child: IgnorePointer(
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: AnimatedBuilder(
            animation: _show,
            builder: (_, _) {
              double part(double from, double to, Curve curve) => Interval(
                from,
                to,
                curve: curve,
              ).transform(_show.value);
              final shown = part(0, 0.42, Curves.easeOutCubic);
              return Transform.translate(
                offset: Offset(0, -18 * (1 - shown)),
                child: FlowGlass(
                  radius: 28,
                  shown: shown,
                  tint: widget.good ? AppColors.neon : AppColors.liveRed,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 20, 10),
                      child: Row(
                        children: [
                          _mark(
                            part(0.18, 0.62, Curves.easeOutBack),
                            part(0.3, 1, Curves.easeInOut),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                widget.text,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );

  /// The tick or the cross in its glowing circle. The glow swells once and
  /// then stays, softly.
  Widget _mark(double size, double glow) {
    final color = widget.good ? AppColors.neon : AppColors.liveRed;
    final light = glow < 0.5 ? glow * 2 : 1 - (glow - 0.5) * 0.9;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.good
            ? Color.lerp(flowSurface, color, _dark ? 0.24 : 0.42)
            : color,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.75 * light),
            blurRadius: 18 * light,
            spreadRadius: 2.5 * light,
          ),
        ],
      ),
      child: Transform.scale(
        scale: size,
        child: Icon(
          widget.good ? Icons.check_rounded : Icons.close_rounded,
          size: 21,
          color: widget.good ? flowTeal : Colors.white,
        ),
      ),
    );
  }
}

/* ---------------------------------------------------------------- a menu */

/// A list of things to do that opens under the gear at the top right. Answers
/// the one that was tapped.
Future<T?> showFlowMenu<T>(
  BuildContext context,
  List<({T value, Widget icon, String label})> items,
) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Close',
  barrierColor: Colors.transparent,
  transitionDuration: const Duration(milliseconds: 240),
  transitionBuilder: (_, _, _, child) => child,
  pageBuilder: (menuContext, animation, _) => FlowTheme(
    child: SafeArea(
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 14, 16),
          child: AnimatedBuilder(
            animation: animation,
            builder: (_, child) {
              final shown = Curves.easeOutCubic.transform(animation.value);
              return Transform.scale(
                scale: 0.72 + 0.28 * shown,
                alignment: Alignment.topRight,
                child: FlowGlass(radius: 28, shown: shown, child: child!),
              );
            },
            child: IntrinsicWidth(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 216),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in items)
                        InkWell(
                          onTap: () => Navigator.pop(menuContext, item.value),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 24,
                                  child: Center(
                                    child: IconTheme(
                                      data: IconThemeData(
                                        size: 21,
                                        color: flowText,
                                      ),
                                      child: item.icon,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 15),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);
