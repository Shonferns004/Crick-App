import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../data/message_api.dart';
import '../state/app_state.dart';
import 'chat_screen.dart';
import 'dispose_on_close.dart';
import 'theme.dart';

/// Opens the chat with a tournament's organiser, or asks for the first message
/// when there is none yet.
Future<void> messageOrganiser(
  BuildContext context, {
  required String tournamentId,
  required String tournamentName,
  MessageApi api = const MessageApi(),
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));
  if (AppScope.of(context).session == null) {
    say('Log in to message the organiser.');
    return;
  }
  Future<Conversation?> known() async =>
      (await api.list(tournamentId: tournamentId)).items
          .where((chat) => !chat.isOrganiser)
          .firstOrNull;
  try {
    var chat = await known();
    if (!context.mounted) return;
    if (chat == null) {
      chat = await showMessageRequest(
        context,
        tournamentId: tournamentId,
        tournamentName: tournamentName,
        api: api,
      );
      if (chat == null) return;
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ChatScreen(conversationId: chat!.id, initial: chat, api: api),
      ),
    );
  } catch (error) {
    say(friendlyError(error, 'Could not open the chat.'));
  }
}

/// The first message to an organiser. Answers the new conversation, or null
/// when nothing was sent.
Future<Conversation?> showMessageRequest(
  BuildContext context, {
  required String tournamentId,
  required String tournamentName,
  MessageApi api = const MessageApi(),
}) {
  final text = TextEditingController();
  return showModalBottomSheet<Conversation>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => DisposeOnClose(
      notifiers: [text],
      child: _RequestSheet(
        text: text,
        tournamentId: tournamentId,
        tournamentName: tournamentName,
        api: api,
      ),
    ),
  );
}

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({
    required this.text,
    required this.tournamentId,
    required this.tournamentName,
    required this.api,
  });

  final TextEditingController text;
  final String tournamentId;
  final String tournamentName;
  final MessageApi api;

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  static const _questions = [
    'Is a team slot still open?',
    'What is the entry fee?',
    'When are the matches?',
  ];

  /// One for the whole sheet: a second try after a lost answer is the same
  /// request, not another one.
  final String _clientId = MessageApi.newClientId();
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    final text = widget.text.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Write your question first.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final chat = await widget.api.ask(widget.tournamentId, text, _clientId);
      if (mounted) Navigator.pop(context, chat);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = friendlyError(error, 'Could not send. Please try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Message the organiser',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              widget.tournamentName,
              style: TextStyle(fontSize: 13, color: muted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: widget.text,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Your question',
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final question in _questions)
                  ActionChip(
                    backgroundColor: AppColors.iosCardElevated,
                    label: Text(question, style: const TextStyle(fontSize: 12)),
                    onPressed: () => widget.text.text = question,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'You can chat once the organiser accepts. They see your name, '
              'not your phone number.',
              style: TextStyle(fontSize: 12, height: 1.4, color: muted),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _sending ? null : _send,
              child: Text(_sending ? 'Sending…' : 'Send request'),
            ),
          ],
        ),
      ),
    );
  }
}
