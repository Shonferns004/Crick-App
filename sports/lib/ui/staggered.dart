import 'dart:async';

import 'package:flutter/material.dart';

/// Fade-in-up entrance used across the app.
///
/// Flutter equivalents of the web requirements:
/// - IntersectionObserver -> [Scrollable] viewport checks before starting.
/// - prefers-reduced-motion -> [MediaQueryData.disableAnimations].
///
/// The widget reserves its final layout from the first frame, so content does
/// not shift. It only transforms and fades the painted child.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.delay,
    this.duration = const Duration(milliseconds: 440),
    this.offset = 18,
    this.enabled = true,
    this.triggerOnVisible = true,
  });

  final Widget child;
  final int index;
  final Duration? delay;
  final Duration duration;
  final double offset;
  final bool enabled;
  final bool triggerOnVisible;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;
  late final DateTime _createdAt;
  ScrollPosition? _scrollPosition;
  Timer? _delayTimer;
  bool _started = false;
  bool _checkScheduled = false;

  @override
  void initState() {
    super.initState();
    _createdAt = DateTime.now();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scrollPosition) {
      _scrollPosition?.removeListener(_checkVisibility);
      _scrollPosition = position;
      _scrollPosition?.addListener(_checkVisibility);
    }
    _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      _checkVisibility();
    });
  }

  void _checkVisibility() {
    if (!mounted || _started || !widget.enabled) return;
    final media = MediaQuery.maybeOf(context);
    if (media?.disableAnimations ?? false) {
      _start(immediate: true);
      return;
    }
    if (!widget.triggerOnVisible) {
      _start();
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      _scheduleCheck();
      return;
    }
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final screenHeight = media?.size.height ?? 800;
    if (bottom > -48 && top < screenHeight + 48) {
      _start();
    }
  }

  void _start({bool immediate = false}) {
    if (_started) return;
    _started = true;
    _scrollPosition?.removeListener(_checkVisibility);
    _scrollPosition = null;
    if (immediate) {
      _controller.value = 1;
      return;
    }
    final elapsed = DateTime.now().difference(_createdAt);
    final baseDelay =
        widget.delay ?? Duration(milliseconds: widget.index.clamp(0, 5) * 90);
    final delay = elapsed < const Duration(milliseconds: 700)
        ? baseDelay
        : Duration.zero;
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _scrollPosition?.removeListener(_checkVisibility);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!widget.enabled || reduceMotion) return widget.child;
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        final value = _curve.value;
        if (value >= 1) return child!;
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, widget.offset * (1 - value)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Wraps a list of page sections with sequential entrance delays.
List<Widget> staggeredChildren(List<Widget> children, {int start = 0}) {
  return [
    for (var i = 0; i < children.length; i++)
      StaggeredEntrance(index: start + i, child: children[i]),
  ];
}
