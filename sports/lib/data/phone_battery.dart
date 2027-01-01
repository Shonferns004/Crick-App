import 'package:flutter/services.dart';

const _channel = MethodChannel('actiscore/battery');

/// How full the battery of this phone is, in percent, while nothing charges
/// it; null when it is charged or nobody knows.
Future<int?> batteryLeft() async {
  try {
    final left = await _channel.invokeMethod<int>('left');
    return left == null || left < 0 || left > 100 ? null : left;
  } on MissingPluginException {
    // Only the Android app has this.
    return null;
  } on PlatformException {
    return null;
  }
}
