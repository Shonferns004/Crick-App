import 'package:flutter/services.dart';

const _channel = MethodChannel('actiscore/screen');

/// Keeps the phone from switching its screen off, while a film plays.
Future<void> keepScreenOn(bool on) async {
  try {
    await _channel.invokeMethod<void>('awake', on);
  } on MissingPluginException {
    // Only the Android app has this.
  } on PlatformException {
    // The film plays all the same.
  }
}
