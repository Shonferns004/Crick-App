import 'dart:async';

import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../data/looking_api.dart';
import '../state/app_state.dart';
import 'community_filter_sheet.dart';
import 'community_profile_screen.dart';
import 'community_request.dart';
import 'contact_players_screen.dart' show isTestNumber, openOutside;
import 'flow_widgets.dart';
import 'gliding_row.dart';
import 'looking_card.dart';
import 'looking_form.dart';
import 'looking_sheet.dart';
import 'round_header_button.dart';
import 'start_match_shared.dart';
import 'theme.dart';
import 'widgets.dart';

/// Who and what people need: a match, a player, a ground, an umpire. Anybody
/// signed in can answer with a message, or on WhatsApp when the author likes
/// that better.
class LookingScreen extends StatefulWidget {
  const LookingScreen({
    super.key,
    this.askFirst = false,
    this.api = const LookingApi(),
    this.openLink = openOutside,
  });

  /// Opens the form for a new post at once.
  final bool askFirst;
  final LookingApi api;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<LookingScreen> createState() => _LookingScreenState();
}

class _LookingScreenState extends State<LookingScreen> {
  final _chipsScroll = ScrollController();
  final _scroll = ScrollController();

  /// The big title is gone, the bar shows the small one.
  final _titleGone = ValueNotifier(false);
  LookingKind? _kind;
  List<String> _cities = const [];

  List<LookingPost> _posts = [];
  int? _next;
  bool _canAnswer = true;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  /// A chat or WhatsApp is being opened.
  bool _opening = false;

  /// Counts the lists, so that a late answer of an old one is dropped.
  int _round = 0;

  String get _me => AppScope.of(context).userId;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _titleGone.value = _scroll.offset > 34);
    unawaited(_load());
    if (widget.askFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ask();
      });
    }
  }

  @override
  void dispose() {
    _chipsScroll.dispose();
    _scroll.dispose();
    _titleGone.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    final round = ++_round;
    setState(() {
      _loading = !quiet;
      _error = null;
    });
    try {
      final page = await widget.api.posts(kind: _kind, cities: _cities);
      if (!mounted || round != _round) return;
      setState(() {
        _posts = page.items;
        _next = page.next;
        _canAnswer = page.canAnswer;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || round != _round) return;
      setState(() {
        _posts = [];
        _next = null;
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final next = _next;
    if (next == null || _loadingMore || _loading) return;
    _loadingMore = true;
    final round = _round;
    try {
      final page = await widget.api.posts(
        kind: _kind,
        cities: _cities,
        offset: next,
      );
      if (!mounted || round != _round) return;
      final known = {for (final post in _posts) post.id};
      setState(() {
        _posts = [
          ..._posts,
          for (final post in page.items)
            if (!known.contains(post.id)) post,
        ];
        _next = page.next;
      });
    } catch (_) {
      // Scrolling again tries again.
    } finally {
      _loadingMore = false;
    }
  }

  void _pick(LookingKind? kind) {
    _kind = kind;
    _toTop();
    if (_chipsScroll.hasClients) {
      unawaited(
        _chipsScroll.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    _load();
  }

  /// Another list starts at its first post.
  void _toTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    unawaited(
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Future<void> _pickCities() async {
    final cities = await pickCommunityCities(
      context,
      title: 'Filter posts',
      chosen: _cities,
    );
    if (cities == null || !mounted) return;
    _cities = cities;
    _toTop();
    await _load();
  }

  Future<void> _ask() async {
    if (!mayWrite(context, 'post what you look for')) return;
    final kind = await pickLookingKind(context);
    if (kind == null || !mounted) return;
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => LookingForm(kind: kind, api: widget.api)),
    );
    if (posted != true || !mounted) return;
    flowToast(context, 'Your post is online');
    // The new post is on top of the whole list.
    _kind = null;
    _cities = const [];
    await _load();
  }

  Future<void> _open(LookingPost post) async {
    final action = await showLookingSheet(
      context,
      post,
      mine: post.authorId == _me && _me.isNotEmpty,
      openLink: widget.openLink,
    );
    if (!mounted) return;
    switch (action) {
      case LookingAction.answer:
        await _answer(post);
      case LookingAction.delete:
        await _delete(post);
      case null:
    }
  }

  Future<void> _delete(LookingPost post) async {
    final sure = await flowAsk(
      context,
      title: 'Delete this post?',
      text: 'Nobody can answer it any more.',
      no: 'Cancel',
      yes: 'Delete',
    );
    if (!sure || !mounted) return;
    try {
      await widget.api.delete(post.id);
      if (!mounted) return;
      setState(() => _posts = [..._posts]..removeWhere((p) => p.id == post.id));
    } catch (error) {
      if (mounted) {
        flowWarn(context, friendlyError(error, 'Could not delete the post.'));
      }
    }
  }

  /// A message in the app, or WhatsApp when the author chose that.
  Future<void> _answer(LookingPost post) async {
    if (_opening || !mayWrite(context, 'answer')) return;
    if (!_canAnswer) {
      flowWarn(
        context,
        'Answers open with the next update of the ActiScore server.',
      );
      return;
    }
    _opening = true;
    try {
      if (post.byWhatsApp) {
        await _contact(post);
      } else {
        await openChatOrAsk(
          context,
          () async => (await widget.api.post(post.id)).chatId,
          () async => await _agreed()
              ? (mounted ? await askAuthor(context, post, api: widget.api) : null)
              : null,
        );
      }
    } finally {
      _opening = false;
    }
  }

  Future<bool> _agreed() => flowAsk(
    context,
    title: 'Important notice',
    text:
        'Check the details before you pay anything. ActiScore is not '
        'responsible for payments between people.',
    no: 'Cancel',
    yes: 'I agree',
  );

  Future<void> _contact(LookingPost post) async {
    if (!await _agreed() || !mounted) return;
    try {
      final phone = await widget.api.phone(post.id);
      if (isTestNumber(phone)) {
        if (mounted) flowWarn(context, 'This is a test number.');
        return;
      }
      // Spaces as %20: a "+" would show up in the message on some phones.
      final opened = await widget.openLink(
        Uri.parse(
          'https://wa.me/${phone.replaceAll(RegExp('[^0-9]'), '')}'
          '?text=${Uri.encodeComponent(lookingHello(post))}',
        ),
      );
      if (!opened && mounted) flowWarn(context, 'WhatsApp could not open.');
    } catch (error) {
      if (mounted) {
        flowWarn(context, friendlyError(error, 'WhatsApp could not open.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      backgroundColor: flowBg,
      appBar: FlowAppBar(
        title: 'Looking for',
        titleShown: _titleGone,
        actions: [
          if (AppScope.of(context).isLoggedIn)
            Center(child: MessagesHeaderButton(background: flowSurfaceHigh)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        tooltip: 'New post',
        shape: const StadiumBorder(),
        backgroundColor: AppColors.neon,
        foregroundColor: AppColors.onNeon,
        onPressed: _ask,
        icon: const Icon(Icons.add_rounded, size: 22),
        label: const Text('Post'),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.vertical &&
              notification.metrics.extentAfter < 500) {
            _loadMore();
          }
          return false;
        },
        child: RefreshIndicator(
          onRefresh: () => _load(quiet: true),
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _bigTitle()),
              PinnedHeaderSliver(
                child: ColoredBox(color: flowBg, child: _chips()),
              ),
              _body(),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _bigTitle() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
    child: Text(
      'Looking for',
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: TextStyle(
        fontSize: 27,
        height: 1.2,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: flowText,
      ),
    ),
  );

  Widget _chips() {
    final chosen = _cities.length + (_kind == null ? 0 : 1);
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        controller: _chipsScroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: GlidingRow(
          children: [
            _Chip(
              key: const ValueKey('filters'),
              icon: Icons.filter_alt_outlined,
              label: chosen == 0 ? 'Filters' : 'Filters ($chosen)',
              end: Icons.expand_more_rounded,
              on: chosen > 0,
              onTap: _pickCities,
            ),
            for (final city in _cities)
              _Chip(
                key: ValueKey('city-$city'),
                label: city,
                end: Icons.close_rounded,
                hint: 'Remove $city',
                on: true,
                onTap: () {
                  _cities = [
                    for (final other in _cities)
                      if (other != city) other,
                  ];
                  _load();
                },
              ),
            for (final kind in [
              ?_kind,
              for (final other in LookingKind.values)
                if (other != _kind) other,
            ])
              _Chip(
                key: ValueKey(kind),
                label: kind.label,
                end: kind == _kind ? Icons.close_rounded : null,
                on: kind == _kind,
                onTap: () => _pick(kind == _kind ? null : kind),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading && _posts.isEmpty) {
      return const SliverPadding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
        sliver: SliverToBoxAdapter(child: FlowWaitingCards(count: 6)),
      );
    }
    return SliverAnimatedOpacity(
      // The old list fades out while another one is on its way.
      opacity: _loading ? 0.1 : 1,
      duration: const Duration(milliseconds: 180),
      sliver: SliverIgnorePointer(
        ignoring: _loading,
        sliver: _posts.isEmpty ? _nothing() : _list(),
      ),
    );
  }

  Widget _list() => SliverPadding(
    // The last card stays clear of the button.
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
    sliver: SliverList.separated(
      itemCount: _posts.length + (_next == null ? 0 : 1),
      separatorBuilder: (_, _) => const SizedBox(height: 11),
      itemBuilder: (context, i) {
        if (i == _posts.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final post = _posts[i];
        return LookingCard(
          key: ValueKey(post.id),
          post: post,
          mine: post.authorId == _me && _me.isNotEmpty,
          onTap: () => _open(post),
          // Posts from before accounts have nobody to write to.
          onAnswer: post.authorId.isEmpty && _canAnswer
              ? null
              : () => _answer(post),
        );
      },
    ),
  );

  Widget _nothing() {
    final filtered = _kind != null || _cities.isNotEmpty;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 96),
      sliver: SliverToBoxAdapter(
        child: switch (_error) {
          final error? => EmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load the posts',
            body: friendlyError(error, 'Please try again.'),
            action: FilledButton(onPressed: _load, child: const Text('Retry')),
          ),
          null => EmptyState(
            icon: Icons.person_search_outlined,
            title: filtered ? 'Nothing found' : 'No posts yet',
            body: filtered
                ? 'Nobody looks for this at the moment. Be the first.'
                : 'Need a player, an umpire or a ground? Tell everybody.',
            action: FilledButton(
              onPressed: _ask,
              child: const Text('Post what you need'),
            ),
          ),
        },
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.end,
    this.hint,
    this.on = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? end;

  /// What a screen reader says instead of [label].
  final String? hint;
  final bool on;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: hint,
    excludeSemantics: hint != null,
    onTap: hint == null ? null : onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        // A chip is easier to hit than it looks.
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            // Solid, so that chips can glide over each other.
            color: on
                ? Color.alphaBlend(AppColors.neonSoft, flowBg)
                : flowSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? flowTeal : flowLine),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: flowText),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: flowText,
                ),
              ),
              if (end != null) ...[
                const SizedBox(width: 6),
                Icon(end, size: 16, color: flowText),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
