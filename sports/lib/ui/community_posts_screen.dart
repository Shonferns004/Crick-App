import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/friendly_error.dart';
import '../data/social_store.dart';
import '../data/v1_api.dart';
import '../state/app_state.dart';
import 'dispose_on_close.dart';
import 'share_sheet.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'theme.dart';
import 'widgets.dart';

const _uuid = Uuid();

/// What people wrote: results, milestones and news.
class CommunityPostsScreen extends StatefulWidget {
  const CommunityPostsScreen({super.key, this.composeFirst = false});

  /// Opens the form at once.
  final bool composeFirst;

  @override
  State<CommunityPostsScreen> createState() => _CommunityPostsScreenState();
}

class _CommunityPostsScreenState extends State<CommunityPostsScreen> {
  final _store = SocialStore();
  List<SocialPost> _posts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.composeFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _compose();
      });
    }
  }

  Future<void> _load() async {
    final posts = await _store.posts(kind: PostKind.community.name);
    if (!mounted) return;
    setState(() {
      _posts = posts
          .where((post) => post.kind == PostKind.community)
          .toList();
      _loading = false;
    });
  }

  Future<void> _compose() async {
    final post = await showModalBottomSheet<SocialPost>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        top: false,
        child: ComposeSheet(author: AppScope.of(context).userName),
      ),
    );
    if (post == null) return;
    try {
      await _store.add(post);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyError(error, 'Could not post. Try again.')),
        ),
      );
      return;
    }
    if (mounted) await _load();
  }

  Future<void> _like(SocialPost post) async {
    await _store.like(post.id);
    if (mounted) await _load();
  }

  Future<void> _reply(SocialPost post) async {
    final text = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DisposeOnClose(
        notifiers: [text],
        child: _RepliesSheet(post: post, text: text),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Feed')),
    floatingActionButton: FloatingActionButton.extended(
      heroTag: null,
      onPressed: _compose,
      icon: const Icon(Icons.edit_rounded),
      label: const Text('Post'),
    ),
    body: _loading
        ? const CommunitySkeleton()
        : RefreshIndicator(
            onRefresh: _load,
            child: _posts.isEmpty ? _empty() : _list(_posts),
          ),
  );

  Widget _empty() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 40, 16, 96),
    children: const [
      EmptyState(
        icon: Icons.forum_outlined,
        title: 'Quiet out here',
        body: 'Share a result, a milestone or a decent catch.',
      ),
    ],
  );

  Widget _list(List<SocialPost> posts) => ListView.separated(
    physics: const AlwaysScrollableScrollPhysics(),
    // The last card can be scrolled above the button.
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
    itemCount: posts.length,
    separatorBuilder: (_, _) => const SizedBox(height: 10),
    itemBuilder: (context, i) => StaggeredEntrance(
      index: i,
      child: PostCard(
        post: posts[i],
        onLike: () => _like(posts[i]),
        onReply: () => _reply(posts[i]),
      ),
    ),
  );
}

class PostCard extends StatelessWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.onLike,
    required this.onReply,
  });

  final SocialPost post;
  final VoidCallback onLike;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextButton.styleFrom(
      foregroundColor: scheme.onSurfaceVariant,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: scheme.primaryContainer,
                  child: Text(
                    post.author.isEmpty
                        ? '?'
                        : post.author.characters.first.toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        _ago(post.createdAt),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              post.title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              post.body,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: scheme.onSurface.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                TextButton.icon(
                  onPressed: onLike,
                  icon: const Icon(Icons.favorite_border_rounded, size: 16),
                  label: Text('${post.likes}'),
                  style: muted,
                ),
                TextButton.icon(
                  onPressed: onReply,
                  icon: const Icon(Icons.mode_comment_outlined, size: 16),
                  label: Text(
                    post.commentCount > 0 ? '${post.commentCount}' : 'Reply',
                  ),
                  style: muted,
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Share',
                  onPressed: () =>
                      shareWithPhone('${post.title}\n${post.body}'),
                  icon: const Icon(Icons.share_outlined, size: 18),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _ago(DateTime? at) {
  final past = DateTime.now().difference(at ?? DateTime.now());
  if (past.inMinutes < 60) return '${past.inMinutes.clamp(1, 59)}m';
  if (past.inHours < 24) return '${past.inHours}h';
  return '${past.inDays}d';
}

/// The answers to a post, and a field for one more.
class _RepliesSheet extends StatefulWidget {
  const _RepliesSheet({required this.post, required this.text});

  final SocialPost post;
  final TextEditingController text;

  @override
  State<_RepliesSheet> createState() => _RepliesSheetState();
}

class _RepliesSheetState extends State<_RepliesSheet> {
  final _api = V1Api();
  List<Map<String, dynamic>>? _replies;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final replies = await _api.fetchComments(widget.post.id);
      if (mounted) setState(() => _replies = replies);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _replies ??= const [];
        _error = friendlyError(error, 'Could not load the replies.');
      });
    }
  }

  Future<void> _send() async {
    final text = widget.text.text.trim();
    if (text.isEmpty || _sending) return;
    final token = AppScope.of(context).session?.token ?? '';
    if (token.isEmpty) {
      setState(() => _error = 'Log in to reply.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await _api.addComment(
        accessToken: token,
        postId: widget.post.id,
        body: text,
      );
      widget.text.clear();
      await _load();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = friendlyError(error, 'Could not send. Try again.'),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final replies = _replies;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          8,
          8 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.post.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.titleMd,
            ),
            const SizedBox(height: 10),
            Flexible(
              child: replies == null
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        if (replies.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'No replies yet.',
                              style: TextStyle(fontSize: 13, color: muted),
                            ),
                          ),
                        for (final reply in replies)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${reply['authorName'] ?? ''}'.isEmpty
                                      ? 'Player'
                                      : '${reply['authorName']}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${reply['body'] ?? ''}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: widget.text,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Write a reply',
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Send',
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ComposeSheet extends StatefulWidget {
  const ComposeSheet({super.key, required this.author});

  final String author;

  @override
  State<ComposeSheet> createState() => ComposeSheetState();
}

class ComposeSheetState extends State<ComposeSheet> {
  final _title = TextEditingController();
  final _body = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _title.text.trim().isNotEmpty && _body.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'New post',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Title'),
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _body,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'Details',
                alignLabelWithHint: true,
              ),
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: valid
                  ? () => Navigator.of(context).pop(
                      SocialPost(
                        id: _uuid.v4(),
                        kind: PostKind.community,
                        author: widget.author,
                        title: _title.text.trim(),
                        body: _body.text.trim(),
                        createdAt: DateTime.now(),
                      ),
                    )
                  : null,
              child: const Text('Share post'),
            ),
          ],
        ),
      ),
    );
  }
}
