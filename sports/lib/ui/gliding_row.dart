import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Children beside each other. When their order changes, each one glides to its
/// new place, so every child needs a key.
class GlidingRow extends StatefulWidget {
  const GlidingRow({super.key, required this.children, this.spacing = 8});

  final List<Widget> children;
  final double spacing;

  @override
  State<GlidingRow> createState() => _GlidingRowState();
}

class _GlidingRowState extends State<GlidingRow>
    with SingleTickerProviderStateMixin {
  late final _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Glide(
    glide: _glide,
    spacing: widget.spacing,
    children: widget.children,
  );
}

class _Glide extends MultiChildRenderObjectWidget {
  const _Glide({
    required this.glide,
    required this.spacing,
    required super.children,
  });

  final AnimationController glide;
  final double spacing;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlide(glide, spacing);

  @override
  void updateRenderObject(BuildContext context, _RenderGlide renderObject) =>
      renderObject.spacing = spacing;
}

class _Place extends ContainerBoxParentData<RenderBox> {
  /// Where the child was, and where it belongs; null before the first layout.
  double from = 0;
  double? to;
}

class _RenderGlide extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _Place>,
        RenderBoxContainerDefaultsMixin<RenderBox, _Place> {
  _RenderGlide(this._glide, this._spacing);

  final AnimationController _glide;

  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _glide.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _glide.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Place) child.parentData = _Place();
  }

  double _now(_Place place) => lerpDouble(
    place.from,
    place.to,
    Curves.easeOutCubic.transform(_glide.value),
  )!;

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    var height = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      height = child.getMaxIntrinsicHeight(double.infinity).clamp(
        height,
        double.infinity,
      );
    }
    return height;
  }

  @override
  void performLayout() {
    var x = 0.0;
    var height = 0.0;
    var moved = false;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(
        BoxConstraints(maxHeight: constraints.maxHeight),
        parentUsesSize: true,
      );
      if (child.size.height > height) height = child.size.height;
      final place = child.parentData! as _Place;
      if (place.to == null) {
        place.from = x;
      } else {
        place.from = _now(place);
        if (place.from != x) moved = true;
      }
      place.to = x;
      x += child.size.width + _spacing;
    }
    size = constraints.constrain(
      Size(firstChild == null ? 0 : x - _spacing, height),
    );
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final place = child.parentData! as _Place;
      place.offset = Offset(place.to!, (height - child.size.height) / 2);
    }
    if (moved) _glide.forward(from: 0);
  }

  Offset _offset(RenderBox child) {
    final place = child.parentData! as _Place;
    return Offset(_now(place), place.offset.dy);
  }

  /// The first child lies on top: it is the one that was just chosen.
  @override
  void paint(PaintingContext context, Offset offset) {
    for (var child = lastChild; child != null; child = childBefore(child)) {
      context.paintChild(child, offset + _offset(child));
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final offset = _offset(child);
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final box = child;
      if (result.addWithPaintOffset(
        offset: _offset(box),
        position: position,
        hitTest: (result, at) => box.hitTest(result, position: at),
      )) {
        return true;
      }
    }
    return false;
  }
}
