import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/friendly_error.dart';
import '../data/message_api.dart';
import '../state/unread.dart';
import 'chat_screen.dart';
import 'person_avatar.dart';
import 'poll_while_visible.dart';
import 'theme.dart';
import 'widgets.dart';

/// All chats, and the requests that wait for this organiser's answer.
class MessagesScreen extends StatelessWidget {
  const MessagesScreen({
    super.key,
    this.startWithRequests = false,
    this.api = const MessageApi(),
  });

  final bool startWithRequests;
  final MessageApi api;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: startWithRequests ? 1 : 0,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Messages'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(kTextTabBarHeight),
          child: ValueListenableBuilder(
            valueListenable: unread,
            builder: (context, count, _) => TabBar(
              tabs: [
                WholeTab(
                  count.messages > 0 ? 'Chats (${count.messages})' : 'Chats',
                ),
                WholeTab(
                  count.requests > 0
                      ? 'Requests (${count.requests})'
                      : 'Requests',
                ),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        children: [
          _ConversationList(api: api, requests: false),
          _ConversationList(api: api, requests: true),
        ],
      ),
    ),
  );
}

class _ConversationList extends StatefulWidget {
  const _ConversationList({required this.api, required this.requests});

  final MessageApi api;
  final bool requests;

  @override
  State<_ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends State<_ConversationList>
    with AutomaticKeepAliveClientMixin, PollWhileVisible {
  List<Conversation> _items = [];
  String? _next;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  Duration get pollEvery => const Duration(seconds: 20);

  @override
  Future<void> poll() async {
    try {
      final page = await widget.api.list(requests: widget.requests);
      if (!mounted) return;
      setState(() {
        final fresh = {for (final chat in page.items) chat.id};
        // Pages that were scrolled in stay below the newest one.
        final older = _items.length > page.items.length && page.items.isNotEmpty
            ? [
                for (final chat in _items)
                  if (!fresh.contains(chat.id) &&
                      chat.lastMessageAt.isBefore(page.items.last.lastMessageAt))
                    chat,
              ]
            : <Conversation>[];
        _items = [...page.items, ...older];
        if (older.isEmpty) _next = page.nextCursor;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_items.isEmpty) {
          _error = friendlyError(error, 'Could not load your messages.');
        }
      });
    }
    if (!widget.requests) await refreshUnread();
  }

  Future<void> _loadMore() async {
    final cursor = _next;
    if (cursor == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final page = await widget.api.list(
        requests: widget.requests,
        cursor: cursor,
      );
      if (!mounted) return;
      final known = {for (final chat in _items) chat.id};
      setState(() {
        _items = [
          ..._items,
          for (final chat in page.items)
            if (!known.contains(chat.id)) chat,
        ];
        _next = page.nextCursor;
      });
    } catch (_) {
      // Scrolling again tries again.
    } finally {
      _loadingMore = false;
    }
  }

  // The list is fetched again when it is back on top.
  Future<void> _open(Conversation chat) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ChatScreen(
        conversationId: chat.id,
        initial: chat,
        api: widget.api,
      ),
    ),
  );

  Widget _only(Widget child) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 48, 16, 28),
    children: [child],
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: pollNow,
      child: _error != null
          ? _only(
              EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Could not load your messages',
                body: _error!,
                action: FilledButton(
                  onPressed: pollNow,
                  child: const Text('Retry'),
                ),
              ),
            )
          : _items.isEmpty
          ? _only(
              widget.requests
                  ? const EmptyState(
                      icon: Icons.mark_chat_unread_outlined,
                      title: 'No requests',
                      body:
                          'When somebody writes to you about your tournament or your Community listing, you can accept or reject it here.',
                    )
                  : const EmptyState(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: 'No chats yet',
                      body:
                          'Message the organiser on a tournament page, or find a scorer or umpire in Community.',
                    ),
            )
          : NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.metrics.extentAfter < 400) _loadMore();
                return false;
              },
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: _items.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 72),
                itemBuilder: (context, index) => _row(_items[index]),
              ),
            ),
    );
  }

  Widget _row(Conversation chat) {
    final isNew = chat.unread > 0 || chat.needsAnswer;
    final today = DateUtils.isSameDay(chat.lastMessageAt, DateTime.now());
    final last = switch (chat) {
      Conversation(blockedByMe: true) => 'Blocked',
      Conversation(isOrganiser: false, status: ConversationStatus.pending) =>
        chat.about == null
            ? 'Waiting for the organiser to accept'
            : 'Waiting for them to accept',
      Conversation(isOrganiser: false, status: ConversationStatus.rejected) =>
        'Not accepted',
      Conversation(lastFromMe: true) => 'You: ${chat.lastMessage}',
      _ => chat.lastMessage,
    };
    return ListTile(
      onTap: () => _open(chat),
      leading: PersonAvatar(
        name: chat.otherName,
        url: chat.otherAvatar,
        radius: 22,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              chat.otherName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: isNew ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            today
                ? DateFormat.jm().format(chat.lastMessageAt)
                : chatDay(chat.lastMessageAt),
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ],
      ),
      subtitle: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (chat.tournamentName.isNotEmpty)
                  Text(
                    chat.tournamentName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                Text(
                  last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: isNew ? AppColors.textPrimary : null,
                  ),
                ),
              ],
            ),
          ),
          if (chat.unread > 0) ...[
            const SizedBox(width: 8),
            CountBadge(chat.unread),
          ],
        ],
      ),
    );
  }
}

/// How many are new, like the number on an app icon.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 20),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.neon,
      borderRadius: BorderRadius.circular(AppRadii.full),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: AppColors.onNeon,
      ),
    ),
  );
}
