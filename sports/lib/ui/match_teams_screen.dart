import 'package:flutter/material.dart';

import '../data/models.dart';
import 'match_details_screen.dart';
import 'select_squad_screen.dart';
import 'start_match_shared.dart';
import 'team_picker_screen.dart';
import 'theme.dart';

class MatchTeamsScreen extends StatefulWidget {
  const MatchTeamsScreen({super.key, required this.draft});

  final StartMatchDraft draft;

  @override
  State<MatchTeamsScreen> createState() => _MatchTeamsScreenState();
}

class _MatchTeamsScreenState extends State<MatchTeamsScreen> {
  StartMatchDraft get _draft => widget.draft;
  bool _showDetails = false;
  bool _revealMatchup = false;

  bool get _bothSelected =>
      _draft.teamA != null &&
      _draft.teamB != null &&
      _draft.teamA!.id != _draft.teamB!.id;

  Future<void> _pick(TeamSlot slot) async {
    // A team counts only once its squad is confirmed. Going back from the
    // squad (button or swipe) returns to the team list, and leaving the list
    // keeps the teams as they were.
    final beforeA = _draft.teamA;
    final beforeB = _draft.teamB;
    final beforeToss = _draft.tossWinnerId;
    while (true) {
      final team = await Navigator.of(context).push<Team>(
        MaterialPageRoute(
          builder: (_) => TeamPickerScreen(draft: _draft, slot: slot),
        ),
      );
      if (team == null || !mounted) return;
      setState(() {
        if (slot == TeamSlot.a) {
          _draft.teamA = team;
          if (_draft.teamB?.id == team.id) _draft.teamB = null;
        } else {
          _draft.teamB = team;
          if (_draft.teamA?.id == team.id) _draft.teamA = null;
        }
        _draft.tossWinnerId ??= team.id;
      });
      final confirmed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => SelectSquadScreen(draft: _draft, team: team),
        ),
      );
      if (!mounted) return;
      if (confirmed == true) break;
      setState(() {
        _draft.teamA = beforeA;
        _draft.teamB = beforeB;
        _draft.tossWinnerId = beforeToss;
      });
    }
    setState(() => _revealMatchup = _bothSelected);
    if (!_bothSelected) {
      if (_showDetails) setState(() => _showDetails = false);
      return;
    }
    // Let the selected teams finish sliding into their side-by-side spots
    // before easing the match details in below them.
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted && _bothSelected) {
      setState(() => _showDetails = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.iosBg,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                _header(context),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                          child: Column(
                            mainAxisAlignment: _revealMatchup
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.center,
                            children: [
                              _matchup(constraints.maxWidth - 32),
                              if (_showDetails)
                                MatchDetailsScreen(
                                  draft: _draft,
                                  embedded: true,
                                  showTeamHeader: false,
                                  staggered: true,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(top: false, child: _footer()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.iosBg,
        border: Border(bottom: BorderSide(color: AppColors.iosHairline.withValues(alpha: 0.4))),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            _CircleNavButton(
              icon: Icons.chevron_left_rounded,
              tooltip: 'Back',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Center(
                child: Text(
                  'Start a match',
                  style: AppText.headlineMd.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }

  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Center(
        child: Container(
          width: 128,
          height: 6,
          decoration: BoxDecoration(
            color: AppColors.textPrimary.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(AppRadii.full),
          ),
        ),
      ),
    );
  }

  Widget _matchup(double width) {
    const stackedHeight = 522.0;
    const sideHeight = 240.0;
    const vsSize = 44.0;
    const sideGap = 12.0;
    const stackedVsTop = 236.0;
    const stackedBTop = 292.0;
    final sideWidth = (width - vsSize - sideGap * 2) / 2;
    final centerLeft = (width - sideWidth) / 2;
    final sideVsTop = (sideHeight - vsSize) / 2;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: _revealMatchup ? 1 : 0),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeInOutCubic,
      builder: (context, t, _) {
        final height = stackedHeight + (sideHeight - stackedHeight) * t;
        final aLeft = centerLeft * (1 - t);
        final bLeft = centerLeft + (width - sideWidth - centerLeft) * t;
        final bTop = stackedBTop * (1 - t);
        final stackedVs = (1 - t).clamp(0.0, 1.0);
        final sideVs = t.clamp(0.0, 1.0);

        return SizedBox(
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: aLeft,
                top: 0,
                width: sideWidth,
                child: _TeamSlotView(
                  selectLabel: 'Select team A',
                  team: _draft.teamA,
                  onPick: () => _pick(TeamSlot.a),
                ),
              ),
              Positioned(
                left: 0,
                top: stackedVsTop,
                width: width,
                child: Opacity(opacity: stackedVs, child: const _VsDivider()),
              ),
              Positioned(
                left: (width - vsSize) / 2,
                top: sideVsTop,
                child: Opacity(opacity: sideVs, child: const _VsBadge()),
              ),
              Positioned(
                left: bLeft,
                top: bTop,
                width: sideWidth,
                child: _TeamSlotView(
                  selectLabel: 'Select team B',
                  team: _draft.teamB,
                  onPick: () => _pick(TeamSlot.b),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CircleNavButton extends StatelessWidget {
  const _CircleNavButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.iosCard,
      shape: const CircleBorder(),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.iosHairline),
            ),
            child: Icon(icon, size: 20, color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _TeamSlotView extends StatelessWidget {
  const _TeamSlotView({
    required this.selectLabel,
    required this.team,
    required this.onPick,
  });

  final String selectLabel;
  final Team? team;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final selected = team != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: selected
                ? AppColors.neonSoft
                : AppColors.iosCardElevated,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPick,
              child: Container(
                width: 96,
                height: 96,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? AppColors.limeVolt
                        : AppColors.iosHairline,
                  ),
                ),
                child: selected
                    ? Text(
                        (team!.shortName.isEmpty ? team!.name : team!.shortName)
                            .toUpperCase(),
                        style: AppText.headlineLg.copyWith(
                          color: AppColors.limeVolt,
                        ),
                      )
                    : Icon(
                        Icons.add_rounded,
                        size: 28,
                        color: AppColors.textPrimary,
                      ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: AppColors.neon,
                borderRadius: BorderRadius.circular(AppRadii.full),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadii.full),
                  onTap: onPick,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    child: Text(
                      selected ? team!.name : selectLabel,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      style: AppText.titleMd.copyWith(
                        color: AppColors.onNeon,
                      ),
                    ),
                  ),
                ),
              ),
              if (selected) ...[
                const SizedBox(height: 4),
                Text(
                  'Tap to change team',
                  style: AppText.bodySm.copyWith(color: AppColors.textMuted),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _VsDivider extends StatelessWidget {
  const _VsDivider();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Container(height: 1, color: AppColors.iosHairline)),
        const SizedBox(width: 12),
        const _VsBadge(),
        const SizedBox(width: 12),
        Expanded(child: Container(height: 1, color: AppColors.iosHairline)),
      ],
    );
  }
}

class _VsBadge extends StatelessWidget {
  const _VsBadge();

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: 0.7853981634,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.iosCardElevated,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: AppColors.iosHairline),
        ),
        child: Transform.rotate(
          angle: -0.7853981634,
          child: Text(
            'VS',
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
