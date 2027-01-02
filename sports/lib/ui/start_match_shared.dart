import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../data/match_details.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/tournament_api.dart';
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

/// The drawings of the match: in the chosen colour on dark pages, and dark, as
/// they were drawn, on light ones.
Color get flowIconInk => _look.isDark ? _look.neon : _look.text;

enum TeamSlot { a, b }

enum MatchFormat {
  limitedOvers('Limited Overs'),
  boxCricket('Box Cricket'),
  pairCricket('Pair Cricket'),
  testMatch('Test Match'),
  theHundred('The Hundred');

  const MatchFormat(this.label);
  final String label;

  /// The boxes and pairs have no boundary to measure.
  bool get hasWheel => this != boxCricket && this != pairCricket;
}

enum BallType {
  tennis('Tennis'),
  leather('Leather'),
  other('Other');

  const BallType(this.label);
  final String label;

  static BallType of(String label) => values.firstWhere(
    (ball) => ball.label == label,
    orElse: () => BallType.other,
  );
}

/// As they are saved; the pages write them in capitals.
const pitchTypes = ['Rough', 'Cement', 'Turf', 'Astroturf', 'Matting'];

/// Everything the flow collects before a match row is created.
class StartMatchDraft {
  StartMatchDraft({this.tournament, this.round = ''});

  /// Null for a match of its own.
  final Tournament? tournament;

  /// The round of the tournament: "Semi Final"; empty for none.
  final String round;

  /// Tournament schedule: gives the match id that belongs to the fixture.
  Future<String> Function(int overs)? linkMatch;

  /// Start a match inside a tournament: gives a match id that counts in its
  /// points table, or null when this person may not add matches to it (then
  /// it is saved as a match that does not count).
  Future<String?> Function(int overs, String venue)? tournamentMatch;

  Team? teamA;
  Team? teamB;

  /// Team id to everybody of the team, and to the ones who play.
  final Map<String, List<Player>> squads = {};
  final Map<String, Set<String>> selected = {};

  /// Team id to player id; nobody has to be chosen.
  final Map<String, String> captains = {};
  final Map<String, String> keepers = {};
  final Map<String, String> twelfthMen = {};

  /// Role code to the people who work at the match.
  Map<String, List<RemoteOfficial>> officials = {};

  String city = '';
  String ground = '';
  DateTime scheduledAt = _defaultSchedule();
  MatchFormat format = MatchFormat.limitedOvers;

  /// 0 until somebody says how long the match is.
  int overs = 0;
  int oversPerBowler = 0;
  List<List<int>> powerPlays = const [];
  BallType ballType = BallType.tennis;

  /// "Turf"; empty for not said.
  String pitchType = '';
  MatchRules rules = MatchRules.standard;

  static DateTime _defaultSchedule() {
    final next = DateTime.now().add(const Duration(minutes: 10));
    return DateTime(next.year, next.month, next.day, next.hour, next.minute);
  }

  /// City, ground, ball and pitch as the tournament has them, and overs and
  /// rules as in its last match.
  void likeTournament(List<Match> matches) {
    final cup = tournament;
    if (cup == null) return;
    city = cup.city;
    if (ground.isEmpty) ground = cup.grounds.firstOrNull ?? '';
    ballType = BallType.of(cup.ballType);
    pitchType = cup.pitchType;
    // The newest match comes first.
    final last = matches
        .where((match) => match.tournament == cup.name)
        .firstOrNull;
    if (last == null) return;
    final details = last.details;
    overs = last.overs;
    oversPerBowler = last.oversPerBowler ?? oversPerBowlerFor(overs);
    powerPlays = details.powerPlays;
    rules = details.rules;
    if (details.ballType.isNotEmpty) ballType = BallType.of(details.ballType);
    if (details.pitchType.isNotEmpty) pitchType = details.pitchType;
    format = MatchFormat.values.firstWhere(
      (format) => format.label == details.format,
      orElse: () => format,
    );
  }

  /// Reads the players of [team] again; who left is not chosen any more.
  Future<void> refreshSquad(CricketRepository repo, Team team) async {
    final players = await repo.getPlayers(teamId: team.id);
    final ids = {for (final player in players) player.id};
    squads[team.id] = players;
    selected.putIfAbsent(team.id, () => {}).removeWhere((id) => !ids.contains(id));
    for (final chosen in [captains, keepers, twelfthMen]) {
      if (!ids.contains(chosen[team.id])) chosen.remove(team.id);
    }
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

  bool get bothTeams =>
      teamA != null && teamB != null && teamA!.id != teamB!.id;

  /// What the match carries besides teams, overs and place. Nobody has
  /// tossed yet: the toss comes on the scoring page.
  MatchDetails get details {
    Map<String, String> ofBoth(Map<String, String> people) => {
      for (final team in [teamA!, teamB!])
        team.id: ?people[team.id],
    };
    return MatchDetails({
      'format': format.label,
      'ballType': ballType.label,
      if (pitchType.isNotEmpty) 'pitchType': pitchType,
      if (round.isNotEmpty) 'round': round,
      'rules': (format.hasWheel ? rules : rules.copyWith(wheelRuns: false))
          .toJson(),
      if (powerPlays.isNotEmpty) 'powerPlays': powerPlays,
      'captains': ofBoth(captains),
      'keepers': ofBoth(keepers),
      'twelfthMen': ofBoth(twelfthMen),
      'tossOpen': true,
    });
  }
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
                : Colors.white,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColors.neon
                : Color.lerp(flowSurfaceHigh, flowText, 0.18),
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
    this.titleShown,
  });

  final String? title;

  /// For a page with its own big title: the small one comes in when the big
  /// one has scrolled away.
  final ValueListenable<bool>? titleShown;
  final List<Widget>? actions;
  final bool centerTitle;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final name = title == null
        ? null
        // A name in a long title is not cut off: it gets a second line.
        : Text(
            title!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: centerTitle ? TextAlign.center : TextAlign.start,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.15),
            style: title!.length > 24
                ? const TextStyle(fontSize: 14, height: 1.2)
                : null,
          );
    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: centerTitle,
      title: name == null || titleShown == null
          ? name
          : ValueListenableBuilder<bool>(
              valueListenable: titleShown!,
              builder: (context, shown, child) => AnimatedSlide(
                offset: shown ? Offset.zero : const Offset(0, 0.5),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: shown ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: child,
                ),
              ),
              child: name,
            ),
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
            fontFamily: AppFonts.body,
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
    this.solid = false,
    this.small = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  /// Chosen it is filled with neon instead of tinted.
  final bool solid;

  /// For many choices beside each other.
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
      // A small chip is easier to hit than it looks.
      padding: EdgeInsets.symmetric(vertical: small ? 4 : 0),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        padding: small
            ? const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5)
            : EdgeInsets.symmetric(
                horizontal: leading == null ? 13 : 10,
                vertical: leading == null ? 8 : 5,
              ),
        decoration: BoxDecoration(
          color: !selected
              ? flowSurface
              : solid
              ? AppColors.neon
              : AppColors.neonSoft,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: !selected
                ? flowLine
                : solid
                ? AppColors.neon
                : flowTeal,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 7)],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: small ? 11.5 : 12.5,
                  height: small ? 1.25 : null,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected && solid ? AppColors.onNeon : flowText,
                ),
              ),
            ),
          ],
        ),
      ),
      ),
      ),
    );
  }
}

/// A line to fill in. Its name stands in it while it is empty and small above
/// it afterwards.
InputDecoration flowLineDecoration(String label) {
  UnderlineInputBorder line(Color color, [double width = 1.2]) =>
      UnderlineInputBorder(borderSide: BorderSide(color: color, width: width));
  return InputDecoration(
    isDense: true,
    filled: false,
    // All of it is read, also in a narrow field.
    label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
    labelStyle: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      color: flowMuted,
    ),
    // Drawn at three quarters of its size.
    floatingLabelStyle: TextStyle(
      fontSize: 15.5,
      fontWeight: FontWeight.w500,
      color: flowMuted,
    ),
    contentPadding: const EdgeInsets.only(top: 6, bottom: 7),
    border: line(flowLine),
    enabledBorder: line(flowLine),
    disabledBorder: line(flowLine),
    focusedBorder: line(flowTeal, 1.6),
  );
}

const _lineText = TextStyle(
  fontFamily: AppFonts.body,
  fontSize: 15,
  height: 1.35,
  fontWeight: FontWeight.w500,
);

/// A line with a whole number of at most [maxDigits] digits.
class FlowUnderlineField extends StatelessWidget {
  const FlowUnderlineField({
    super.key,
    required this.label,
    required this.controller,
    required this.onChanged,
    required this.maxDigits,
    this.enabled = true,
    this.focusNode,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final int maxDigits;
  final bool enabled;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(maxDigits),
    ],
    onChanged: onChanged,
    enabled: enabled,
    // The number pad has no way to close itself: a Done key, a tap anywhere
    // else or a scroll puts it away.
    textInputAction: TextInputAction.done,
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
    cursorColor: flowTeal,
    style: _lineText.copyWith(color: enabled ? flowText : flowMuted),
    decoration: flowLineDecoration(label),
  );
}

/// A line that opens a page to choose from.
class FlowUnderlineTap extends StatelessWidget {
  const FlowUnderlineTap({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: InputDecorator(
        isEmpty: value.trim().isEmpty,
        decoration: flowLineDecoration(label),
        child: Text(value, style: _lineText.copyWith(color: flowText)),
      ),
    ),
  );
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
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final hh = hour.toString().padLeft(2, '0');
  final mm = date.minute.toString().padLeft(2, '0');
  return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day} '
      '${date.year} $hh:$mm ${date.hour < 12 ? 'AM' : 'PM'}';
}

Widget flowChildTheme(BuildContext context, Widget? child) {
  return FlowTheme(child: child ?? const SizedBox.shrink());
}
