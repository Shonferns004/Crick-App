import 'package:flutter/foundation.dart';

import 'v1_api.dart';

/// How people reach ActiScore. The server knows the number and the address
/// (SUPPORT_PHONE and SUPPORT_EMAIL there), so they change without a new app.
@immutable
class SupportContact {
  const SupportContact({
    this.email = 'support@acticossportsandevents.com',
    this.phone = '',
  });

  final String email;

  /// Like +919800000000; empty without a WhatsApp number.
  final String phone;

  /// Opens the chat with support in WhatsApp.
  Uri? whatsApp([String text = 'Hi ActiScore team, ']) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    return digits.isEmpty
        ? null
        : Uri.parse(
            'https://wa.me/$digits?text=${Uri.encodeComponent(text)}',
          );
  }

  /// Opens a new mail to support.
  Uri mail([String subject = 'ActiScore support']) => Uri.parse(
    'mailto:$email?subject=${Uri.encodeComponent(subject)}',
  );

  static final ValueNotifier<SupportContact> now = ValueNotifier(
    const SupportContact(),
  );
  static bool _asked = false;

  /// Asks the server once. Until it answers, the usual address is there.
  static Future<void> load() async {
    if (_asked) return;
    _asked = true;
    try {
      final json = await V1Api().fetchPublic('/support');
      final email = '${json['email'] ?? ''}';
      now.value = SupportContact(
        email: email.contains('@') ? email : now.value.email,
        phone: '${json['phone'] ?? ''}',
      );
    } catch (_) {
      _asked = false;
    }
  }

  @visibleForTesting
  static void reset() {
    _asked = false;
    now.value = const SupportContact();
  }
}
