import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/message_api.dart';
import '../state/app_state.dart';
import '../state/chat_outbox.dart';
import '../state/unread.dart';
import 'community_request.dart';
import 'message_organiser.dart';
import 'poll_while_visible.dart';
import 'report_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

/// One chat, about a tournament or a Community listing. New messages are
/// fetched every few seconds, only while this page is on screen.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.conversationId,
    this.initial,
    this.api = const MessageApi(),
  });

  final String conversationId;

  /// What the list already knows, shown until the chat is loaded.
  final Conversation? initial;
  final MessageApi api;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with PollWhileVisible {
  final _text = TextEditingController();
  final _outbox = ChatOutbox.instance;
  late final StreamSubscription<(String, ChatMessage)> _sent;
  late Conversation? _chat = widget.initial;

  /// By their number.
  final Map<int, ChatMessage> _messages = {};

  /// Up to here everything has been fetched. A message sent from this phone
  /// can be newer than one of the other person that is not here yet.
  int _fetched = 0;
  int _read = 0;
  bool _hasOlder = false;
  bool _loadingOlder = false;
  bool _loaded = false;
  bool _offline = false;
  bool _busy = false;
  String? _error;

  /// Counts this person's own changes, so that an answer that was on its way
  /// before one does not undo it on the screen.
  int _changes = 0;

  @override
  Duration get pollEvery => Duration(seconds: _offline ? 8 : 4);

  @override
  void initState() {
    super.initState();
    _outbox.addListener(_refresh);
    _sent = _outbox.sent.listen((sent) {
      if (sent.$1 != widget.conversationId || !mounted) return;
      setState(() => _messages[sent.$2.seq] = sent.$2);
    });
  }

  @override
  void dispose() {
    _outbox.removeListener(_refresh);
    _sent.cancel();
    _text.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Future<void> poll() async {
    final changes = _changes;
    try {
      final page = await widget.api.open(
        widget.conversationId,
        after: _loaded ? _fetched : null,
      );
      if (!mounted) return;
      setState(() {
        if (changes == _changes && !_busy) _chat = page.conversation;
        for (final message in page.messages) {
          _messages[message.seq] = message;
          if (message.seq > _fetched) _fetched = message.seq;
        }
        if (!_loaded) _hasOlder = page.hasOlder;
        _loaded = true;
        _offline = false;
        _error = null;
      });
      // The connection works, so what is waiting can go now.
      unawaited(_outbox.wake());
      unawaited(_markRead());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _offline = error is! ApiException || error.temporary;
        if (!_loaded) {
          _error = friendlyError(error, 'Could not load this chat.');
        }
      });
    }
  }

  Future<void> _markRead() async {
    final seq = _fetched;
    if (seq <= _read || !isVisible || _chat!.needsAnswer) return;
    _read = seq;
    try {
      await widget.api.markRead(widget.conversationId, seq);
      await refreshUnread();
    } catch (_) {
      _read = 0;
    }
  }

  Future<void> _loadOlder() async {
    if (!_hasOlder || _loadingOlder || _messages.isEmpty) return;
    setState(() => _loadingOlder = true);
    try {
      final first = _messages.keys.reduce((a, b) => a < b ? a : b);
      final page = await widget.api.open(widget.conversationId, before: first);
      if (!mounted) return;
      setState(() {
        for (final message in page.messages) {
          _messages[message.seq] = message;
        }
        _hasOlder = page.hasOlder;
      });
    } catch (_) {
      // Scrolling again tries again.
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    _text.clear();
    await _outbox.send(widget.conversationId, text);
  }

  /// Runs one change of the chat and shows the chat as it is afterwards.
  Future<bool> _change(Future<Conversation> Function() call) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final chat = await call();
      _changes++;
      if (mounted) setState(() => _chat = chat);
      unawaited(refreshUnread());
      return true;
    } catch (error) {
      if (mounted) _toast(friendlyError(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _answer(bool accept) =>
      _change(() => widget.api.answer(widget.conversationId, accept: accept));

  Future<void> _setBlocked(bool blocked) async {
    final name = _chat!.otherName;
    if (blocked &&
        !await _confirm(
          'Block $name?',
          'You will not get messages from each other. They are not told about it.',
          'Block',
        )) {
      return;
    }
    await _change(
      () => widget.api.block(widget.conversationId, blocked: blocked),
    );
  }

  Future<void> _report() async {
    final answer = await askReportReason(
      context,
      title: 'Report this chat',
      reasons: const [
        'Spam or advertising',
        'Rude or abusive messages',
        'Asks for money or looks like fraud',
        'Pretends to be somebody else',
      ],
      blockName: _chat!.blockedByMe ? null : _chat!.otherName,
    );
    if (answer == null) return;
    final done = await _change(
      () => widget.api.report(
        widget.conversationId,
        answer.reason,
        block: answer.block,
      ),
    );
    if (done && mounted) {
      _toast('Thank you. We will look at the last messages of this chat.');
    }
  }

  Future<void> _setNumberShared(bool share) async {
    final phone = AppScope.of(context).phone;
    final name = _chat!.otherName;
    if (share &&
        !await _confirm(
          'Share your WhatsApp number?',
          '$name will see ${phone.isEmpty ? 'your phone number' : phone} and can '
              'call you or write to you on WhatsApp.\n\n'
              'You can hide it here again, but $name may have saved it by then.',
          'Share my number',
        )) {
      return;
    }
    final done = await _change(
      () => widget.api.shareNumber(widget.conversationId, share: share),
    );
    if (!done || !mounted) return;
    if (share) {
      unawaited(pollNow());
    } else {
      _toast('$name can no longer see your number here.');
    }
  }

  Future<void> _openWhatsApp() async {
    final digits = _chat!.otherNumber!.replaceAll(RegExp(r'[^0-9]'), '');
    final opened = await launchUrl(
      Uri.parse('https://wa.me/$digits'),
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!opened && mounted) _toast('WhatsApp could not open.');
  }

  Future<void> _askAgain() async {
    final chat = _chat!;
    final Conversation? again;
    try {
      again = chat.about != null
          ? await askInCommunityAgain(context, chat)
          : await showMessageRequest(
              context,
              tournamentId: chat.tournamentId!,
              tournamentName: chat.tournamentName,
              api: widget.api,
            );
    } catch (error) {
      if (mounted) _toast(friendlyError(error, 'Could not ask again.'));
      return;
    }
    if (again != null && mounted) {
      _changes++;
      setState(() => _chat = again);
      unawaited(pollNow());
    }
  }

  Future<void> _outgoingTapped(OutgoingMessage message) async {
    if (message.error == null) return;
    final retry = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Message not sent'),
        content: Text(message.error!),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Delete'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
    if (retry == true) await _outbox.retry(message);
    if (retry == false) await _outbox.discard(message);
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    _toast('Message copied');
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: chat == null
            ? const Text('Chat')
            : Row(
                children: [
                  PersonAvatar(name: chat.otherName, url: chat.otherAvatar),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chat.otherName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (chat.tournamentName.isNotEmpty)
                          Text(
                            chat.tournamentName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
        actions: [
          if (chat?.otherNumber != null)
            IconButton(
              tooltip: 'Open WhatsApp',
              onPressed: _openWhatsApp,
              icon: const Icon(Icons.call_outlined),
            ),
          if (chat != null)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (chat.numberShared)
                  PopupMenuItem(
                    value: () => _setNumberShared(false),
                    child: const Text('Hide my WhatsApp number'),
                  )
                else if (chat.canSend)
                  PopupMenuItem(
                    value: () => _setNumberShared(true),
                    child: const Text('Share my WhatsApp number'),
                  ),
                PopupMenuItem(
                  value: () => _setBlocked(!chat.blockedByMe),
                  child: Text(chat.blockedByMe ? 'Unblock' : 'Block'),
                ),
                PopupMenuItem(value: _report, child: const Text('Report')),
              ],
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: !_loaded && _error != null
            ? EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Could not open this chat',
                body: _error!,
                action: FilledButton(
                  onPressed: pollNow,
                  child: const Text('Retry'),
                ),
              )
            : !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_offline) const _OfflineStrip(),
                  Expanded(child: _list()),
                  _bottom(chat!),
                ],
              ),
      ),
    );
  }

  Widget _list() {
    final waiting = _outbox.of(widget.conversationId);
    final seqs = _messages.keys.toList()..sort((a, b) => b.compareTo(a));
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 300) _loadOlder();
        return false;
      },
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        itemCount: waiting.length + seqs.length + (_loadingOlder ? 1 : 0),
        itemBuilder: (context, index) {
          if (index < waiting.length) {
            final message = waiting[waiting.length - 1 - index];
            return _Bubble(
              key: ValueKey(message.clientId),
              text: message.text,
              fromMe: true,
              note: message.error == null ? 'Sending…' : 'Not sent · Tap to fix',
              failed: message.error != null,
              onTap: () => _outgoingTapped(message),
            );
          }
          final at = index - waiting.length;
          if (at == seqs.length) {
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final message = _messages[seqs[at]]!;
          final older = at + 1 < seqs.length ? _messages[seqs[at + 1]] : null;
          final day = DateUtils.dateOnly(message.createdAt);
          return Column(
            key: ValueKey(message.clientId),
            children: [
              if (older == null || DateUtils.dateOnly(older.createdAt) != day)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    chatDay(message.createdAt),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              if (message.isNumber)
                _NumberCard(
                  text: message.fromMe
                      ? 'You shared your WhatsApp number'
                      : '${_chat!.otherName} shared a WhatsApp number',
                  number: message.fromMe ? null : _chat!.otherNumber,
                  onOpen: _openWhatsApp,
                )
              else
                _Bubble(
                  text: message.text,
                  fromMe: message.fromMe,
                  note: DateFormat.jm().format(message.createdAt),
                  onLongPress: () => _copy(message.text),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _bottom(Conversation chat) {
    final name = chat.otherName;
    if (chat.blockedByMe) {
      return _Notice(
        text: 'You have blocked $name.',
        actions: [
          OutlinedButton(
            onPressed: _busy ? null : () => _setBlocked(false),
            child: const Text('Unblock'),
          ),
        ],
      );
    }
    if (chat.needsAnswer) {
      return _Notice(
        text:
            '${chat.about == null
                ? '$name wants to message you about ${chat.tournamentName}.'
                : '$name wants to message you: ${chat.tournamentName}.'} '
            'They cannot see your phone number.',
        actions: [
          OutlinedButton(
            onPressed: _busy ? null : () => _answer(false),
            child: const Text('Reject'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _answer(true),
            child: const Text('Accept'),
          ),
        ],
      );
    }
    if (chat.canSend) return _composer();
    final askAgainAt = chat.askAgainAt;
    final mayAsk =
        askAgainAt != null &&
        (chat.tournamentId != null || chat.about != null) &&
        !askAgainAt.isAfter(DateTime.now());
    final them = chat.about == null ? 'The organiser' : name;
    return _Notice(
      text: switch (chat.status) {
        ConversationStatus.pending =>
          'Your message is with ${chat.about == null ? 'the organiser' : name}. '
              'You can chat as soon as they accept.',
        ConversationStatus.rejected when chat.isOrganiser =>
          'You turned this request down.',
        ConversationStatus.rejected when mayAsk =>
          '$them did not accept your request.',
        ConversationStatus.rejected when askAgainAt != null =>
          '$them did not accept your request. You can ask again on '
              '${DateFormat('d MMM').format(askAgainAt)}.',
        _ => 'You cannot send messages in this chat.',
      },
      actions: [
        if (mayAsk)
          FilledButton(onPressed: _askAgain, child: const Text('Ask again')),
      ],
    );
  }

  Widget _composer() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            minLines: 1,
            maxLines: 5,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Message',
              counterText: '',
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Send',
          onPressed: _send,
          color: AppColors.lime,
          icon: const Icon(Icons.send_rounded),
        ),
      ],
    ),
  );
}

/// "Today", "Yesterday" or the date.
String chatDay(DateTime time) {
  final now = DateTime.now();
  final days = DateUtils.dateOnly(now).difference(DateUtils.dateOnly(time));
  return switch (days.inHours) {
    < 12 => 'Today',
    < 36 => 'Yesterday',
    _ => DateFormat(
      time.year == now.year ? 'd MMM' : 'd MMM yyyy',
    ).format(time),
  };
}

/// A person's picture, or the first letter of their name.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.name,
    required this.url,
    this.radius = 18,
  });

  final String name;
  final String url;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final letter = Text(
      name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
      style: TextStyle(fontSize: radius * 0.8, fontWeight: FontWeight.w800),
    );
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.teal.withValues(alpha: 0.2),
      foregroundImage: url.isEmpty
          ? null
          : ResizeImage(NetworkImage(url), width: (radius * 6).round()),
      onForegroundImageError: url.isEmpty ? null : (_, _) {},
      child: letter,
    );
  }
}

class _OfflineStrip extends StatelessWidget {
  const _OfflineStrip();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: AppColors.iosCardElevated,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
    child: const Text(
      'No connection. Messages are sent when it is back.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12),
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.text,
    required this.fromMe,
    required this.note,
    this.failed = false,
    this.onTap,
    this.onLongPress,
  });

  final String text;
  final bool fromMe;

  /// The time, or how far the message has got.
  final String note;
  final bool failed;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: fromMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(13, 9, 13, 8),
            decoration: BoxDecoration(
              color: fromMe
                  ? AppColors.resultTealContainer
                  : AppColors.iosCardElevated,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(text, style: const TextStyle(fontSize: 14.5, height: 1.35)),
                const SizedBox(height: 3),
                Text(
                  note,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: failed ? AppColors.red : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NumberCard extends StatelessWidget {
  const _NumberCard({required this.text, required this.number, this.onOpen});

  final String text;

  /// Null for the sender, and once it is hidden again.
  final String? number;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 20),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
        ),
        if (number != null)
          TextButton(
            onPressed: onOpen,
            child: Text('$number · Open WhatsApp', textAlign: TextAlign.center),
          ),
      ],
    ),
  );
}

/// What is shown in place of the text field, with what can be done about it.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.actions = const []});

  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.iosHairline)),
    ),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (i, action) in actions.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: action),
              ],
            ],
          ),
        ],
      ],
    ),
  );
}
