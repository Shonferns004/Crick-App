import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/discovery_api.dart';
import '../data/shared_link.dart';
import '../state/app_state.dart';
import '../state/unread.dart';
import 'appearance_screen.dart';
import 'blocked_accounts_screen.dart';
import 'change_photo.dart';
import 'connections_screen.dart';
import 'cricket_profile_screen.dart';
import 'discover_screen.dart';
import 'discovery_settings_screen.dart';
import 'dropdown_scroll.dart';
import 'edit_profile_sheet.dart';
import 'help_screen.dart';
import 'messages_screen.dart';
import 'person_avatar.dart';
import 'player_performance_screen.dart';
import 'pro_screen.dart';
import 'settings_pages.dart';
import 'stats_screen.dart';
import 'support_sheet.dart';
import 'teams_screen.dart';
import 'theme.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  /// The own cricket profile from the server; null until it has answered.
  Map<String, dynamic>? _me;
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _loadMe();
  }

  Future<void> _loadMe() async {
    final state = AppScope.of(context);
    final token = state.session?.token;
    if (token == null || state.isObsOperator) return;
    try {
      final me = await DiscoveryApi().myCricketProfile(token);
      if (!mounted) return;
      setState(() => _me = me);
      // The picture may have been changed on another phone.
      final picture = me['avatarUrl']?.toString() ?? '';
      if (picture != state.avatarUrl) await state.setAvatarUrl(picture);
    } catch (_) {
      // Without a connection the page works as well.
    }
  }

  Future<void> _changePhoto() async {
    if (await changeProfilePhoto(context) && mounted) await _loadMe();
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
      decoration: BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: AppColors.iosHairline.withValues(alpha: 0.4))),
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
                      Icon(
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
    final email = state.email;
    final username = _username(state);
    final followers = (_me?['followerCount'] as num?)?.toInt();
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
          _picture(state),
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
                if (username.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '@$username',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodySm.copyWith(color: AppColors.limeVolt),
                  ),
                ],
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
                      label: switch (followers) {
                        null => 'Followers',
                        1 => '1 Follower',
                        _ => '$followers Followers',
                      },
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

  String _username(AppState state) {
    final known = state.v1User?.username ?? '';
    return known.isNotEmpty ? known : _me?['username']?.toString() ?? '';
  }

  /// The profile picture, with a camera on it to change it.
  Widget _picture(AppState state) => Semantics(
    button: true,
    label: 'Change profile picture',
    child: Tooltip(
      message: 'Change profile picture',
      excludeFromSemantics: true,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _changePhoto,
        child: SizedBox.square(
          dimension: 76,
          child: Stack(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.limeVolt, width: 2),
                ),
                child: PersonAvatar(
                  name: state.userName,
                  url: state.avatarUrl,
                  radius: 32,
                  animate: true,
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: AppColors.neon,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.iosCard, width: 2),
                  ),
                  child: Icon(
                    Icons.photo_camera_rounded,
                    size: 13,
                    color: AppColors.onNeon,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _infoPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
  }) {
    final foreground = accent ? AppColors.limeVolt : AppColors.textPrimary;
    return Material(
      color: accent
          ? AppColors.neonSoft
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
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.labelMd.copyWith(
                    color: foreground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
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
                  title: 'Awards',
                  subtitle: 'Trophies & badges',
                  onTap: () => _push(
                    context,
                    const CricketProfileScreen(
                      startWith: CricketProfileTab.trophies,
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
                      ? AppColors.neonSoft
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
      color: AppColors.neon,
      borderRadius: BorderRadius.circular(AppRadii.full),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.full),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            label,
            style: AppText.labelLg.copyWith(color: AppColors.onNeon),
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
        : 'Score overlays for your live video, live ticker and the PRO badge';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.neonSoft, AppColors.iosCard, AppColors.iosCard],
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
                        color: AppColors.neon,
                        borderRadius: BorderRadius.circular(AppRadii.full),
                      ),
                      child: Text(
                        'PRO',
                        style: AppText.labelSm.copyWith(
                          color: AppColors.onNeon,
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
            () => _push(context, const ProScreen()),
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
            () => showWhatsNew(context),
            accent: true,
            trailing: _newBadge(),
          ),
          _tile(
            context,
            Icons.groups_rounded,
            'Teams',
            () => _push(context, const TeamsScreen()),
          ),
          if (state.isLoggedIn)
            ValueListenableBuilder(
              valueListenable: unread,
              builder: (context, count, _) => _tile(
                context,
                Icons.chat_bubble_rounded,
                'Messages',
                () => _push(context, const MessagesScreen()),
                trailing: count.messages + count.requests == 0
                    ? null
                    : CountBadge(count.messages + count.requests),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        _menuGroup([
          _tile(
            context,
            Icons.palette_rounded,
            'Appearance',
            () => _push(context, const AppearanceScreen()),
            trailing: Flexible(
              child: Text(
                appearanceLabel(),
                textAlign: TextAlign.end,
                style: AppText.bodySm.copyWith(color: AppColors.textMuted),
              ),
            ),
          ),
          if (state.isLoggedIn)
            _tile(
              context,
              Icons.notifications_rounded,
              'Notification Settings',
              () => _push(context, const NotificationSettingsScreen()),
            ),
          _expandable(
            context,
            icon: Icons.support_agent_rounded,
            title: 'Support',
            children: [
              _subTile(
                context,
                Icons.forum_outlined,
                'Contact (WhatsApp / Email)',
                () => showSupportContact(context),
              ),
              _subTile(
                context,
                Icons.help_outline_rounded,
                'Help / FAQs',
                () => _push(context, const HelpScreen()),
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
                () => shareText(
                  context,
                  'Score your cricket matches and watch them live on ActiScore: '
                  '${publicLink('/invite/${Uri.encodeComponent(state.userName)}')}',
                ),
              ),
              _subTile(
                context,
                Icons.star_border_rounded,
                'Rate us',
                () => openStorePage(context),
              ),
              _subTile(
                context,
                Icons.info_outline_rounded,
                'About Us',
                () => _push(context, InfoScreen.about),
              ),
              _subTile(
                context,
                Icons.privacy_tip_outlined,
                'Privacy Policy',
                () => _push(context, InfoScreen.privacy),
              ),
              _subTile(
                context,
                Icons.description_outlined,
                'Terms of Service',
                () => _push(context, InfoScreen.terms),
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
                Icons.face_rounded,
                'Change profile picture',
                _changePhoto,
              ),
              _subTile(
                context,
                Icons.edit_outlined,
                'Edit profile',
                () => _editProfile(context, state),
              ),
              _subTile(
                context,
                Icons.tune_rounded,
                'Discovery settings',
                () => _push(context, const DiscoverySettingsScreen()),
              ),
              _subTile(
                context,
                Icons.block_rounded,
                'Blocked accounts',
                () => _push(context, const BlockedAccountsScreen()),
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
              _subTile(
                context,
                Icons.delete_outline_rounded,
                'Delete account',
                () => _push(context, const DeleteAccountScreen()),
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
        color: AppColors.neon,
        borderRadius: BorderRadius.circular(AppRadii.full),
      ),
      child: Text(
        'NEW',
        style: AppText.labelSm.copyWith(
          color: AppColors.onNeon,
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
                    ? AppColors.neonSoft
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
            ?trailing,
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
    // The only rows with an arrow: it turns when the row opens.
    return ScrollsUpWhenOpened(
      builder: (onExpansionChanged) => ExpansionTile(
        onExpansionChanged: onExpansionChanged,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.only(bottom: 6),
        minTileHeight: 56,
        shape: const Border(),
        collapsedShape: const Border(),
        backgroundColor: Colors.transparent,
        collapsedBackgroundColor: Colors.transparent,
        iconColor: AppColors.textMuted,
        collapsedIconColor: AppColors.textMuted,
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
      ),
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
      onTap: onTap,
    );
  }

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _editProfile(BuildContext context, AppState state) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => EditProfileSheet(state: state),
    );
    if (saved == true) {
      messenger.showSnackBar(const SnackBar(content: Text('Profile updated')));
    }
  }

  Future<void> _showQr(BuildContext context, AppState state) async {
    final username = _username(state);
    if (username.isEmpty) return _editProfile(context, state);
    await showMyQrCode(
      context,
      name: state.userName,
      username: username,
      avatarUrl: state.avatarUrl,
    );
  }

  Future<void> _clearData(BuildContext context, AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear local data?'),
        content: const Text(
          'This clears saved settings and loads matches, teams and players again. '
          'Balls that are not saved yet and your theme stay.',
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
    if (state.repository.unsavedMatches.isNotEmpty) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Some balls are not saved yet'),
          content: const Text(
            'They stay on this phone while the app is open. Sign in with the '
            'same number again and they are saved automatically.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Log out'),
            ),
          ],
        ),
      );
      if (sure != true || !context.mounted) return;
    }
    Navigator.of(context).pop();
    await state.signOut();
  }
}
