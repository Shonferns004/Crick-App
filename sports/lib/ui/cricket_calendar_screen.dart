import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/badge_api.dart';
import '../data/cricket_calendar.dart';
import '../data/cricket_career.dart';
import '../data/discovery_api.dart';
import '../data/models.dart';
import '../data/shared_link.dart';
import '../state/app_state.dart';
import 'calendar_day_sheet.dart';
import 'flow_widgets.dart';
import 'share_sheet.dart';
import 'start_match_shared.dart';
import 'theme.dart';
import 'widgets.dart';

/// "Your cricket calendar ›", above the tab bar of Your cricket.
class CricketCalendarBar extends StatelessWidget {
  const CricketCalendarBar({super.key, required this.onTap});

  final VoidCallback onTap;

  /// What a list under it has to leave free, besides the tab bar.
  static const room = 66.0;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 416),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Color.alphaBlend(AppColors.neonSoft, AppColors.iosCard),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.teal),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_month_rounded,
                    size: 21,
                    color: AppColors.teal,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      'Your cricket calendar',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: AppColors.textPrimary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The match days of a year, week by week or month by month.
class CricketCalendarScreen extends StatefulWidget {
  const CricketCalendarScreen({super.key, this.today});

  /// Instead of the day it is.
  final DateTime? today;

  @override
  State<CricketCalendarScreen> createState() => _CricketCalendarScreenState();
}

class _CricketCalendarScreenState extends State<CricketCalendarScreen> {
  late final DateTime _today = DateUtils.dateOnly(
    widget.today ?? DateTime.now(),
  );
  late int _year = _today.year;
  late int _month = _today.month;

  CricketCalendar? _everything;
  Map<String, Team> _teams = const {};
  Set<String> _playerIds = const {};
  String _name = '';
  String _username = '';
  bool _linked = true;
  bool _started = false;
  bool _failed = false;

  bool _monthly = false;
  CalendarView _view = CalendarView.all;
  String? _teamId;
  bool? _won;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final app = AppScope.of(context);
    final repo = app.repository;
    final token = app.session?.token;
    if (_failed) setState(() => _failed = false);
    try {
      var profile = const <String, dynamic>{};
      var asked = true;
      var badges = const <AwardedBadge>[];
      if (token != null) {
        await Future.wait([
          // Without a connection the matches of this phone are shown.
          DiscoveryApi()
              .myCricketProfile(token)
              .then<void>((value) => profile = value)
              .catchError((_) => asked = false),
          BadgeApi()
              .mine(token)
              .then<void>((value) => badges = value)
              .catchError((_) {}),
        ]);
      }
      final matches = await repo.getMatches(limit: 1 << 30);
      final teams = await repo.getTeams();
      final career = await CricketCareer.ofProfile(
        repo: repo,
        profile: profile,
        userName: app.userName,
      );
      if (!mounted) return;
      // Nobody knows yet which player this is.
      if (!career.isLinked && !asked) {
        setState(() => _failed = true);
        return;
      }
      final name = profile['name']?.toString().trim() ?? '';
      setState(() {
        _everything = CricketCalendar.of(
          career: career,
          matches: matches,
          badges: badges,
        );
        _teams = {for (final team in teams) team.id: team};
        _playerIds = career.playerIds;
        _linked = career.isLinked;
        _name = name.isEmpty ? app.userName : name;
        _username = profile['username']?.toString() ?? '';
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  CricketCalendar get _shown => _everything!.where(teamId: _teamId, won: _won);

  int get _activeWeeks => _everything!.weeks(_year, CalendarView.all).length;

  void _pickYear(int year) => setState(() {
    _year = year;
    // The last month there can be something in.
    _month = year == _today.year ? _today.month : 12;
  });

  Future<void> _open(CalendarDay? day, DateTime date) async {
    if (day == null || _view.count(day) == 0) {
      flowWarn(
        context,
        date.isAfter(_today)
            ? 'That day is still to come'
            : 'Nothing on ${DateFormat('d MMMM').format(date)}',
      );
      return;
    }
    await showCalendarDay(
      context,
      day,
      teams: _teams,
      playerIds: _playerIds,
    );
  }

  Future<void> _share() => showShareSheet(
    context,
    title: '${_name.isEmpty ? 'My' : "$_name's"} cricket in $_year',
    lines: [
      _many(_everything!.matchesIn(_year), 'match', 'matches'),
      _many(_activeWeeks, 'active week', 'active weeks'),
    ],
    link: publicLink(
      _username.isEmpty ? '/' : '/p/${Uri.encodeComponent(_username)}',
    ),
  );

  Future<void> _filters() async {
    final teams = [
      for (final id in _everything!.teamIds)
        ?_teams[id],
    ]..sort((a, b) => a.name.compareTo(b.name));
    await showFlowSheet<void>(
      context,
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          void choose(VoidCallback change) {
            setState(change);
            setSheet(() {});
          }

          Widget chips<T>(List<(String, T)> items, T on, void Function(T) set) =>
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  for (final (label, value) in items)
                    FlowChoiceChip(
                      label: label,
                      selected: value == on,
                      onTap: () => choose(() => set(value)),
                    ),
                ],
              );
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FlowSheetTitle('Filters'),
                  const FlowSectionTitle('Result'),
                  const SizedBox(height: 11),
                  chips<bool?>(
                    const [('All', null), ('Won', true), ('Lost', false)],
                    _won,
                    (value) => _won = value,
                  ),
                  if (teams.length > 1) ...[
                    const SizedBox(height: 24),
                    const FlowSectionTitle('Your team'),
                    const SizedBox(height: 11),
                    chips<String?>(
                      [
                        ('All', null),
                        for (final team in teams) (team.name, team.id),
                      ],
                      _teamId,
                      (value) => _teamId = value,
                    ),
                  ],
                  const SizedBox(height: 26),
                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static String _many(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  /// A line that fits how much was played.
  String get _line {
    final weeks = _activeWeeks;
    final first = _name.trim().split(RegExp(r'\s+')).first;
    final who = first.isEmpty ? '' : ', $first';
    final when = _year == _today.year ? 'this year' : 'in $_year';
    if (weeks == 0) return 'No cricket $when yet$who. The next match starts it.';
    final count = '${_many(weeks, 'active week', 'active weeks')} $when$who.';
    if (_year != _today.year) return count;
    return '$count ${switch (weeks) {
      < 4 => 'A good start!',
      < 12 => 'Keep it going!',
      _ => 'You play week after week. Keep it up!',
    }}';
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      backgroundColor: flowBg,
      appBar: FlowAppBar(
        title: 'ActiScore',
        actions: [
          if (_everything != null)
            Center(
              child: FlowCircleButton(
                icon: Icons.ios_share_rounded,
                tooltip: 'Share',
                onTap: _share,
              ),
            ),
        ],
      ),
      body: _failed
          ? ListView(
              padding: const EdgeInsets.fromLTRB(16, 32, 16, 32),
              children: [
                EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load your calendar',
                  body: 'Please check your connection and try again.',
                  action: FilledButton(
                    onPressed: _load,
                    child: const Text('Retry'),
                  ),
                ),
              ],
            )
          : _everything == null
          ? ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: const [FlowWaitingCards(count: 6)],
            )
          : RefreshIndicator(onRefresh: _load, child: _page()),
    ),
  );

  Widget _page() {
    final calendar = _shown;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      children: [
        const Text(
          'Your cricket calendar',
          style: TextStyle(
            fontFamily: AppFonts.display,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          _line,
          style: TextStyle(fontSize: 14, height: 1.4, color: flowMuted),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          runSpacing: 10,
          children: [_yearChip(), _switch()],
        ),
        const SizedBox(height: 14),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Expanded(
                child: _Tile(
                  icon: Icons.sports_cricket_outlined,
                  number: _everything!.matchesIn(_year),
                  label: _year == _today.year
                      ? 'Matches this year'
                      : 'Matches in $_year',
                ),
              ),
              Expanded(
                child: _Tile(
                  icon: Icons.event_available_rounded,
                  number: _activeWeeks,
                  label: 'Active weeks',
                  lit: true,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(
          _monthly ? 'Monthly overview' : 'Weekly timeline',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 13),
        _chips(),
        const SizedBox(height: 16),
        if (_monthly) ..._monthCard(calendar) else ..._weeks(calendar),
        const SizedBox(height: 18),
        _legend(),
      ],
    );
  }

  Widget _yearChip() {
    final years = _everything!.years(_today);
    return MenuAnchor(
      menuChildren: [
        for (final year in years)
          MenuItemButton(
            trailingIcon: year == _year
                ? const Icon(Icons.check_rounded, size: 18)
                : null,
            onPressed: () => _pickYear(year),
            child: Text('$year'),
          ),
      ],
      builder: (context, menu, _) => _Pill(
        label: '$_year',
        end: years.length > 1 ? Icons.expand_more_rounded : null,
        onTap: years.length > 1
            ? () => menu.isOpen ? menu.close() : menu.open()
            : null,
      ),
    );
  }

  Widget _switch() => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: flowSurface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: flowLine),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (label, monthly) in const [
          ('Weekly', false),
          ('Monthly', true),
        ])
          Semantics(
            button: true,
            selected: _monthly == monthly,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _monthly = monthly),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: _monthly == monthly ? AppColors.neon : null,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _monthly == monthly ? AppColors.onNeon : flowMuted,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _chips() {
    final filtered = (_teamId == null ? 0 : 1) + (_won == null ? 0 : 1);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        spacing: 8,
        children: [
          _Pill(
            label: filtered == 0 ? 'Filters' : 'Filters ($filtered)',
            end: Icons.expand_more_rounded,
            on: filtered > 0,
            onTap: _filters,
          ),
          for (final view in CalendarView.values)
            _Pill(
              label: view.label,
              on: view == _view,
              onTap: () => setState(() => _view = view),
            ),
        ],
      ),
    );
  }

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  Widget _weekdayRow() => Row(
    children: [
      for (final day in _weekdays)
        Expanded(
          child: Text(
            day,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: flowMuted,
            ),
          ),
        ),
    ],
  );

  /// Seven days from [monday] on; the ones that do not count are pale.
  Widget _days(
    CricketCalendar calendar,
    DateTime monday,
    bool Function(DateTime day) counts, {
    bool hideOthers = false,
  }) => Row(
    children: [
      for (var i = 0; i < 7; i++)
        Expanded(
          child: Builder(
            builder: (_) {
              final date = DateTime(monday.year, monday.month, monday.day + i);
              final here = counts(date);
              if (!here && hideOthers) return const SizedBox(height: 44);
              return _DayCell(
                date: date,
                day: here ? calendar.on(date) : null,
                view: _view,
                today: date == _today,
                pale: !here || date.isAfter(_today),
                onTap: () => _open(here ? calendar.on(date) : null, date),
              );
            },
          ),
        ),
    ],
  );

  List<Widget> _weeks(CricketCalendar calendar) {
    final weeks = calendar.weeks(_year, _view);
    if (weeks.isEmpty) return [_nothing()];
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: _weekdayRow(),
      ),
      const SizedBox(height: 12),
      for (final week in weeks)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
          decoration: _card,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: 'Week ${week.number} ',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                          children: [
                            TextSpan(
                              text: '(${_span(week.monday)})',
                              style: TextStyle(
                                fontWeight: FontWeight.w500,
                                color: flowMuted,
                              ),
                            ),
                          ],
                        ),
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _many(week.count, 'activity', 'activities'),
                      style: TextStyle(fontSize: 12.5, color: flowMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _days(calendar, week.monday, (day) => day.year == _year),
            ],
          ),
        ),
    ];
  }

  static BoxDecoration get _card => BoxDecoration(
    color: flowSurface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: flowLine),
  );

  /// "14–20 Dec", "30 Nov–6 Dec".
  static String _span(DateTime monday) {
    final sunday = DateTime(monday.year, monday.month, monday.day + 6);
    final short = DateFormat('d MMM');
    return monday.month == sunday.month
        ? '${monday.day}–${short.format(sunday)}'
        : '${short.format(monday)}–${short.format(sunday)}';
  }

  List<Widget> _monthCard(CricketCalendar calendar) {
    final first = DateTime(_year, _month);
    final last = DateTime(_year, _month + 1, 0);
    final latest = _year == _today.year ? _today.month : 12;
    final earliest = _everything!.years(_today).last;
    final canGoBack = _month > 1 || _year > earliest;
    final canGoOn = _month < latest || _year < _today.year;
    void go(int by) => setState(() {
      final to = DateTime(_year, _month + by);
      _year = to.year;
      _month = to.month;
    });
    return [
      Container(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        decoration: _card,
        child: Column(
          children: [
            Row(
              children: [
                _arrow(
                  Icons.chevron_left_rounded,
                  'Month before',
                  canGoBack ? () => go(-1) : null,
                ),
                Flexible(
                  child: Text(
                    DateFormat('MMMM y').format(first),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _arrow(
                  Icons.chevron_right_rounded,
                  'Month after',
                  canGoOn ? () => go(1) : null,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      _many(
                        calendar.countIn(_year, _month, _view),
                        'activity',
                        'activities',
                      ),
                      textAlign: TextAlign.end,
                      style: TextStyle(fontSize: 12.5, color: flowMuted),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _weekdayRow(),
            const SizedBox(height: 4),
            for (
              var monday = mondayOf(first);
              !monday.isAfter(last);
              monday = DateTime(monday.year, monday.month, monday.day + 7)
            )
              _days(
                calendar,
                monday,
                (day) => day.month == _month,
                hideOthers: true,
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      Text(
        'Tap a date to see what happened.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, color: flowMuted),
      ),
    ];
  }

  Widget _arrow(IconData icon, String hint, VoidCallback? onTap) => IconButton(
    tooltip: hint,
    onPressed: onTap,
    icon: Icon(icon, size: 24),
  );

  Widget _nothing() {
    final never = !_linked || _everything!.isEmpty;
    return EmptyState(
      icon: Icons.event_busy_outlined,
      title: never ? 'No matches yet' : 'Nothing here',
      body: !never
          ? 'No day of $_year fits what you chose.'
          : _linked
          ? 'Your first scored match fills the calendar.'
          : 'Join a team with your account. Every match you play then shows '
                'up here by itself.',
    );
  }

  Widget _legend() {
    final rows = switch (_view) {
      CalendarView.runs => [('45', null, 'Runs you made that day')],
      CalendarView.wickets => [('3', null, 'Wickets you took that day')],
      CalendarView.badges => [
        ('', Icons.military_tech_outlined, 'You earned a badge'),
      ],
      CalendarView.matches => [
        ('', Icons.sports_cricket_outlined, 'You played a match'),
      ],
      CalendarView.trophies => [
        ('', Icons.emoji_events_outlined, '25 runs or 2 wickets in a match'),
      ],
      CalendarView.all => [
        ('', Icons.sports_cricket_outlined, 'You played a match'),
        ('', Icons.emoji_events_outlined, '25 runs or 2 wickets in a match'),
        ('', Icons.military_tech_outlined, 'You earned a badge'),
      ],
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      decoration: _card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'What the icons mean',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          for (final (text, icon, meaning) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  _Mark(text: text, icon: icon),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(meaning, style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.number,
    required this.label,
    this.lit = false,
  });

  final IconData icon;
  final int number;
  final String label;
  final bool lit;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 14, 12, 13),
    decoration: BoxDecoration(
      color: flowSurface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: flowLine),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: lit ? AppColors.neon : null,
                border: Border.all(color: lit ? AppColors.neon : flowMuted),
              ),
              child: Icon(
                icon,
                size: 18,
                color: lit ? AppColors.onNeon : flowText,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: FittedBox(
                child: Text(
                  '$number',
                  style: const TextStyle(
                    fontFamily: AppFonts.display,
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text(label, style: TextStyle(fontSize: 12.5, color: flowMuted)),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, this.end, this.onTap, this.on = false});

  final String label;
  final IconData? end;
  final VoidCallback? onTap;
  final bool on;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    selected: on,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(
          color: on ? AppColors.neonSoft : flowSurface,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: on ? flowTeal : flowLine),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                color: flowText,
              ),
            ),
            if (end != null) ...[
              const SizedBox(width: 5),
              Icon(end, size: 17, color: flowText),
            ],
          ],
        ),
      ),
    ),
  );
}

/// The round sign on a day with cricket.
class _Mark extends StatelessWidget {
  const _Mark({this.text = '', this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: AppColors.neonSoft,
      border: Border.all(color: flowTeal),
    ),
    child: icon != null
        ? Icon(icon, size: 17, color: flowText)
        : FittedBox(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
  );
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.day,
    required this.view,
    required this.today,
    required this.pale,
    required this.onTap,
  });

  final DateTime date;
  final CalendarDay? day;
  final CalendarView view;
  final bool today;
  final bool pale;
  final VoidCallback onTap;

  Widget? _mark(CalendarDay day) => switch (view) {
    CalendarView.runs => _Mark(text: '${day.runs}'),
    CalendarView.wickets => _Mark(text: '${day.wickets}'),
    CalendarView.badges => const _Mark(icon: Icons.military_tech_outlined),
    CalendarView.trophies => const _Mark(icon: Icons.emoji_events_outlined),
    CalendarView.matches => const _Mark(icon: Icons.sports_cricket_outlined),
    CalendarView.all => _Mark(
      icon: day.hasTrophy
          ? Icons.emoji_events_outlined
          : day.badges.isNotEmpty
          ? Icons.military_tech_outlined
          : Icons.sports_cricket_outlined,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final count = view.count(day);
    return Semantics(
      button: true,
      label:
          '${DateFormat('d MMMM').format(date)}'
          '${count == 0 ? '' : ', $count ${count == 1 ? 'activity' : 'activities'}'}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: MediaQuery.withNoTextScaling(
              child: count == 0
                  ? Text(
                      '${date.day}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: today ? FontWeight.w800 : FontWeight.w500,
                        color: today
                            ? flowTeal
                            : flowMuted.withValues(alpha: pale ? 0.45 : 1),
                      ),
                    )
                  : Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _mark(day!)!,
                        if (count > 1)
                          Positioned(
                            top: -5,
                            right: -7,
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 16),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.neon,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Text(
                                '$count',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.onNeon,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
