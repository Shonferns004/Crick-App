import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repository.dart';
import 'theme.dart';

/// The start-match pages and forms: the colours of the chosen look, with
/// smaller, quieter type than the rest of the app.
AppPalette get _look => Appearance.palette;

Color get flowTeal => _look.accent;
Color get flowBg => _look.bg;
Color get flowSurface => _look.card;
Color get flowSurfaceLow => Color.lerp(_look.bg, _look.card, 0.5)!;
Color get flowSurfaceHigh => _look.elevated;
Color get flowLine => _look.hairline;
Color get flowMuted => _look.muted;
Color get flowText => _look.text;

enum StartMatchMode { tournament, individual }

enum TeamSlot { a, b }

enum MatchFormat {
  limitedOvers('Limited Overs'),
  boxCricket('Box Cricket'),
  pairCricket('Pair Cricket'),
  testMatch('Test Match'),
  theHundred('The Hundred');

  const MatchFormat(this.label);
  final String label;
}

enum BallType {
  tennis('Tennis'),
  leather('Leather'),
  other('Other');

  const BallType(this.label);
  final String label;
}

/// Everything the flow collects before a match row is created.
class StartMatchDraft {
  StartMatchDraft({this.mode = StartMatchMode.individual, this.tournamentName});

  StartMatchMode mode;
  String? tournamentName;

  /// Tournament schedule: gives the match id that belongs to the fixture.
  Future<String> Function(int overs)? linkMatch;

  /// Start a match inside a tournament: gives a match id that counts in its
  /// points table, or null when this person may not add matches to it (then
  /// it is saved as a match that does not count).
  Future<String?> Function(int overs, String venue)? tournamentMatch;

  Team? teamA;
  Team? teamB;

  final Map<String, List<Player>> squads = {};
  final Map<String, Set<String>> selected = {};
  final Map<String, String?> captains = {};
  final Map<String, String?> keepers = {};
  final Map<String, String?> twelfthMen = {};
  final Map<String, String> teamCities = {};
  final Map<String, String> officials = {};

  String city = 'Mumbai';
  String ground = '';
  String overlaySlug = '';
  String overlayName = '';
  DateTime scheduledAt = _defaultSchedule();
  MatchFormat format = MatchFormat.limitedOvers;
  int overs = 20;
  int oversPerBowler = 4;
  int powerPlay = 6;
  BallType ballType = BallType.tennis;

  String? tossWinnerId;
  TossDecision tossDecision = TossDecision.bat;

  static DateTime _defaultSchedule() {
    final next = DateTime.now().add(const Duration(hours: 1));
    return DateTime(
      next.year,
      next.month,
      next.day,
      next.hour,
      (next.minute ~/ 5) * 5,
    );
  }

  Future<void> refreshSquad(
    CricketRepository repo,
    Team team, {
    bool selectAll = false,
  }) async {
    final previous = squads[team.id]?.map((p) => p.id).toSet() ?? <String>{};
    final players = await repo.getPlayers(teamId: team.id);
    final ids = players.map((p) => p.id).toSet();

    squads[team.id] = players;
    final current = selected.putIfAbsent(team.id, () => <String>{});
    if (selectAll || current.isEmpty) {
      current.addAll(ids);
    } else {
      current.addAll(ids.difference(previous));
      current.removeWhere((id) => !ids.contains(id));
    }

    if (!ids.contains(captains[team.id])) captains[team.id] = null;
    if (!ids.contains(keepers[team.id])) keepers[team.id] = null;
    if (!ids.contains(twelfthMen[team.id])) twelfthMen[team.id] = null;
  }

  int selectedCount(Team? team) =>
      team == null ? 0 : (selected[team.id]?.length ?? 0);

  List<String> selectedIds(Team team) {
    final ids = selected[team.id] ?? const <String>{};
    return [
      for (final player in squads[team.id] ?? const <Player>[])
        if (ids.contains(player.id)) player.id,
    ];
  }

  String? playerName(String? id) {
    if (id == null) return null;
    for (final list in squads.values) {
      for (final player in list) {
        if (player.id == id) return player.name;
      }
    }
    return null;
  }

  String? get teamACaptainName => playerName(captains[teamA?.id]);

  bool get canStart =>
      teamA != null &&
      teamB != null &&
      teamA!.id != teamB!.id &&
      selectedCount(teamA) >= 2 &&
      selectedCount(teamB) >= 2;
}

/// Applies the flow palette without touching the rest of the app.
class FlowTheme extends StatelessWidget {
  const FlowTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final scheme = base.colorScheme.copyWith(
      primary: flowTeal,
      onPrimary: AppTheme.onPrimary,
      primaryContainer: flowTeal.withValues(alpha: 0.16),
      onPrimaryContainer: flowTeal,
      secondary: flowTeal,
      onSecondary: AppTheme.onPrimary,
      surface: flowSurface,
      onSurface: flowText,
      onSurfaceVariant: flowMuted,
      surfaceContainerLowest: flowBg,
      surfaceContainerLow: flowSurfaceLow,
      surfaceContainer: flowSurface,
      surfaceContainerHigh: flowSurfaceHigh,
      surfaceContainerHighest: flowSurfaceHigh,
      outline: flowLine,
      outlineVariant: flowLine,
    );

    return Theme(
      data: base.copyWith(
        colorScheme: scheme,
        scaffoldBackgroundColor: flowBg,
        textTheme: base.textTheme
            .apply(bodyColor: flowText, displayColor: flowText)
            .copyWith(
              titleLarge: TextStyle(
                fontFamily: AppFonts.body,
                color: flowText,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
        appBarTheme: base.appBarTheme.copyWith(
          backgroundColor: flowBg,
          foregroundColor: flowText,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: true,
        ),
        dividerTheme: DividerThemeData(
          color: flowLine,
          space: 1,
          thickness: 1,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            backgroundColor: AppColors.neon,
            foregroundColor: AppColors.onNeon,
            disabledBackgroundColor: flowSurfaceHigh,
            disabledForegroundColor: flowMuted,
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
              fontFamily: AppFonts.body,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            foregroundColor: flowText,
            backgroundColor: flowSurface,
            side: BorderSide(color: flowLine),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
              fontFamily: AppFonts.body,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: flowTeal,
            textStyle: const TextStyle(
              fontFamily: AppFonts.body,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: flowSurface,
          hintStyle: TextStyle(color: flowMuted, fontSize: 13.5),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: flowLine),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: flowLine),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: flowTeal, width: 1.4),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 15,
            vertical: 14,
          ),
        ),
        cardTheme: CardThemeData(
          color: flowSurface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: flowLine),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: flowSurface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: flowSurface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: flowSurfaceHigh,
          contentTextStyle: TextStyle(color: flowText),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColors.onNeon
                : flowMuted,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColors.neon
                : flowSurfaceHigh,
          ),
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
        checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColors.neon
                : Colors.transparent,
          ),
          checkColor: WidgetStatePropertyAll(AppColors.onNeon),
          side: BorderSide(color: flowMuted, width: 1.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
        datePickerTheme: DatePickerThemeData(
          backgroundColor: flowSurface,
          surfaceTintColor: Colors.transparent,
          headerBackgroundColor: flowSurfaceHigh,
          headerForegroundColor: flowText,
        ),
        timePickerTheme: TimePickerThemeData(
          backgroundColor: flowSurface,
          dialBackgroundColor: flowSurfaceHigh,
          hourMinuteColor: flowSurfaceHigh,
          hourMinuteTextColor: flowText,
          dialHandColor: flowTeal,
          entryModeIconColor: flowMuted,
        ),
      ),
      child: child,
    );
  }
}

class FlowAppBar extends StatelessWidget implements PreferredSizeWidget {
  const FlowAppBar({
    super.key,
    this.title,
    this.actions,
    this.centerTitle = true,
    this.showBack = true,
    this.onBack,
  });

  final String? title;
  final List<Widget>? actions;
  final bool centerTitle;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: centerTitle,
      title: title == null
          ? null
          : Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis),
      leadingWidth: 64,
      leading: !showBack
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 16, top: 9, bottom: 9),
              child: FlowCircleButton(
                icon: Icons.arrow_back_ios_new_rounded,
                tooltip: 'Back',
                onTap: onBack ?? () => Navigator.maybePop(context),
              ),
            ),
      actions: actions == null
          ? null
          : [...actions!, const SizedBox(width: 14)],
    );
  }
}

class FlowCircleButton extends StatelessWidget {
  const FlowCircleButton({
    super.key,
    required this.icon,
    this.onTap,
    this.filled = false,
    this.size = 38,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Opacity(
      opacity: onTap == null ? 0.35 : 1,
      child: Material(
        color: filled ? AppColors.neon : flowSurfaceHigh,
        shape: CircleBorder(
          side: BorderSide(color: filled ? Colors.transparent : flowLine),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: size * 0.46,
              color: filled ? AppColors.onNeon : flowText,
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class FlowTeamAvatar extends StatelessWidget {
  const FlowTeamAvatar({
    super.key,
    required this.team,
    this.size = 80,
    this.onTap,
  });

  final Team? team;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = team == null
        ? null
        : (team!.shortName.isNotEmpty
              ? team!.shortName
              : (team!.name.isEmpty
                    ? '?'
                    : team!.name.substring(0, team!.name.length >= 2 ? 2 : 1)));
    final avatar = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: team?.color ?? flowSurfaceHigh,
        shape: BoxShape.circle,
        border: Border.all(
          color: team == null ? flowLine : Colors.white.withValues(alpha: 0.10),
          width: 2,
        ),
      ),
      child: team == null
          ? Icon(Icons.add_rounded, size: size * 0.36, color: flowText)
          : Text(
              label!.toUpperCase(),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: size * 0.30,
                letterSpacing: 0.5,
              ),
            ),
    );

    final logo = team?.logoUrl ?? '';
    final shown = logo.isEmpty
        ? avatar
        : ClipOval(
            child: Image.network(
              logo,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              errorBuilder: (_, _, _) => avatar,
            ),
          );
    if (onTap == null) return shown;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: shown,
    );
  }
}

class FlowVsBadge extends StatelessWidget {
  const FlowVsBadge({super.key, this.size = 52});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.rotate(
            angle: 0.7853981634,
            child: Container(
              width: size * 0.72,
              height: size * 0.72,
              decoration: BoxDecoration(
                color: const Color(0xFFE8EAEA),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
          Text(
            'VS',
            style: TextStyle(
              color: const Color(0xFF262A2C),
              fontSize: size * 0.22,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class FlowSmallButton extends StatelessWidget {
  const FlowSmallButton({
    super.key,
    required this.label,
    this.onTap,
    this.minWidth = 132,
  });

  final String label;
  final VoidCallback? onTap;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: minWidth,
      height: 38,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class FlowSectionTitle extends StatelessWidget {
  const FlowSectionTitle(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class FlowChoiceChip extends StatelessWidget {
  const FlowChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.neonSoft : flowSurfaceLow,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 7)],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? flowText : flowMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FlowUnderlineField extends StatelessWidget {
  const FlowUnderlineField({
    super.key,
    this.label,
    this.controller,
    this.hint,
    this.keyboardType,
    this.onChanged,
    this.textAlign = TextAlign.start,
    this.enabled = true,
  });

  final String? label;
  final TextEditingController? controller;
  final String? hint;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final TextAlign textAlign;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Text(
            label!,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: flowMuted,
            ),
          ),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          onChanged: onChanged,
          enabled: enabled,
          textAlign: textAlign,
          // The number pad has no way to close itself: a Done key, a tap
          // anywhere else or a scroll puts it away.
          textInputAction: TextInputAction.done,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          cursorColor: flowTeal,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: enabled ? flowText : flowMuted,
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            hintText: hint,
            hintStyle: TextStyle(
              color: flowMuted,
              fontSize: 13,
              fontWeight: FontWeight.w400,
            ),
            contentPadding: const EdgeInsets.only(top: 8, bottom: 8),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
          ),
        ),
        Container(height: 1, color: flowLine),
      ],
    );
  }
}

class FlowUnderlineTap extends StatelessWidget {
  const FlowUnderlineTap({
    super.key,
    this.label,
    required this.value,
    required this.onTap,
    this.hint,
    this.showChevron = false,
  });

  final String? label;
  final String value;
  final VoidCallback onTap;
  final String? hint;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final empty = value.trim().isEmpty;
    return InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null)
            Text(
              label!,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: flowMuted,
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    empty ? (hint ?? 'Select') : value,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: empty ? flowMuted : flowText,
                    ),
                  ),
                ),
                if (showChevron)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: flowMuted,
                  ),
              ],
            ),
          ),
          Container(height: 1, color: flowLine),
        ],
      ),
    );
  }
}

class FlowBottomCta extends StatelessWidget {
  const FlowBottomCta({
    super.key,
    required this.label,
    this.onPressed,
    this.loading = false,
    this.leading,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton(
          onPressed: loading ? null : onPressed,
          child: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (leading != null) ...[
                      leading!,
                      const SizedBox(width: 8),
                    ],
                    Text(label),
                  ],
                ),
        ),
      ),
    );
  }
}

class FlowNotice extends StatelessWidget {
  const FlowNotice({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: flowSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: flowLine),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: flowTeal),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: flowMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String flowShortName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  if (cleaned.isEmpty) return 'TEAM';
  return cleaned
      .substring(0, cleaned.length >= 3 ? 3 : cleaned.length)
      .toUpperCase();
}

String flowDateLabel(DateTime date) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hh = date.hour.toString().padLeft(2, '0');
  final mm = date.minute.toString().padLeft(2, '0');
  return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day} '
      '${date.year} $hh:$mm';
}

Widget flowChildTheme(BuildContext context, Widget? child) {
  return FlowTheme(child: child ?? const SizedBox.shrink());
}
