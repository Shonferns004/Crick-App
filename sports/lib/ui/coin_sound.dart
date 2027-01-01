import 'package:flutter/services.dart';

/// The ring of the coin. A phone that cannot play it stays silent.
abstract final class CoinSound {
  static const _channel = MethodChannel('actiscore/sound');

  /// Reads the sound, so that it starts together with the tap.
  static Future<void> load() => _call('load');

  static Future<void> play() => _call('play');

  static Future<void> _call(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }
}
