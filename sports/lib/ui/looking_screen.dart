import 'package:flutter/material.dart';

import '../data/social_store.dart';
import '../state/app_state.dart';
import 'community_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class LookingScreen extends StatefulWidget {
  const LookingScreen({super.key});

  @override
  State<LookingScreen> createState() => _LookingScreenState();
}

class _LookingScreenState extends State<LookingScreen> {
  final _store = SocialStore();
  List<SocialPost> _posts = [];
  bool _loading = true;
  bool _started = false;
  LookingTag? _filter;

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
    if (!mounted) return;
    setState(() {
      _posts = all.where((p) => p.kind == PostKind.looking).toList();
      _loading = false;
    });
  }

  Future<void> _compose() async {
    final author = AppScope.of(context).userName;
    final result = await showModalBottomSheet<SocialPost>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ComposeSheet(kind: PostKind.looking, author: author),
    );
    if (result != null) {
      await _store.add(result);
      if (mounted) _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filter == null
        ? _posts
        : _posts.where((p) => p.tag == _filter).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Looking For'),
        actions: [
          IconButton(onPressed: () {}, icon: const Icon(Icons.tune_rounded)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      _chip('All', null),
                      ...LookingTag.values.map(
                        (t) => Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: _chip(t.name, t),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: filtered.isEmpty
                      ? const EmptyState(
                          icon: Icons.person_search_outlined,
                          title: 'Nothing posted',
                          body: 'Need a player, an umpire or a ground? Post it and your circle sees it.',
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(
                              16,
                              8,
                              16,
                              AppLayout.navClearance,
                            ),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, i) => PostCard(
                              post: filtered[i],
                              onLike: () async {
                                await _store.like(filtered[i].id);
                                if (mounted) _load();
                              },
                            ),
                          ),
                        ),
                ),
              ],
            ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 96),
        child: FloatingActionButton.extended(
          onPressed: _compose,
          backgroundColor: Theme.of(context).colorScheme.secondary,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Post'),
        ),
      ),
    );
  }

  Widget _chip(String label, LookingTag? tag) {
    final selected = _filter == tag;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = tag),
    );
  }
}
