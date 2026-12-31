import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../state/app_state.dart';
import 'coming_soon.dart';
import 'theme.dart';
import 'widgets.dart';

class ProFeature {
  const ProFeature(this.title, this.description, this.icon);
  final String title;
  final String description;
  final IconData icon;
}

const List<ProFeature> kProFeatures = [
  ProFeature(
    'Advanced Player Insights',
    'Batting, bowling, compare and face-off profiles with form trends.',
    Icons.insights_rounded,
  ),
  ProFeature(
    'Tournament & Team Analytics',
    'Points rules, net run rate, leaderboards, squads and public tournament page.',
    Icons.emoji_events_rounded,
  ),
  ProFeature(
    'Broadcast & OBS Overlays',
    'Overlay themes, scorebar links, ticker editor and team intro controls.',
    Icons.live_tv_rounded,
  ),
  ProFeature(
    'Live Streaming & Highlights',
    'Go live tools, Watch experience and automatic highlight moments.',
    Icons.videocam_rounded,
  ),
  ProFeature(
    'PRO Profile Badge',
    'Stand out with a PRO badge on your ActiScore cricket profile.',
    Icons.verified_rounded,
  ),
  ProFeature(
    'Uninterrupted Experience',
    'No ads and priority access to new tournament and scoring tools.',
    Icons.block_rounded,
  ),
];

/// CricHeroes-inspired PRO upgrade screen for ActiScore.
/// Activation is currently a local demo until Play Billing/entitlements are wired.
class ProScreen extends StatelessWidget {
  const ProScreen({super.key});

  Future<void> _activate(BuildContext context, AppState state) async {
    await state.setPro(true);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('PRO activated'),
        content: const Text(
          'All ActiScore PRO features are unlocked for one year on this device.',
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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final isPro = state.isPro;
    final expiry = state.proUntil;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: AppColors.iosBg,
      appBar: AppBar(
        title: const Text('ActiScore PRO'),
        backgroundColor: AppColors.iosBg,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.neonSoft, AppColors.iosCard, AppColors.iosCard],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.limeVolt.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.neon,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'PRO',
                        style: AppText.labelSm.copyWith(
                          color: AppColors.onNeon,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isPro ? 'You are a PRO member' : 'Level up your cricket',
                        style: AppText.headlineMd.copyWith(color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  isPro
                      ? (expiry == null
                            ? 'All PRO features are active on this account.'
                            : 'Active until ${DateFormat('d MMM, yyyy').format(expiry)}.')
                      : 'Unlock advanced analytics, tournament tools, overlays and more.',
                  style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                ),
                if (!isPro) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.neon,
                        foregroundColor: AppColors.onNeon,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: kProLive
                          ? () => _activate(context, state)
                          : () => showComingSoon(
                              context,
                              feature: 'ActiScore PRO',
                              body:
                                  'PRO plans are almost ready. Payments will open '
                                  'in an upcoming update, and we will let you know '
                                  'in the app as soon as you can upgrade.',
                            ),
                      icon: Icon(
                        kProLive
                            ? Icons.workspace_premium_rounded
                            : Icons.lock_rounded,
                      ),
                      label: Text(
                        kProLive ? 'Get PRO' : 'Coming soon',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'PRO plans will be available soon. No payment is taken today.',
                    style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
                  ),
                  if (!kProLive && canUnlockProForTesting)
                    Align(
                      child: TextButton(
                        onPressed: () => _activate(context, state),
                        child: const Text('Unlock PRO for testing (debug build only)'),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: 'PRO privileges'),
          const SizedBox(height: 6),
          for (final feature in kProFeatures)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.iosCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.neonSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(feature.icon, size: 19, color: AppColors.limeVolt),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          feature.title,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          feature.description,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            'These privileges are part of the upcoming PRO plan.',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
