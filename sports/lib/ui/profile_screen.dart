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

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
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
        return Scaffold(
          backgroundColor: AppColors.iosBg,
          body: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  children: [
                    _pageHeader(context, state),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        children: [
                          _identityCard(context, state),
                          const SizedBox(height: 16),
                          _proBanner(context, state),
                          const SizedBox(height: 16),
                          _bentoGrid(context),
                          const SizedBox(height: 16),
                          _menu(context, state),
                          const SizedBox(height: 24),
                          Center(
                            child: Container(
                              width: 128,
                              height: 4,
                              decoration: BoxDecoration(
                                color: AppColors.textPrimary.withValues(
                                  alpha: 0.8,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppRadii.full,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _pageHeader(BuildContext context, AppState state) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: Color(0x6638383A))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => Navigator.of(context).maybePop(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.chevron_left_rounded,
                        size: 24,
                        color: AppColors.limeVolt,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Home',
                        style: AppText.labelLg.copyWith(
                          color: AppColors.limeVolt,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              _circleIconButton(
                icon: Icons.qr_code_2_rounded,
                tooltip: 'Show player QR code',
                onTap: () => _showQr(context, state),
              ),
              const SizedBox(width: 8),
              _circleIconButton(
                icon: Icons.edit_outlined,
                tooltip: 'Edit profile',
                onTap: () => _editProfile(context, state),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Profile',
            style: AppText.displayLgMobile.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _identityCard(BuildContext context, AppState state) {
    final email = state.session?.email ?? '';
    final initial = state.userName.isEmpty
        ? 'D'
        : state.userName.substring(0, 1).toUpperCase();
    final phoneLabel = state.phone.isEmpty ? 'Add phone number' : state.phone;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.iosHairline),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.iosCardElevated,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.limeVolt, width: 2),
            ),
            child: Text(
              initial,
              style: AppText.displayLgMobile.copyWith(
                color: AppColors.limeVolt,
              ),
            ),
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
                  style: AppText.headlineLg.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                if (email.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _infoPill(
                      icon: Icons.group_rounded,
                      label: '${state.followers} Followers',
                      onTap: () => state.userId.isEmpty
                          ? _push(context, const DiscoverScreen())
                          : _push(
                              context,
                              ConnectionsScreen(
                                userId: state.userId,
                                token: state.session?.token,
                              ),
                            ),
                    ),
                    _infoPill(
                      icon: Icons.call_rounded,
                      label: phoneLabel,
                      accent: true,
                      onTap: () => _editProfile(context, state),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
  }) {
    final foreground = accent ? AppColors.limeVolt : AppColors.textPrimary;
    return Material(
      color: accent
          ? AppColors.limeVolt.withValues(alpha: 0.15)
          : AppColors.iosCardElevated,
      borderRadius: BorderRadius.circular(AppRadii.full),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.full),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.full),
            border: Border.all(
              color: accent
                  ? AppColors.limeVolt.withValues(alpha: 0.3)
                  : AppColors.iosHairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: AppColors.limeVolt),
              const SizedBox(width: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.labelMd.copyWith(
                  color: foreground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _circleIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.iosCard,
      shape: const CircleBorder(),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: Icon(icon, size: 17, color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }

  Widget _bentoGrid(BuildContext context) {
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _bentoCard(
                  icon: Icons.person_rounded,
                  title: 'Your Cricket Profile',
                  subtitle: 'Bio & playing role',
                  highlight: true,
                  onTap: () => _push(context, const CricketProfileScreen()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bentoCard(
                  icon: Icons.trending_up_rounded,
                  title: 'My Performance',
                  subtitle: 'Runs, wickets & SR',
                  highlight: true,
                  onTap: () => _push(context, const PlayerPerformanceScreen()),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _bentoCard(
                  icon: Icons.leaderboard_rounded,
                  title: 'Leaderboards',
                  subtitle: 'City & club ranks',
                  onTap: () =>
                      _push(context, const StatsScreen(title: 'Leaderboards')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bentoCard(
                  icon: Icons.emoji_events_rounded,
                  title: 'CricHeroes Awards',
                  subtitle: 'Trophies & badges',
                  onTap: () => _push(
                    context,
                    const _InfoScreen(
                      title: 'CricHeroes Awards',
                      icon: Icons.emoji_events_rounded,
                      intro: 'Awards unlock as you score matches and build your cricket profile.',
                      sections: [
                        _InfoSection(
                          title: 'Player of the Match',
                          body: 'Your best individual performance in a completed match.',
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
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bentoCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool highlight = false,
  }) {
    return Material(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.xl),
            border: Border.all(color: AppColors.iosHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: highlight
                      ? AppColors.limeVolt.withValues(alpha: 0.15)
                      : AppColors.iosCardElevated,
                  borderRadius: BorderRadius.circular(AppRadii.lg),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: highlight ? AppColors.limeVolt : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppText.titleMd.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pillButton(String label, VoidCallback onTap) {
    return Material(
      color: AppColors.limeVolt,
      borderRadius: BorderRadius.circular(AppRadii.full),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.full),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            label,
            style: AppText.labelLg.copyWith(color: AppColors.onLimeVolt),
          ),
        ),
      ),
    );
  }

  Widget _proBanner(BuildContext context, AppState state) {
    final isPro = state.isPro;
    final expiry = state.proUntil;
    final subtitle = isPro
        ? (expiry == null
              ? 'Active subscription'
              : 'expiring on ${DateFormat('d MMM, yyyy').format(expiry)}')
        : 'Upgrade to unlock streaming, highlights and more';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x26C8F92E), AppColors.iosCard, AppColors.iosCard],
          stops: [0, 0.55, 1],
        ),
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.limeVolt.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.limeVolt,
                        borderRadius: BorderRadius.circular(AppRadii.full),
                      ),
                      child: Text(
                        'PRO',
                        style: AppText.labelSm.copyWith(
                          color: AppColors.onLimeVolt,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        isPro ? 'PRO member' : 'Free member',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.titleMd.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _pillButton(
            isPro ? 'Privileges' : 'Go PRO',
            () =>
                isPro ? _showPrivileges(context) : _activatePro(context, state),
          ),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context, AppState state) {
    return Column(
      children: [
        _menuGroup([
          _tile(
            context,
            Icons.new_releases_rounded,
            "What's New",
            () => _showWhatsNew(context),
            accent: true,
            trailing: _newBadge(),
          ),
          _tile(
            context,
            Icons.storefront_rounded,
            'CricHeroes Store',
            () => _push(context, const StoreScreen()),
          ),
          _tile(
            context,
            Icons.hub_rounded,
            'Associations',
            () => _push(
              context,
              const _InfoScreen(
                title: 'Associations',
                icon: Icons.hub_rounded,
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
          _tile(
            context,
            Icons.groups_rounded,
            'Clubs',
            () => _push(context, const TeamsScreen()),
          ),
        ]),
        const SizedBox(height: 12),
        _menuGroup([
          _tile(
            context,
            Icons.palette_rounded,
            'Appearance',
            () => _showAppearance(context),
            trailing: Text(
              'Dark',
              style: AppText.bodySm.copyWith(color: AppColors.textMuted),
            ),
          ),
          _expandable(
            context,
            icon: Icons.support_agent_rounded,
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
          _expandable(
            context,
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
          _expandable(
            context,
            icon: Icons.settings_rounded,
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
                Icons.groups_rounded,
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
        ]),
      ],
    );
  }

  Widget _menuGroup(List<Widget> children) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Divider(
            height: 1,
            thickness: 1,
            color: AppColors.iosHairline.withValues(alpha: 0.6),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.iosHairline),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }

  Widget _newBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.limeVolt,
        borderRadius: BorderRadius.circular(AppRadii.full),
      ),
      child: Text(
        'NEW',
        style: AppText.labelSm.copyWith(
          color: AppColors.onLimeVolt,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback onTap, {
    bool accent = false,
    Widget? trailing,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: accent
                    ? AppColors.limeVolt.withValues(alpha: 0.15)
                    : AppColors.iosCardElevated,
                borderRadius: BorderRadius.circular(AppRadii.md),
              ),
              child: Icon(
                icon,
                size: 17,
                color: accent ? AppColors.limeVolt : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
              ),
            ),
            if (trailing != null) ...[trailing, const SizedBox(width: 8)],
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _expandable(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.only(bottom: 6),
      minTileHeight: 56,
      shape: const Border(),
      collapsedShape: const Border(),
      backgroundColor: Colors.transparent,
      collapsedBackgroundColor: Colors.transparent,
      iconColor: AppColors.textMuted,
      collapsedIconColor: AppColors.textMuted,
      trailing: const Icon(
        Icons.expand_more_rounded,
        size: 20,
        color: AppColors.textMuted,
      ),
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: AppColors.iosCardElevated,
          borderRadius: BorderRadius.circular(AppRadii.md),
        ),
        child: Icon(icon, size: 17, color: AppColors.textPrimary),
      ),
      title: Text(
        title,
        style: AppText.titleMd.copyWith(color: AppColors.textPrimary),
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
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
      contentPadding: const EdgeInsets.only(left: 60, right: 16),
      leading: Icon(icon, size: 18, color: color ?? AppColors.textMuted),
      title: Text(
        title,
        style: AppText.bodySm.copyWith(color: color ?? AppColors.textPrimary),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: AppText.labelSm.copyWith(color: AppColors.textMuted),
            ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        size: 18,
        color: AppColors.textMuted,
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
