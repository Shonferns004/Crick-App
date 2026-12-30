import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'contact_player.dart';

/// Why the phone's contacts could not be read.
enum ContactsProblem {
  /// The person said no; they can be asked again.
  denied,

  /// Android does not ask again: only its settings can change it.
  blocked,

  failed,
}

/// The numbers in the phone's contact list. Names stay on the phone.
class PhoneContacts {
  const PhoneContacts();

  static const _channel = MethodChannel('actiscore/contacts');

  /// The most the server checks at once.
  static const _limit = 3000;

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Asks for permission when needed. With country code and without doubles;
  /// throws a [ContactsProblem].
  Future<List<String>> numbers() async {
    try {
      final raw = await _channel.invokeListMethod<String>('numbers');
      return {
        for (final number in raw ?? const <String>[]) ?phoneE164(number),
      }.take(_limit).toList();
    } on PlatformException catch (error) {
      throw ContactsProblem.values.asNameMap()[error.code] ??
          ContactsProblem.failed;
    } on MissingPluginException {
      throw ContactsProblem.failed;
    }
  }

  Future<void> openSettings() => _channel.invokeMethod('settings');
}
