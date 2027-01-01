import 'badge_api.dart';
import 'cricket_career.dart';
import 'models.dart';

/// A match somebody played in, with what they did in it.
class CalendarMatch {
  const CalendarMatch({
    required this.match,
    required this.date,
    required this.teamId,
    this.won,
    this.runs,
    this.balls = 0,
    this.notOut = false,
    this.wickets,
    this.conceded = 0,
  });

  final Match match;

  /// The day, without a time.
  final DateTime date;

  /// The team they played for.
  final String teamId;

  /// Null while there is no winner.
  final bool? won;

  /// Null: did not bat.
  final int? runs;
  final int balls;
  final bool notOut;

  /// Null: did not bowl.
  final int? wickets;
  final int conceded;

  String get opponentId =>
      match.teamAId == teamId ? match.teamBId : match.teamAId;

  /// The same innings and spells that are framed in the Trophies of a profile.
  bool get isTrophy => (runs ?? 0) >= 25 || (wickets ?? 0) >= 2;

  /// "45* (30)".
  String get battingText => '$runs${notOut ? '*' : ''} ($balls)';

  /// "2/18".
  String get bowlingText => '$wickets/$conceded';
}

/// One day with cricket on it.
class CalendarDay {
  const CalendarDay(this.date, this.matches, this.badges);

  final DateTime date;
  final List<CalendarMatch> matches;
  final List<AwardedBadge> badges;

  int get runs => matches.fold(0, (sum, match) => sum + (match.runs ?? 0));
  int get wickets =>
      matches.fold(0, (sum, match) => sum + (match.wickets ?? 0));
  bool get hasTrophy => matches.any((match) => match.isTrophy);
}

/// What the calendar shows.
enum CalendarView {
  all('All'),
  matches('Matches played'),
  runs('Runs'),
  wickets('Wickets'),
  badges('Badges'),
  trophies('Trophies');

  const CalendarView(this.label);

  final String label;

  /// How many things of this kind [day] has.
  int count(CalendarDay? day) {
    if (day == null) return 0;
    int of(bool Function(CalendarMatch match) test) =>
        day.matches.where(test).length;
    return switch (this) {
      all => day.matches.length + day.badges.length,
      matches => day.matches.length,
      runs => of((match) => (match.runs ?? 0) > 0),
      wickets => of((match) => (match.wickets ?? 0) > 0),
      badges => day.badges.length,
      trophies => of((match) => match.isTrophy),
    };
  }
}

/// Seven days from a Monday on.
typedef CalendarWeek = ({DateTime monday, int number, int count});

DateTime _dayOf(DateTime at) {
  final local = at.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime mondayOf(DateTime day) =>
    DateTime(day.year, day.month, day.day - day.weekday + 1);

/// The number of the week that starts on [monday]: week 1 has the year's first
/// Thursday.
int weekNumber(DateTime monday) {
  final thursday = DateTime.utc(monday.year, monday.month, monday.day + 3);
  return thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7 + 1;
}

/// Every match and badge of one person, day by day.
class CricketCalendar {
  CricketCalendar._(this._matches, this._badges) {
    final matches = <DateTime, List<CalendarMatch>>{};
    for (final match in _matches) {
      (matches[match.date] ??= []).add(match);
    }
    final badges = <DateTime, List<AwardedBadge>>{};
    for (final badge in _badges) {
      if (badge.earnedDate case final at?) {
        (badges[_dayOf(at)] ??= []).add(badge);
      }
    }
    for (final date in {...matches.keys, ...badges.keys}) {
      _days[date] = CalendarDay(
        date,
        matches[date] ?? const [],
        badges[date] ?? const [],
      );
    }
  }

  /// Matches that have not begun are left out.
  factory CricketCalendar.of({
    required CricketCareer career,
    required List<Match> matches,
    List<AwardedBadge> badges = const [],
  }) {
    final batted = <String, List<CareerInnings>>{};
    for (final innings in career.recent) {
      (batted[innings.matchId] ??= []).add(innings);
    }
    final bowled = <String, List<BowlingInnings>>{};
    for (final innings in career.bowling.recent) {
      (bowled[innings.matchId] ??= []).add(innings);
    }
    return CricketCalendar._([
      for (final match in matches)
        if (career.teamOf[match.id] case final team?)
          if (match.createdAt case final at?
              when match.status != MatchStatus.setup && at.year > 2000)
            CalendarMatch(
              match: match,
              date: _dayOf(at),
              teamId: team,
              won: switch (career.winners[match.id]) {
                null => null,
                final winner => winner == team,
              },
              runs: batted[match.id]?.fold(0, (sum, it) => sum! + it.runs),
              balls:
                  batted[match.id]?.fold(0, (sum, it) => sum! + it.balls) ?? 0,
              notOut: batted[match.id]?.every((it) => !it.isOut) ?? false,
              wickets: bowled[match.id]?.fold(
                0,
                (sum, it) => sum! + it.wickets,
              ),
              conceded:
                  bowled[match.id]?.fold(0, (sum, it) => sum! + it.runs) ?? 0,
            ),
    ], badges);
  }

  final List<CalendarMatch> _matches;
  final List<AwardedBadge> _badges;
  final Map<DateTime, CalendarDay> _days = {};

  bool get isEmpty => _days.isEmpty;

  /// The teams they played for.
  Set<String> get teamIds => {for (final match in _matches) match.teamId};

  /// Only the matches for [teamId], or only won or lost ones, and the badges
  /// of those matches.
  CricketCalendar where({String? teamId, bool? won}) {
    if (teamId == null && won == null) return this;
    final matches = [
      for (final match in _matches)
        if ((teamId == null || match.teamId == teamId) &&
            (won == null || match.won == won))
          match,
    ];
    final ids = {for (final match in matches) match.match.id};
    return CricketCalendar._(matches, [
      for (final badge in _badges)
        if (ids.contains(badge.matchId)) badge,
    ]);
  }

  CalendarDay? on(DateTime day) => _days[DateTime(day.year, day.month, day.day)];

  /// The newest first, and always this year.
  List<int> years(DateTime today) =>
      {today.year, for (final day in _days.keys) day.year}.toList()
        ..sort((a, b) => b.compareTo(a));

  int matchesIn(int year) =>
      _matches.where((match) => match.date.year == year).length;

  /// The weeks of [year] with something of [view], the newest first. Days of
  /// another year do not count.
  List<CalendarWeek> weeks(int year, CalendarView view) {
    final counts = <DateTime, int>{};
    for (final day in _days.values) {
      final count = view.count(day);
      if (day.date.year != year || count == 0) continue;
      final monday = mondayOf(day.date);
      counts[monday] = (counts[monday] ?? 0) + count;
    }
    return [
      for (final MapEntry(key: monday, value: count) in counts.entries)
        (monday: monday, number: weekNumber(monday), count: count),
    ]..sort((a, b) => b.monday.compareTo(a.monday));
  }

  int countIn(int year, int month, CalendarView view) => [
    for (final day in _days.values)
      if (day.date.year == year && day.date.month == month) view.count(day),
  ].fold(0, (sum, count) => sum + count);
}
