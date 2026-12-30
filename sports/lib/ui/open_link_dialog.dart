import 'package:flutter/material.dart';

import '../data/shared_link.dart';
import '../state/app_state.dart';
import 'dispose_on_close.dart';

/// For links that did not open the app by themselves.
Future<void> openSharedLink(BuildContext context) async {
  final app = AppScope.of(context);
  final text = TextEditingController();
  String? error;
  final route = await showDialog<String>(
    context: context,
    builder: (dialogContext) => DisposeOnClose(
      notifiers: [text],
      child: StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Open a link'),
          content: TextField(
            controller: text,
            autofocus: true,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: 'Paste the link or the whole message',
              errorText: error,
              errorMaxLines: 3,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final found = routeFromSharedText(text.text);
                if (found == null) {
                  setDialogState(
                    () => error =
                        'Paste one ActiScore tournament, match or registration link. If the message has several links, use only yours.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, found);
              },
              child: const Text('Open'),
            ),
          ],
        ),
      ),
    ),
  );
  // The home screen opens it, exactly like a link tapped outside the app.
  if (route != null) await app.setPendingRoute(route);
}
