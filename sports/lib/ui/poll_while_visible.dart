import 'dart:async';

import 'package:flutter/widgets.dart';

/// Calls [poll] at once and then every [pollEvery], but only while this page
/// is on top and the app is in front.
mixin PollWhileVisible<W extends StatefulWidget> on State<W> {
  Duration get pollEvery;

  /// Must not throw.
  Future<void> poll();

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  bool _inFront = true;
  bool _onTop = false;
  bool _polling = false;

  bool get isVisible => mounted && _inFront && _onTop;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onShow: () => _change(inFront: true),
      onHide: () => _change(inFront: false),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _change(onTop: ModalRoute.isCurrentOf(context) ?? true);
  }

  void _change({bool? inFront, bool? onTop}) {
    final before = isVisible;
    _inFront = inFront ?? _inFront;
    _onTop = onTop ?? _onTop;
    if (!isVisible) {
      _timer?.cancel();
    } else if (!before) {
      pollNow();
    }
  }

  Future<void> pollNow() async {
    _timer?.cancel();
    if (_polling) return;
    _polling = true;
    await poll();
    _polling = false;
    if (isVisible) _timer = Timer(pollEvery, pollNow);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}
