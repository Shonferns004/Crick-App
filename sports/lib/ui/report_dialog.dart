import 'package:flutter/material.dart';

/// Asks why something is reported. Null when the person changed their mind.
/// With [blockName] they can block that person at the same time.
Future<({String reason, bool block})?> askReportReason(
  BuildContext context, {
  required String title,
  required List<String> reasons,
  String? blockName,
}) {
  var reason = reasons.first;
  var block = blockName != null;
  return showDialog(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        scrollable: true,
        title: Text(title),
        contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
        content: RadioGroup<String>(
          groupValue: reason,
          onChanged: (value) => setDialogState(() => reason = value!),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final option in reasons)
                RadioListTile<String>(
                  value: option,
                  title: Text(option, style: const TextStyle(fontSize: 14)),
                ),
              if (blockName != null)
                CheckboxListTile(
                  value: block,
                  onChanged: (value) =>
                      setDialogState(() => block = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Also block $blockName',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, (
              reason: reason,
              block: block,
            )),
            child: const Text('Report'),
          ),
        ],
      ),
    ),
  );
}
