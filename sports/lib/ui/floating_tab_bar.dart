import 'package:flutter/material.dart';

import 'staggered.dart';

class FloatingTabItem {
  const FloatingTabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// The five app tabs, in bar order. Watch stays in the middle slot.
const kFloatingTabs = <FloatingTabItem>[
  FloatingTabItem(
    icon: Icons.home_outlined,
    activeIcon: Icons.home_rounded,
    label: 'Home',
  ),
  FloatingTabItem(
    icon: Icons.sports_cricket_outlined,
    activeIcon: Icons.sports_cricket_rounded,
    label: 'Cricket',
  ),
  FloatingTabItem(
    icon: Icons.smart_display_outlined,
    activeIcon: Icons.smart_display_rounded,
    label: 'Watch',
  ),
  FloatingTabItem(
    icon: Icons.groups_outlined,
    activeIcon: Icons.groups_rounded,
    label: 'Community',
  ),
  FloatingTabItem(
    icon: Icons.storefront_outlined,
    activeIcon: Icons.storefront_rounded,
    label: 'Store',
  ),
];

/// Solid black floating pill with icon + label tabs.
///
/// When [compact] is true the labels fold away and the bar tightens so the
/// content behind it stays visible while scrolling.
class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({
    super.key,
    required this.index,
    required this.compact,
    required this.onSelect,
  });

  final int index;
  final bool compact;
  final ValueChanged<int> onSelect;

  static const barColor = Color(0xFF080A0D);
  static const activeColor = Color(0xFFC8FF1F);
  static const inactiveColor = Color(0xFFB5AFA6);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final baseHorizontal = width >= 700 ? 64.0 : 30.0;
    final horizontal = baseHorizontal + (compact ? 22.0 : 0.0);
    final barHeight = compact ? 52.0 : 68.0;
    // Taller phones get a little more breathing room under the bar.
    final screenHeight = MediaQuery.sizeOf(context).height;
    final baseBottom = screenHeight >= 800 ? 30.0 : 22.0;
    final bottomMargin = baseBottom + (compact ? -4.0 : 0.0);

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 10),
        child: Theme(
          data: Theme.of(context).copyWith(
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
          ),
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.fromLTRB(
              horizontal,
              0,
              horizontal,
              bottomMargin,
            ),
            child: StaggeredEntrance(
              index: 0,
              offset: 24,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                height: barHeight,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(barHeight / 2),
                  border: Border.all(color: const Color(0xFF262C33)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (var i = 0; i < kFloatingTabs.length; i++)
                      _item(context, kFloatingTabs[i], i),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, FloatingTabItem tab, int itemIndex) {
    final active = index == itemIndex;
    return Expanded(
      child: Tooltip(
        message: tab.label,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => onSelect(itemIndex),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: active ? 44 : 36,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active
                        ? activeColor.withValues(alpha: 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: animation, child: child),
                    ),
                    child: Icon(
                      active ? tab.activeIcon : tab.icon,
                      key: ValueKey<bool>(active),
                      size: 22,
                      color: active ? activeColor : inactiveColor,
                    ),
                  ),
                ),
                ClipRect(
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    heightFactor: compact ? 0 : 1,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 170),
                      curve: Curves.easeInOut,
                      opacity: compact ? 0 : 1,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            tab.label,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              letterSpacing: 0.1,
                              color: active ? activeColor : inactiveColor,
                            ),
                          ),
                        ),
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
  }
}
