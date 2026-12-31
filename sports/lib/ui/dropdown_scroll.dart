import 'package:flutter/material.dart';

/// Wraps a dropdown (an [ExpansionTile]). When it opens, its title moves to
/// the top of the list, so what came out of it is seen without scrolling.
class ScrollsUpWhenOpened extends StatelessWidget {
  const ScrollsUpWhenOpened({super.key, required this.builder});

  /// Hand the callback to `ExpansionTile.onExpansionChanged`.
  final Widget Function(ValueChanged<bool> onExpansionChanged) builder;

  @override
  Widget build(BuildContext context) => builder((open) {
    if (open) _bringUp(context);
  });

  static Future<void> _bringUp(BuildContext tile) async {
    // The list only has room to move once the dropdown has its full height,
    // which takes longer on a slow phone: wait until it stops growing.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    double? room;
    for (var frame = 0; frame < 40; frame++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!tile.mounted) return;
      final now = Scrollable.maybeOf(tile)?.position.maxScrollExtent;
      if (now == room) break;
      room = now;
    }
    final still = MediaQuery.maybeDisableAnimationsOf(tile) ?? false;
    await Scrollable.ensureVisible(
      tile,
      duration: still ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }
}
