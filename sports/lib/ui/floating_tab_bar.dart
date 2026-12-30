import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'staggered.dart';
import 'theme.dart';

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

/// Glassy floating pill with icon + label tabs, matching the iOS home design.
///
/// [compact] is kept for the shell's scroll listener, but the bar keeps its
/// labels so it always matches the reference design.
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

  static const barColor = Color(0xE61C1C1E);
  static const activeColor = AppColors.limeVolt;
  static const inactiveColor = AppColors.textMuted;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 448),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StaggeredEntrance(
                    index: 0,
                    offset: 24,
                    child: AnimatedScale(
                      scale: compact ? 0.88 : 1,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.center,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadii.full),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 18,
                              offset: Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadii.full),
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.full,
                                ),
                                border: Border.all(
                                  color: AppColors.iosHairline,
                                ),
                              ),
                              child: Row(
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
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 128,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(AppRadii.full),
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

  Widget _item(BuildContext context, FloatingTabItem tab, int itemIndex) {
    final active = index == itemIndex;
    return Expanded(
      child: Tooltip(
        message: tab.label,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.full),
          onTap: () => onSelect(itemIndex),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  active ? tab.activeIcon : tab.icon,
                  size: 20,
                  color: active ? activeColor : inactiveColor,
                ),
                const SizedBox(height: 4),
                // "Community" gets a little smaller on narrow phones, not cut.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      softWrap: false,
                      style: AppText.labelMd.copyWith(
                        color: inactiveColor,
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
  }
}
