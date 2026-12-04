import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../data/social_store.dart';
import '../state/app_state.dart';
import 'search_screen.dart';
import 'skeletons.dart';
import 'staggered.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'widgets.dart';

const _uuid = Uuid();

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final _store = SocialStore();
  List<SocialPost> _posts = [];
  List<SocialPost> _lookingPosts = [];
  List<Team> _teams = [];
  bool _loading = true;
  bool _started = false;
  int _tab = 0;
  LookingTag? _lookingFilter;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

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
      _lookingPosts = all.where((p) => p.kind == PostKind.looking).toList();
      _teams = teams;
      _loading = false;
    });
  }

  Future<void> _compose() async {
    final author = AppScope.of(context).userName;
    final isLooking = _tab == 1;
    final result = await showModalBottomSheet<SocialPost>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ComposeSheet(
        kind: isLooking ? PostKind.looking : PostKind.community,
        author: author,
      ),
    );
    if (result != null) {
      await _store.add(result);
      if (mounted) _load();
    }
  }

  Future<void> _like(SocialPost post) async {
    await _store.like(post.id);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fabColor = _tab == 1 ? scheme.secondary : scheme.primary;
    final fabInk = fabColor.computeLuminance() > 0.55
        ? Colors.black87
        : Colors.white;
    final looking = _lookingFilter == null
        ? _lookingPosts
        : _lookingPosts.where((p) => p.tag == _lookingFilter).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Community'),
        actions: [
          IconButton(onPressed: () {}, icon: const Icon(Icons.search_rounded)),
        ],
      ),
      body: _loading
          ? const CommunitySkeleton()
          : Column(
              children: [
                StaggeredEntrance(
                  index: 0,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: 0,
                          label: Text('Feed'),
                          icon: Icon(Icons.dynamic_feed_rounded, size: 16),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: Text('Looking'),
                          icon: Icon(Icons.person_search_rounded, size: 16),
                        ),
                        ButtonSegment(
                          value: 2,
                          label: Text('Groups'),
                          icon: Icon(Icons.groups_rounded, size: 16),
                        ),
                      ],
                      selected: {_tab},
                      onSelectionChanged: (s) => setState(() => _tab = s.first),
                    ),
                  ),
                ),
                Expanded(
                  child: switch (_tab) {
                    0 => _feedTab(context),
                    1 => _lookingTab(context, looking),
                    _ => _groupsTab(context),
                  },
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _compose,
        backgroundColor: fabColor,
        foregroundColor: fabInk,
        icon: Icon(
          _tab == 1 ? Icons.person_search_rounded : Icons.edit_rounded,
        ),
        label: Text(_tab == 1 ? 'Ask' : 'Post'),
      ),
    );
  }

  Widget _feedTab(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: _posts.isEmpty
          ? const EmptyState(
              icon: Icons.forum_outlined,
              title: 'Quiet out here',
              body: 'Share a result, a milestone or a decent catch. Your first post starts the feed.',
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                16,
                8,
                16,
                AppLayout.navClearance,
              ),
              itemCount: _posts.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) => StaggeredEntrance(
                index: i,
                child: PostCard(
                  post: _posts[i],
                  onLike: () => _like(_posts[i]),
                ),
              ),
            ),
    );
  }

  Widget _lookingTab(BuildContext context, List<SocialPost> looking) {
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _lookingChip('All', null),
              ...LookingTag.values.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: _lookingChip(t.name, t),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        StaggeredEntrance(
          index: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: _FindCricketersCard(
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: looking.isEmpty
                ? const EmptyState(
                    icon: Icons.person_search_outlined,
                    title: 'Nothing posted',
                    body: 'Need a player, an umpire or a ground? Ask your circle.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      AppLayout.navClearance,
                    ),
                    itemCount: looking.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) => StaggeredEntrance(
                      index: i,
                      child: PostCard(
                        post: looking[i],
                        onLike: () => _like(looking[i]),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _lookingChip(String label, LookingTag? tag) {
    return ChoiceChip(
      label: Text(label),
      selected: _lookingFilter == tag,
      onSelected: (_) => setState(() => _lookingFilter = tag),
    );
  }

  Widget _groupsTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, AppLayout.navClearance),
      children: [
        const StaggeredEntrance(
          index: 0,
          child: SectionHeader(title: 'Your cricket circles'),
        ),
        ..._teams.map(
          (t) => StaggeredEntrance(
            index: _teams.indexOf(t) + 1,
            child: Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                leading: TeamBadge(team: t, size: 42),
                title: Text(
                  t.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Team group · ${t.shortName}',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                trailing: OutlinedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TeamDetailScreen(team: t),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
        if (_teams.isEmpty)
          const EmptyState(
            icon: Icons.groups_outlined,
            title: 'No groups yet',
            body: 'Every team you create becomes a group here.',
          ),
      ],
    );
  }
}

class _FindCricketersCard extends StatelessWidget {
  const _FindCricketersCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: scheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.person_search_rounded,
                        size: 19,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: AppColors.teal,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          size: 10,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Find cricketers',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Search players and follow their updates.',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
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
                  child: Text(
                    post.author.isEmpty
                        ? '?'
                        : post.author.substring(0, 1).toUpperCase(),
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
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        _timeAgo,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (post.tag != null)
                  Pill(
                    text: post.tag!.name.toUpperCase(),
                    color: AppColors.teal,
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
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                ),
                TextButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.mode_comment_outlined, size: 16),
                  label: const Text('Reply'),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () {},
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
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 4,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isLooking ? 'Looking for' : 'New post',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          if (isLooking) ...[
            Wrap(
              spacing: 8,
              children: LookingTag.values
                  .map(
                    (t) => ChoiceChip(
                      label: Text(t.name),
                      selected: _tag == t,
                      onSelected: (_) => setState(() => _tag = t),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _title,
            decoration: InputDecoration(
              labelText: isLooking ? 'Headline' : 'Title',
            ),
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
                      kind: widget.kind,
                      author: widget.author,
                      title: _title.text.trim(),
                      body: _body.text.trim(),
                      tag: isLooking ? _tag : null,
                      createdAt: DateTime.now(),
                    ),
                  )
                : null,
            child: Text(isLooking ? 'Post request' : 'Share post'),
          ),
        ],
      ),
    );
  }
}
