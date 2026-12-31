import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/community_api.dart';
import '../data/social_store.dart';
import '../state/app_state.dart';
import 'community_forms.dart';
import 'community_list_screen.dart';
import 'community_posts_screen.dart';
import 'community_profile_screen.dart';
import 'discover_screen.dart';
import 'groups_screen.dart';
import 'profile_screen.dart';
import 'round_header_button.dart';
import 'search_screen.dart';
import 'teams_screen.dart';
import 'theme.dart';

/// Everybody a match needs besides the players, and the places to play: a grid
/// of lists, then people, posts and groups.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, this.api = const CommunityApi()});

  final CommunityApi api;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  static const _notNowKey = 'community_suggestion_hidden';

  /// What this person's matches suggest, while they are not listed.
  WorkDone? _suggested;
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The tabs are all built at start-up; ask when this one is first seen.
    if (_asked || !TickerMode.valuesOf(context).enabled) return;
    if (!AppScope.of(context).isLoggedIn) return;
    _asked = true;
    unawaited(_loadSuggestion());
  }

  Future<void> _loadSuggestion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_notNowKey) == true) return;
      final mine = await widget.api.mine();
      if (!mounted) return;
      setState(
        () => _suggested = mine.person == null
            ? mine.suggested.firstOrNull
            : null,
      );
    } catch (_) {
      // Only a hint.
    }
  }

  Future<void> _notNow() async {
    setState(() => _suggested = null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notNowKey, true);
  }

  Future<void> _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Future<void> _openMine({CommunityRole? role}) async {
    if (!mayWrite(context, 'list yourself')) return;
    if (role == null) {
      await _open(const MyListingsScreen());
    } else {
      await _open(PersonForm(first: role));
    }
    if (mounted) unawaited(_loadSuggestion());
  }

  Future<void> _create() async {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        ListTile option(
          IconData icon,
          String title,
          String text,
          VoidCallback action,
        ) => ListTile(
          leading: Icon(icon, color: AppColors.teal),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(text),
          onTap: () => Navigator.pop(sheetContext, action),
        );
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                option(
                  Icons.badge_outlined,
                  'Your listings',
                  'Scorer, umpire, commentator, streamer, academy or box cricket',
                  _openMine,
                ),
                option(
                  Icons.campaign_outlined,
                  'Ask for something',
                  'Players, a team, an umpire, a scorer or a ground',
                  () => _open(
                    const CommunityPostsScreen(
                      kind: PostKind.looking,
                      composeFirst: true,
                    ),
                  ),
                ),
                option(
                  Icons.edit_outlined,
                  'Write a post',
                  'A result, a milestone or news',
                  () => _open(const CommunityPostsScreen(composeFirst: true)),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
    if (mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _header(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppLayout.pageMargin,
                16,
                AppLayout.pageMargin,
                AppLayout.navClearance,
              ),
              children: [
                for (var i = 0; i < CommunityCategory.values.length; i += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          for (final category
                              in CommunityCategory.values.skip(i).take(2))
                            Expanded(
                              child: _Tile(
                                category: category,
                                onTap: () => _open(
                                  CommunityListScreen(
                                    category: category,
                                    api: widget.api,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (_suggested case final work?) ...[
                  _SuggestionCard(
                    work: work,
                    onList: () => _openMine(role: work.role),
                    onNotNow: _notNow,
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 4),
                _more(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final state = AppScope.of(context);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 8,
                children: [
                  if (ModalRoute.canPopOf(context) ?? false)
                    RoundHeaderButton(
                      icon: Icons.arrow_back_rounded,
                      label: 'Back',
                      background: AppColors.iosCardElevated,
                      onTap: () => Navigator.of(context).maybePop(),
                    )
                  else
                    ProfileHeaderButton(
                      name: state.userName,
                      url: state.avatarUrl,
                      onTap: () => _open(const ProfileScreen()),
                    ),
                  const Spacer(),
                  RoundHeaderButton(
                    icon: Icons.search_rounded,
                    label: 'Search',
                    background: AppColors.iosCardElevated,
                    onTap: () => _open(const SearchScreen()),
                  ),
                  if (state.isLoggedIn)
                    MessagesHeaderButton(
                      background: AppColors.iosCardElevated,
                    ),
                  RoundHeaderButton(
                    icon: Icons.add_rounded,
                    label: 'Add',
                    background: AppColors.neon,
                    foreground: AppColors.onNeon,
                    outlined: false,
                    onTap: _create,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Community',
                style: AppText.displayLgMobile,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _more() {
    final rows = [
      (
        Icons.person_search_rounded,
        'Find cricketers',
        'From your contacts, or by name',
        const DiscoverScreen(startWithContacts: true),
      ),
      (
        Icons.campaign_rounded,
        'Looking for',
        'Players, teams, umpires and grounds people need',
        const CommunityPostsScreen(kind: PostKind.looking),
      ),
      (
        Icons.dynamic_feed_rounded,
        'Feed',
        'Results, milestones and news',
        const CommunityPostsScreen(),
      ),
      (
        Icons.forum_rounded,
        'Groups',
        'Cricket communities to join',
        const GroupsScreen(),
      ),
      (
        Icons.shield_rounded,
        'Your teams',
        'Squads, matches and invites',
        const TeamsScreen(),
      ),
    ];
    return Material(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, (icon, title, text, page)) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 68),
            ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
              leading: CircleAvatar(
                radius: 19,
                backgroundColor: AppColors.iosCardElevated,
                child: Icon(icon, size: 20, color: AppColors.textPrimary),
              ),
              title: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(text, style: const TextStyle(fontSize: 12.5)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _open(page),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.category, required this.onTap});

  final CommunityCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.iosCard,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: AppColors.iosHairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 96),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(category.icon, size: 30, color: AppColors.limeVolt),
              const SizedBox(height: 10),
              Text(
                category.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Somebody who has scored or umpired in the app is asked to list themselves.
/// Nothing is public before they do.
class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.work,
    required this.onList,
    required this.onNotNow,
  });

  final WorkDone work;
  final VoidCallback onList;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final (:role, :matches) = work;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: AppColors.tealSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'You have ${role.did} $matches ${matches == 1 ? 'match' : 'matches'}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'List yourself as ${role.oneOf}, so that teams near you can ask you.',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: TextButton(
                  onPressed: onNotNow,
                  child: const Text('Not now'),
                ),
              ),
              Flexible(
                child: TextButton(
                  onPressed: onList,
                  child: const Text('List me'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
