import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api.dart';
import '../data/discovery_api.dart';
import '../state/app_state.dart';
import 'blocked_accounts_screen.dart';
import 'connections_screen.dart';
import 'cricket_profile_screen.dart';
import 'discover_screen.dart';
import 'discovery_settings_screen.dart';
import 'groups_screen.dart';
import 'notifications_screen.dart';
import 'player_performance_screen.dart';
import 'stats_screen.dart';
import 'store_screen.dart';
import 'teams_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class ProfileSheet extends StatefulWidget {
  const ProfileSheet({super.key});

  @override
  State<ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<ProfileSheet> {
  String _language = 'English';
  bool _languageLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_languageLoaded) return;
    _languageLoaded = true;
    _loadLanguage();
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _language = prefs.getString('language') ?? 'English');
  }

  Future<void> _saveLanguage(String value) async {
    setState(() => _language = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('language', value);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        return Container(
          height: MediaQuery.sizeOf(context).height * 0.92,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    _header(context, state, scheme),
                    const SizedBox(height: 14),
                    _proBanner(context, state, scheme),
                    const SizedBox(height: 16),
                    _menu(context, state, scheme),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, AppState state, ColorScheme scheme) {
    final email = state.session?.email ?? '';
    final initial = state.userName.isEmpty
        ? '?'
        : state.userName.substring(0, 1).toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 31,
                  backgroundColor: scheme.surfaceContainerHigh,
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                ),
                if (state.isPro)
                  Positioned(
                    right: -5,
                    bottom: -3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.teal,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: scheme.surfaceContainerLowest,
                          width: 2,
                        ),
                      ),
                      child: const Text(
                        'PRO',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    state.phone.isEmpty ? 'Add phone number' : state.phone,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (email.isNotEmpty)
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit profile',
              onPressed: () => _editProfile(context, state),
              icon: Icon(
                Icons.edit_outlined,
                size: 20,
                color: scheme.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => state.userId.isEmpty
                  ? _push(context, const DiscoverScreen())
                  : _push(
                      context,
                      ConnectionsScreen(
                        userId: state.userId,
                        token: state.session?.token,
                      ),
                    ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${state.followers} Followers',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _showQr(context, state),
              child: Container(
                width: 38,
                height: 30,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  Icons.qr_code_2_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _proBanner(BuildContext context, AppState state, ColorScheme scheme) {
    final isPro = state.isPro;
    final expiry = state.proUntil;
    final expiryText = isPro
        ? (expiry == null
              ? 'Active subscription'
              : 'expiring on ${DateFormat('d MMM, yyyy').format(expiry)}')
        : 'Upgrade to unlock streaming, highlights and more';
    final background = isPro ? AppColors.teal : scheme.surfaceContainerHigh;
    final ink = isPro ? Colors.white : scheme.onSurface;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (isPro)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'PRO',
                          style: TextStyle(
                            color: ink,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    if (isPro) const SizedBox(width: 6),
                    Text(
                      isPro ? 'member' : 'Free member',
                      style: TextStyle(
                        color: ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  expiryText,
                  style: TextStyle(
                    color: ink.withValues(alpha: 0.75),
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isPro ? Colors.white : scheme.primary,
              foregroundColor: isPro ? AppColors.teal : scheme.onPrimary,
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () =>
                isPro ? _showPrivileges(context) : _activatePro(context, state),
            child: Text(
              isPro ? 'Privileges' : 'Go PRO',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context, AppState state, ColorScheme scheme) {
    return Column(
      children: [
        _tile(
          context,
          Icons.new_releases_outlined,
          "What's New",
          () => _showWhatsNew(context),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.person_outline_rounded,
          'Your Cricket Profile',
          () => _push(context, const CricketProfileScreen()),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.insights_outlined,
          'My Performance',
          () => _push(context, const PlayerPerformanceScreen()),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.storefront_outlined,
          'CricHeroes Store',
          () => _push(context, const StoreScreen()),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.leaderboard_outlined,
          'Leaderboards',
          () => _push(context, const StatsScreen(title: 'Leaderboards')),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.emoji_events_outlined,
          'CricHeroes Awards',
          () => _push(
            context,
            const _InfoScreen(
              title: 'CricHeroes Awards',
              icon: Icons.emoji_events_outlined,
              intro: 'Awards unlock as you score matches and build your cricket profile.',
              sections: [
                _InfoSection(
                  title: 'Player of the Match',
                  body:
                      'Your best individual performance in a completed match.',
                ),
                _InfoSection(
                  title: 'Most Runs',
                  body: 'Top run-scorer across your scored matches.',
                ),
                _InfoSection(
                  title: 'Most Wickets',
                  body: 'Leading wicket-taker across your scored matches.',
                ),
              ],
            ),
          ),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.hub_outlined,
          'Associations',
          () => _push(
            context,
            const _InfoScreen(
              title: 'Associations',
              icon: Icons.hub_outlined,
              intro: 'District and league associations you create or follow will appear here.',
              sections: [
                _InfoSection(
                  title: 'No associations yet',
                  body: 'Create a tournament or follow a league to keep fixtures, points tables and officials in one place.',
                ),
              ],
            ),
          ),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.groups_outlined,
          'Clubs',
          () => _push(context, const TeamsScreen()),
        ),
        _divider(scheme),
        _tile(
          context,
          Icons.palette_outlined,
          'Appearance',
          () => _showAppearance(context),
        ),
        _divider(scheme),
        _expandable(
          context,
          scheme,
          icon: Icons.support_agent_outlined,
          title: 'Support',
          children: [
            _subTile(
              context,
              Icons.call_outlined,
              'Contact',
              () => _showContact(context),
            ),
            _subTile(
              context,
              Icons.help_outline_rounded,
              'Help / FAQs',
              () => _push(context, const _FaqScreen()),
            ),
          ],
        ),
        _divider(scheme),
        _expandable(
          context,
          scheme,
          icon: Icons.more_horiz_rounded,
          title: 'Others',
          children: [
            _subTile(
              context,
              Icons.share_outlined,
              'Share the app',
              () => _shareApp(context, state),
            ),
            _subTile(
              context,
              Icons.star_border_rounded,
              'Rate us',
              () => _rateApp(context),
            ),
            _subTile(
              context,
              Icons.info_outline_rounded,
              'About Us',
              () => _push(
                context,
                const _InfoScreen(
                  title: 'About Us',
                  icon: Icons.info_outline_rounded,
                  intro: 'ActiScore is a cricket scoring and broadcast app for clubs, scorers and streamers.',
                  sections: [
                    _InfoSection(
                      title: 'Score every ball',
                      body: 'Run the scorecard from your phone with squads, toss, extras, wickets and undo.',
                    ),
                    _InfoSection(
                      title: 'Show the game',
                      body: 'Share a live scorecard and run imported overlays in OBS with a ticker and scoreboard.',
                    ),
                    _InfoSection(
                      title: 'Built for clubs',
                      body: 'Teams, tournaments, leaderboards and match history stay together in one place.',
                    ),
                  ],
                ),
              ),
            ),
            _subTile(
              context,
              Icons.article_outlined,
              'Blog',
              () => _push(
                context,
                const _InfoScreen(
                  title: 'Blog',
                  icon: Icons.article_outlined,
                  intro: 'Guides and stories from the ActiScore community.',
                  sections: [
                    _InfoSection(
                      title: 'How to score your first match',
                      body: 'Set up two teams, add your squads, choose the overs and start scoring ball by ball.',
                    ),
                    _InfoSection(
                      title: 'Running a live stream with OBS',
                      body: 'Open the overlay URL as a browser source at 1920Ã—1080 and keep the ticker fed from the admin panel.',
                    ),
                    _InfoSection(
                      title: 'Building a club page',
                      body: 'Add your club, invite players and keep every fixture and result in one place.',
                    ),
                  ],
                ),
              ),
            ),
            _subTile(
              context,
              Icons.privacy_tip_outlined,
              'Privacy Policy',
              () => _push(
                context,
                const _InfoScreen(
                  title: 'Privacy Policy',
                  icon: Icons.privacy_tip_outlined,
                  intro: 'ActiScore stores the match, team and profile data needed to run scoring and live overlays.',
                  sections: [
                    _InfoSection(
                      title: 'What we store',
                      body: 'Account details, teams, players, matches and ball-by-ball events. Scores you publish may be visible to followers and in overlays.',
                    ),
                    _InfoSection(
                      title: 'What we do not do',
                      body: 'We do not sell personal data. We only use your data to run the scoring and broadcast features you use.',
                    ),
                    _InfoSection(
                      title: 'Data requests',
                      body: 'Contact support@acticossportsandevents.com to request a copy or deletion of your data.',
                    ),
                  ],
                ),
              ),
            ),
            _subTile(
              context,
              Icons.description_outlined,
              'Terms of Service',
              () => _push(
                context,
                const _InfoScreen(
                  title: 'Terms of Service',
                  icon: Icons.description_outlined,
                  intro: 'By using ActiScore you agree to score fairly and keep your account secure.',
                  sections: [
                    _InfoSection(
                      title: 'Using the app',
                      body: 'Scores and posts you publish are your responsibility. Do not enter content that is abusive, misleading or unlawful.',
                    ),
                    _InfoSection(
                      title: 'Match data',
                      body: 'Ball-by-ball data powers the scorecard, app and overlays. Keep a stable connection while scoring live.',
                    ),
                    _InfoSection(
                      title: 'Account',
                      body: 'You are responsible for activity on your account. Contact support if you believe it has been compromised.',
                    ),
                  ],
                ),
              ),
            ),
            _subTile(
              context,
              Icons.receipt_long_outlined,
              'Paid Service Terms',
              () => _push(
                context,
                const _InfoScreen(
                  title: 'Paid Service Terms',
                  icon: Icons.receipt_long_outlined,
                  intro: 'PRO unlocks streaming, highlights and broadcast features.',
                  sections: [
                    _InfoSection(
                      title: 'Subscription',
                      body: 'PRO is billed for the period shown in your profile. It renews unless cancelled before the renewal date.',
                    ),
                    _InfoSection(
                      title: 'Refunds',
                      body: 'Contact support@acticossportsandevents.com for billing questions or a refund request.',
                    ),
                    _InfoSection(
                      title: 'Fair use',
                      body: 'Streaming and overlay features are for matches you own or are authorised to broadcast.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        _divider(scheme),
        _expandable(
          context,
          scheme,
          icon: Icons.settings_outlined,
          title: 'Account Settings',
          children: [
            _subTile(
              context,
              Icons.tune_rounded,
              'Discovery settings',
              () => _push(context, const DiscoverySettingsScreen()),
            ),
            _subTile(
              context,
              Icons.groups_outlined,
              'Cricket communities',
              () => _push(context, const GroupsScreen()),
            ),
            _subTile(
              context,
              Icons.block_rounded,
              'Blocked accounts',
              () => _push(context, const BlockedAccountsScreen()),
            ),
            _subTile(
              context,
              Icons.notifications_active_outlined,
              'Notifications',
              () => _push(context, const NotificationsScreen()),
            ),
            _subTile(
              context,
              Icons.notifications_none_rounded,
              'Notification Settings',
              () => _push(context, const _NotificationSettingsScreen()),
            ),
            _subTile(
              context,
              Icons.language_rounded,
              'Change Language',
              () => _changeLanguage(context),
              subtitle: _language,
            ),
            _subTile(
              context,
              Icons.receipt_outlined,
              'Purchase History',
              () => _push(context, const _PurchaseHistoryScreen()),
            ),
            _subTile(
              context,
              Icons.qr_code_2_rounded,
              'App code',
              () => _showAppCode(context, state),
            ),
            _subTile(
              context,
              Icons.delete_outline_rounded,
              'Delete account',
              () => _deleteAccount(context, state),
              color: AppColors.red,
            ),
            _subTile(
              context,
              Icons.cleaning_services_outlined,
              'Clear data',
              () => _clearData(context, state),
            ),
            _subTile(
              context,
              Icons.logout_rounded,
              'Logout',
              () => _logout(context, state),
              color: AppColors.red,
            ),
          ],
        ),
      ],
    );
  }

  Widget _tile(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: scheme.onSurface),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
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
    );
  }

  Widget _divider(ColorScheme scheme) => Divider(
    height: 1,
    indent: 50,
    color: scheme.outlineVariant.withValues(alpha: 0.3),
  );

  Widget _expandable(
    BuildContext context,
    ColorScheme scheme, {
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      childrenPadding: const EdgeInsets.only(bottom: 6),
      shape: const Border(),
      collapsedShape: const Border(),
      backgroundColor: Colors.transparent,
      collapsedBackgroundColor: Colors.transparent,
      iconColor: scheme.onSurfaceVariant,
      collapsedIconColor: scheme.onSurfaceVariant,
      leading: Icon(icon, size: 20, color: scheme.onSurface),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      children: children,
    );
  }

  Widget _subTile(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback onTap, {
    String? subtitle,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
      contentPadding: const EdgeInsets.only(left: 48, right: 14),
      leading: Icon(icon, size: 18, color: color ?? scheme.onSurfaceVariant),
      title: Text(
        title,
        style: TextStyle(fontSize: 13, color: color ?? scheme.onSurface),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
            ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 16,
        color: scheme.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _editProfile(BuildContext context, AppState state) async {
    final name = TextEditingController(text: state.userName);
    final phone = TextEditingController(text: state.phone);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your Cricket Profile',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Display name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
              ),
              const SizedBox(height: 10),
              Text(
                'Email: ${state.session?.email ?? 'Not set'}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetContext, false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheetContext, true),
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (saved == true) {
      final trimmed = name.text.trim();
      await state.setUserName(trimmed);
      await state.setPhone(phone.text);
      final token = state.session?.token;
      if (token != null && trimmed.isNotEmpty) {
        try {
          await DiscoveryApi().updateCricketProfile(token, {'name': trimmed});
        } catch (_) {
          // The local name is still updated if the server is unavailable.
        }
      }
    }
    name.dispose();
    phone.dispose();
  }

  String _appCode(AppState state) {
    final seed = (state.session?.email ?? state.userName)
        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
        .toUpperCase();
    final base = seed.isEmpty ? 'CRIKAPP' : seed;
    final number = base.codeUnits.fold<int>(0, (sum, unit) => sum + unit) * 97;
    return 'CRK-${base.substring(0, base.length.clamp(0, 5))}-${number.toString().padLeft(6, '0')}';
  }

  Future<void> _showQr(BuildContext context, AppState state) async {
    final code = _appCode(state);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Your ActiScore code',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Share this code so players can find your profile.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            const Icon(Icons.qr_code_2_rounded, size: 120),
            const SizedBox(height: 8),
            SelectableText(
              code,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy code'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAppCode(BuildContext context, AppState state) async {
    final code = _appCode(state);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('App code'),
        content: SelectableText(code),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: code));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showContact(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Contact support'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Email'),
            SizedBox(height: 4),
            SelectableText(
              'support@acticossportsandevents.com',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 12),
            Text(
              'We usually reply within 1â€“2 business days.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(
                const ClipboardData(text: 'support@acticossportsandevents.com'),
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Copy email'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showWhatsNew(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "What's New",
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Fresh in ActiScore',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              const _InfoSection(
                title: 'Imported OBS overlays',
                body: 'Upload a graphics ZIP and run the scoreboard and ticker as transparent OBS browser sources.',
              ),
              const _InfoSection(
                title: 'Live ticker',
                body: 'Ticker lines from the admin panel now drive the Neon Strike ticker in real time.',
              ),
              const _InfoSection(
                title: 'Faster scoring',
                body: 'The Scoring tab supports runs, extras, wickets and undo with instant live updates.',
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showPrivileges(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'PRO privileges',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            const _InfoSection(
              title: 'Live streaming',
              body: 'Go live from the camera with WHIP and share the stream.',
            ),
            const _InfoSection(
              title: 'Broadcast overlays',
              body: 'Run the scoreboard, ticker and imported graphics in OBS.',
            ),
            const _InfoSection(
              title: 'Highlights',
              body: 'Keep your best moments and match history together.',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _activatePro(BuildContext context, AppState state) async {
    await state.setPro(true);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('PRO activated'),
        content: const Text(
          'Streaming, highlights and broadcast overlays are now unlocked for one year.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Great'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAppearance(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Appearance',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'ActiScore uses a dark broadcast theme for scoring and overlays.',
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.dark_mode_rounded),
              title: const Text('Dark theme'),
              subtitle: const Text('Active'),
              trailing: Icon(
                Icons.check_circle_rounded,
                color: Theme.of(sheetContext).colorScheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _shareApp(BuildContext context, AppState state) async {
    final link =
        '$kPublicBaseUrl/invite/${Uri.encodeComponent(state.userName)}';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Share ActiScore'),
        content: SelectableText(link),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Copy link'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _rateApp(BuildContext context) async {
    var stars = 5;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Rate ActiScore'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('How is your experience so far?'),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      onPressed: () => setDialogState(() => stars = i),
                      icon: Icon(
                        i <= stars
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        color: AppColors.amber,
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changeLanguage(BuildContext context) async {
    const options = ['English', 'Hindi', 'Marathi', 'Tamil', 'Telugu'];
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Change Language'),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, option),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: _language == option
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                  ),
                  Text(option),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected != null) await _saveLanguage(selected);
  }

  Future<void> _deleteAccount(BuildContext context, AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'This signs you out and clears local data. Contact support to remove server data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      if (context.mounted) Navigator.of(context).pop();
      await state.clearLocalData();
    }
  }

  Future<void> _clearData(BuildContext context, AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear local data?'),
        content: const Text(
          'This clears saved settings and refreshes matches, teams and players from the server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await state.clearLocalData(keepSession: true);
    await state.repository.refresh();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Data cleared'),
        content: const Text(
          'Local settings were cleared and data was refreshed.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _logout(BuildContext context, AppState state) async {
    Navigator.of(context).pop();
    await state.signOut();
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoScreen extends StatelessWidget {
  const _InfoScreen({
    required this.title,
    required this.icon,
    required this.intro,
    required this.sections,
  });

  final String title;
  final IconData icon;
  final String intro;
  final List<_InfoSection> sections;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: scheme.primary, size: 28),
          ),
          const SizedBox(height: 12),
          Text(
            intro,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          ...sections,
        ],
      ),
    );
  }
}

class _FaqScreen extends StatelessWidget {
  const _FaqScreen();

  @override
  Widget build(BuildContext context) {
    const faqs = [
      (
        'How do I start scoring?',
        'From the home plus menu choose Start a match, select two teams, add squads and set the overs. Then score each ball from the Scoring tab.',
      ),
      (
        'Why is my overlay not updating?',
        'Check that the match id in the overlay URL is the match you are scoring. The scoreboard and ticker refresh over the live connection.',
      ),
      (
        'How do I change the ticker text?',
        'Open the admin panel, go to Tickers, create or edit a line and keep it active. The Neon Strike ticker polls the same feed.',
      ),
      (
        'Can I score without internet?',
        'ActiScore is built around live sync. If the connection drops, keep the scoring screen open and the app will reconnect.',
      ),
      (
        'How do I add a player?',
        'Open Clubs or your team, choose the squad and add a player with their name and role.',
      ),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Help / FAQs')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          for (final faq in faqs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(
                  faq.$1,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      faq.$2,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _NotificationSettingsScreen extends StatefulWidget {
  const _NotificationSettingsScreen();

  @override
  State<_NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<_NotificationSettingsScreen> {
  bool _matchAlerts = true;
  bool _community = true;
  bool _offers = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _matchAlerts = prefs.getBool('notify_match') ?? true;
      _community = prefs.getBool('notify_community') ?? true;
      _offers = prefs.getBool('notify_offers') ?? false;
    });
  }

  Future<void> _save(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notification Settings')),
      body: ListView(
        children: [
          SwitchListTile(
            value: _matchAlerts,
            onChanged: (value) {
              setState(() => _matchAlerts = value);
              _save('notify_match', value);
            },
            title: const Text('Match alerts'),
            subtitle: const Text('Live scores, wickets and results'),
          ),
          SwitchListTile(
            value: _community,
            onChanged: (value) {
              setState(() => _community = value);
              _save('notify_community', value);
            },
            title: const Text('Community activity'),
            subtitle: const Text('Posts, replies and looking-for updates'),
          ),
          SwitchListTile(
            value: _offers,
            onChanged: (value) {
              setState(() => _offers = value);
              _save('notify_offers', value);
            },
            title: const Text('Store offers'),
            subtitle: const Text('PRO deals and cricket store offers'),
          ),
        ],
      ),
    );
  }
}

class _PurchaseHistoryScreen extends StatelessWidget {
  const _PurchaseHistoryScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Purchase History')),
      body: const EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No purchases yet',
        body: 'PRO upgrades and store orders will appear here.',
      ),
    );
  }
}
