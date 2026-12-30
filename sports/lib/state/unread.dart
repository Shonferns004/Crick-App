import 'package:flutter/foundation.dart';

import '../data/api_client.dart';
import '../data/message_api.dart';

const Unread _none = (messages: 0, requests: 0, notifications: 0);

/// The numbers on the badges of the bell and of Messages.
final ValueNotifier<Unread> unread = ValueNotifier(_none);

/// Asks the server for the numbers again; without a connection the old ones
/// stay.
Future<void> refreshUnread() async {
  final token = ApiClient.accessToken();
  if (token.isEmpty) {
    unread.value = _none;
    return;
  }
  try {
    final fresh = await const MessageApi().unread();
    // Not for somebody who has signed out in the meantime.
    if (ApiClient.accessToken().isNotEmpty) unread.value = fresh;
  } catch (_) {
    // The next round tries again.
  }
}
