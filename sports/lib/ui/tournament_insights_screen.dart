import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/friendly_error.dart';
import '../data/organiser_api.dart';
import 'dropdown_scroll.dart';
import 'match_center_screen.dart';
import 'theme.dart';
import 'widgets.dart';

// Told apart by people with every kind of colour vision on the app's cards.
const _viewsColor = Color(0xFF3987E5);
const _followersColor = Color(0xFF199E70);

final _number = NumberFormat.decimalPattern('en_IN');

/// How the tournament is doing; only its organiser gets here.
class TournamentInsightsScreen extends StatefulWidget {
  const TournamentInsightsScreen({
    super.key,
    required this.tournamentId,
    required this.tournamentName,
    this.api = const OrganiserApi(),
  });

  final String tournamentId;
  final String tournamentName;
  final OrganiserApi api;

  @override
  State<TournamentInsightsScreen> createState() =>
      _TournamentInsightsScreenState();
}

class _TournamentInsightsScreenState extends State<TournamentInsightsScreen> {
  TournamentInsights? _insights;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final insights = await widget.api.insights(widget.tournamentId);
      if (mounted) setState(() => _insights = insights);
    } catch (error) {
      if (mounted && _insights == null) {
        setState(
          () => _error = friendlyError(error, 'Could not load the insights.'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final insights = _insights;
    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: SafeArea(
        top: false,
        child: insights != null
            ? RefreshIndicator(onRefresh: _load, child: _page(insights))
            : _error != null
            ? EmptyState(
                icon: Icons.insights_rounded,
                title: 'Could not load the insights',
                body: _error!,
                action: FilledButton(
                  onPressed: _load,
                  child: const Text('Retry'),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
      ),
    );
  }

  Widget _page(TournamentInsights data) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
    children: [
      Text(widget.tournamentName, style: AppText.headlineMd),
      const SizedBox(height: 4),
      Text(
        'Updated ${DateFormat('d MMM, h:mm a').format(data.updatedAt)}',
        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          _Total(label: 'Views', value: data.views),
          const SizedBox(width: 8),
          _Total(label: 'Followers', value: data.followers),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          _Total(label: 'Message requests', value: data.enquiries),
          const SizedBox(width: 8),
          _Total(label: 'Photos', value: data.photos),
        ],
      ),
      const SizedBox(height: 14),
      _DayChart(
        title: 'Views per day',
        hint: 'Last 30 days. Each person counts once a day.',
        unit: ('view', 'views'),
        color: _viewsColor,
        days: [for (final day in data.days) (day.date, day.views)],
      ),
      const SizedBox(height: 14),
      _DayChart(
        title: 'New followers per day',
        hint: 'Last 30 days',
        unit: ('follower', 'followers'),
        color: _followersColor,
        days: [for (final day in data.days) (day.date, day.followers)],
      ),
      const SizedBox(height: 14),
      _topMatches(data),
      const SizedBox(height: 14),
      _registrations(data),
    ],
  );

  Widget _topMatches(TournamentInsights data) {
    final most = data.topMatches.fold(1, (most, m) => max(most, m.views));
    return _Card(
      title: 'Most viewed matches',
      child: data.topMatches.isEmpty
          ? const _Nothing('No match has been opened yet.')
          : Column(
              children: [
                for (final match in data.topMatches)
                  InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => MatchCenterScreen(matchId: match.id),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  match.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                _number.format(match.views),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          FractionallySizedBox(
                            widthFactor: match.views / most,
                            child: Container(
                              height: 6,
                              decoration: const BoxDecoration(
                                color: _viewsColor,
                                borderRadius: BorderRadius.horizontal(
                                  right: Radius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _registrations(TournamentInsights data) => _Card(
    title: 'Team entries',
    child: Column(
      children: [
        for (final (icon, color, label, count) in [
          (Icons.check_circle_rounded, AppColors.green, 'Approved', data.approved),
          (Icons.schedule_rounded, AppColors.amber, 'Waiting', data.waiting),
          (Icons.cancel_rounded, AppColors.red, 'Rejected', data.rejected),
          (Icons.undo_rounded, AppColors.grey, 'Withdrawn', data.withdrawn),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(label, style: const TextStyle(fontSize: 13)),
                ),
                Text(
                  _number.format(count),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.hint});

  final String title;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.iosCard,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint!,
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
          const SizedBox(height: 14),
          child,
        ],
      ),
    ),
  );
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: AppColors.textMuted),
    ),
  );
}

class _Total extends StatelessWidget {
  const _Total({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.iosCard,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const SizedBox(height: 4),
          // A big number gets smaller, but the box stays as high as the next.
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(22) * 1.35,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _number.format(value),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One number a day as thin columns; touching a column tells its day and
/// value, and the list below has them all.
class _DayChart extends StatelessWidget {
  const _DayChart({
    required this.title,
    required this.hint,
    required this.unit,
    required this.color,
    required this.days,
  });

  final String title;
  final String hint;

  /// For one and for more than one.
  final (String, String) unit;
  final Color color;
  final List<(DateTime, int)> days;

  static final _day = DateFormat('d MMM');

  String _value(int count) =>
      '${_number.format(count)} ${count == 1 ? unit.$1 : unit.$2}';

  /// A round number of steps that leaves room above the highest column.
  static int _step(int highest) {
    var step = 1;
    for (var i = 0; step * 3 < highest; i++) {
      step = const [1, 2, 5][i % 3] * pow(10, i ~/ 3).toInt();
    }
    return step;
  }

  @override
  Widget build(BuildContext context) {
    final highest = days.fold(0, (most, day) => max(most, day.$2));
    if (highest == 0) {
      return _Card(
        title: title,
        hint: hint,
        child: const _Nothing('Nothing yet.'),
      );
    }
    final step = _step(highest);
    final top = (highest / step).ceil() * step;
    final small = TextStyle(fontSize: 10.5, color: AppColors.textMuted);
    return _Card(
      title: title,
      hint: hint,
      child: Column(
        children: [
          SizedBox(
            height: 150,
            child: Semantics(
              label: '$title. Most on one day: ${_value(highest)}.',
              child: BarChart(
                duration: Duration.zero,
                BarChartData(
                  maxY: top.toDouble(),
                  alignment: BarChartAlignment.spaceBetween,
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    horizontalInterval: step.toDouble(),
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: AppColors.iosHairline,
                      strokeWidth: 1,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 38,
                        interval: step.toDouble(),
                        getTitlesWidget: (value, meta) => SideTitleWidget(
                          meta: meta,
                          child: Text(
                            NumberFormat.compact().format(value),
                            style: small,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          // Four dates fit on the narrowest phone, fewer with
                          // bigger text.
                          final apart =
                              MediaQuery.textScalerOf(context).scale(10) > 11.5
                              ? 14
                              : 9;
                          if ((days.length - 1 - index) % apart != 0) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            meta: meta,
                            fitInside: SideTitleFitInsideData.fromTitleMeta(
                              meta,
                              distanceFromEdge: 0,
                            ),
                            child: Text(_day.format(days[index].$1), style: small),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    // The whole height of a day can be touched.
                    allowTouchBarBackDraw: true,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => AppColors.iosCardElevated,
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipItem: (group, _, _, _) => BarTooltipItem(
                        '${_value(days[group.x].$2)}\n',
                        TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                        children: [
                          TextSpan(text: _day.format(days[group.x].$1), style: small),
                        ],
                      ),
                    ),
                  ),
                  barGroups: [
                    for (final (i, day) in days.indexed)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: day.$2.toDouble(),
                            width: 6,
                            color: color,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                            backDrawRodData: BackgroundBarChartRodData(
                              show: true,
                              toY: top.toDouble(),
                              color: Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ScrollsUpWhenOpened(
              builder: (onExpansionChanged) => ExpansionTile(
                onExpansionChanged: onExpansionChanged,
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Day by day',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
                children: [
                  for (final (date, count) in days.reversed)
                    if (count > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _day.format(date),
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              _number.format(count),
                              style: const TextStyle(
                                fontSize: 13,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
