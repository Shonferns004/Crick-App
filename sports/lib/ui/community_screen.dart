import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../data/social_store.dart';
import '../state/app_state.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'widgets.dart';

const _uuid = Uuid();

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final _store = SocialStore();
  List<SocialPost> _posts = [];
  List<Team> _teams = [];
  bool _loading = true;
  bool _started = false;
  int _tab = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final all = await _store.posts();
    final teams = await AppScope.of(context).repository.getTeams();
    if (!mounted) return;
    setState(() {
      _posts = all.where((p) => p.kind == PostKind.community).toList();
      _teams = teams;
      _loading = false;
    });
  }

  Future<void> _compose() async {
    final author = AppScope.of(context).userName;
    final result = await showModalBottomSheet<SocialPost>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ComposeSheet(kind: PostKind.community, author: author),
    );
    if (result != null) {
      await _store.add(result);
      if (mounted) _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Community'),
        actions: [
          IconButton(onPressed: () {}, icon: const Icon(Icons.search_rounded)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Feed'), icon: Icon(Icons.dynamic_feed_rounded, size: 16)),
                      ButtonSegment(value: 1, label: Text('Groups'), icon: Icon(Icons.groups_rounded, size: 16)),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (s) => setState(() => _tab = s.first),
                  ),
                ),
                Expanded(
                  child: _tab == 0
                      ? RefreshIndicator(
                          onRefresh: _load,
                          child: _posts.isEmpty
                              ? const EmptyState(
                                  icon: Icons.forum_outlined,
                                  title: 'Quiet out here',
                                  body: 'Share a result, a milestone or a decent catch. Your first post starts the feed.',
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                                  itemCount: _posts.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                                  itemBuilder: (context, i) => PostCard(
                                    post: _posts[i],
                                    onLike: () async {
                                      await _store.like(_posts[i].id);
                                      if (mounted) _load();
                                    },
                                  ),
                                ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            const SectionHeader(title: 'Your cricket circles'),
                            ..._teams.map((t) => Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    leading: TeamBadge(team: t, size: 42),
                                    title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                    subtitle: Text('Team group · ${t.shortName}',
                                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                                    trailing: OutlinedButton(
                                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                                          builder: (_) => TeamDetailScreen(team: t))),
                                      child: const Text('Open'),
                                    ),
                                  ),
                                )),
                            if (_teams.isEmpty)
                              const EmptyState(
                                icon: Icons.groups_outlined,
                                title: 'No groups yet',
                                body: 'Every team you create becomes a group here.',
                              ),
                          ],
                        ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _compose,
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.edit_rounded),
        label: const Text('Post'),
      ),
    );
  }
}

class PostCard extends StatelessWidget {
  const PostCard({required this.post, required this.onLike});

  final SocialPost post;
  final VoidCallback onLike;

  String get _timeAgo {
    final d = DateTime.now().difference(post.createdAt ?? DateTime.now());
    if (d.inMinutes < 60) return '${d.inMinutes.clamp(1, 59)}m';
    if (d.inHours < 24) return '${d.inHours}h';
    return '${d.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                  child: Text(post.author.isEmpty ? '?' : post.author.substring(0, 1).toUpperCase(),
                      style: TextStyle(fontWeight: FontWeight.w800, color: scheme.primary, fontSize: 13)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(post.author, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      Text(_timeAgo, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (post.tag != null) Pill(text: post.tag!.name.toUpperCase(), color: AppColors.teal),
              ],
            ),
            const SizedBox(height: 10),
            Text(post.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
            const SizedBox(height: 4),
            Text(post.body, style: TextStyle(fontSize: 13, height: 1.4, color: scheme.onSurface.withValues(alpha: 0.85))),
            const SizedBox(height: 6),
            Row(
              children: [
                TextButton.icon(
                  onPressed: onLike,
                  icon: const Icon(Icons.favorite_border_rounded, size: 16),
                  label: Text('${post.likes}'),
                  style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
                ),
                TextButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.mode_comment_outlined, size: 16),
                  label: const Text('Reply'),
                  style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
                ),
                const Spacer(),
                IconButton(onPressed: () {}, icon: const Icon(Icons.share_outlined, size: 18)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ComposeSheet extends StatefulWidget {
  const ComposeSheet({required this.kind, required this.author});

  final PostKind kind;
  final String author;

  @override
  State<ComposeSheet> createState() => ComposeSheetState();
}

class ComposeSheetState extends State<ComposeSheet> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  LookingTag _tag = LookingTag.players;

  @override
  Widget build(BuildContext context) {
    final isLooking = widget.kind == PostKind.looking;
    final valid = _title.text.trim().isNotEmpty && _body.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 4, bottom: MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isLooking ? 'Looking for' : 'New post',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          if (isLooking) ...[
            Wrap(
              spacing: 8,
              children: LookingTag.values
                  .map((t) => ChoiceChip(
                        label: Text(t.name),
                        selected: _tag == t,
                        onSelected: (_) => setState(() => _tag = t),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _title,
            decoration: InputDecoration(labelText: isLooking ? 'Headline' : 'Title'),
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _body,
            maxLines: 4,
            decoration: InputDecoration(labelText: 'Details', alignLabelWithHint: true),
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: valid
                ? () => Navigator.of(context).pop(SocialPost(
                      id: _uuid.v4(),
                      kind: widget.kind,
                      author: widget.author,
                      title: _title.text.trim(),
                      body: _body.text.trim(),
                      tag: isLooking ? _tag : null,
                      createdAt: DateTime.now(),
                    ))
                : null,
            child: Text(isLooking ? 'Post request' : 'Share post'),
          ),
        ],
      ),
    );
  }
}
