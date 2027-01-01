import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// The height that stays on screen of an app bar over a picture.
double pinnedBarHeight(BuildContext context) =>
    MediaQuery.paddingOf(context).top + kToolbarHeight;

/// The last part of the header of a page with tabs, inside a
/// [NestedScrollView]. The page below begins [by] pixels before this ends, so
/// that it has exactly the room under the pinned app bar when the header is
/// scrolled away. Use it together with [TabsBelowHeader].
class SliverTucked extends SingleChildRenderObjectWidget {
  const SliverTucked({super.key, required this.by, required Widget sliver})
    : super(child: sliver);

  final double by;

  @override
  RenderSliverTucked createRenderObject(BuildContext context) =>
      RenderSliverTucked(by);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverTucked renderObject,
  ) => renderObject.by = by;
}

class RenderSliverTucked extends RenderProxySliver {
  RenderSliverTucked(this._by);

  double _by;
  set by(double value) {
    if (value == _by) return;
    _by = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    final own = child!.geometry!;
    if (own.scrollOffsetCorrection != null) {
      geometry = own;
      return;
    }
    final scrollExtent = (own.scrollExtent - _by).clamp(0.0, double.infinity);
    geometry = SliverGeometry(
      scrollExtent: scrollExtent,
      paintOrigin: own.paintOrigin,
      paintExtent: own.paintExtent,
      layoutExtent: (scrollExtent - constraints.scrollOffset).clamp(
        0.0,
        own.paintExtent,
      ),
      maxPaintExtent: own.maxPaintExtent,
      maxScrollObstructionExtent: own.maxScrollObstructionExtent,
      hitTestExtent: own.hitTestExtent,
      visible: own.visible,
      hasVisualOverflow: own.hasVisualOverflow,
      cacheExtent: own.cacheExtent,
    );
  }
}

/// The tab bar and its pages below a header that ends with [SliverTucked].
/// The tabs stay under the app bar, and no page ever begins behind them.
class TabsBelowHeader extends StatelessWidget {
  const TabsBelowHeader({
    super.key,
    required this.tabs,
    required this.color,
    required this.child,
  });

  final PreferredSizeWidget tabs;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bar = pinnedBarHeight(context);
    final least = bar + tabs.preferredSize.height;
    return LayoutBuilder(
      builder: (context, box) {
        // A tall header on a small screen leaves less than the tabs need; the
        // rest is below the edge of the screen until it is scrolled up.
        final height = box.maxHeight < least ? least : box.maxHeight;
        return OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: height,
          maxHeight: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: bar),
              Material(color: color, child: tabs),
              Expanded(child: child),
            ],
          ),
        );
      },
    );
  }
}
