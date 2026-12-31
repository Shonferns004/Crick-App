import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/highlight_api.dart';
import 'theme.dart';

/// "Starts at" and "Ends at" of a clip: a line with two handles, and a card
/// for each time. The times are seconds, counted from wherever the owner of
/// this widget counts them.
class ClipTimes extends StatelessWidget {
  const ClipTimes({
    super.key,
    required this.start,
    required this.end,
    required this.from,
    required this.to,
    required this.onChanged,
    required this.timeOf,
    this.noteOf,
    this.lowest = 0,
    this.latestStart,
    this.ball,
    this.onPickStart,
    this.onPickEnd,
    this.canType = false,
  }) : assert(from < to);

  final int start;
  final int end;

  /// The part of the video that the line shows.
  final int from;
  final int to;
  final void Function(int start, int end) onChanged;

  /// How a second is written, such as 12:45.
  final String Function(int second) timeOf;
  final String Function(int second)? noteOf;

  /// Nothing starts before this second.
  final int lowest;

  /// Nor after this one, when there is one.
  final int? latestStart;

  /// Where the ball was entered.
  final int? ball;

  /// "Use this moment" of the video that is playing.
  final VoidCallback? onPickStart;
  final VoidCallback? onPickEnd;

  /// Lets people write a time after a tap on it.
  final bool canType;

  static const shortest = 3;
  static const longest = 300;

  /// Moves the start; the end only follows when it would come too early or too
  /// late.
  void _moveStart(int to) {
    final at = to.clamp(lowest, math.max<int>(lowest, latestStart ?? to));
    onChanged(at, end.clamp(at + shortest, at + longest));
  }

  void _moveEnd(int to) {
    final at = math.max<int>(to, lowest + shortest);
    var first = start.clamp(math.max<int>(lowest, at - longest), at - shortest);
    if (latestStart case final last? when first > last) first = last;
    onChanged(first, at);
  }

  Future<void> _type(BuildContext context, String title, int now, bool isStart) async {
    final typed = await showDialog<int>(
      context: context,
      builder: (_) => _TypeTime(title: title, now: timeOf(now)),
    );
    if (typed != null) isStart ? _moveStart(typed) : _moveEnd(typed);
  }

  @override
  Widget build(BuildContext context) {
    Widget card(String title, Color color, int at, bool isStart) => _TimeCard(
      title: title,
      color: color,
      time: timeOf(at),
      note: noteOf?.call(at),
      onStep: (step) => isStart ? _moveStart(at + step) : _moveEnd(at + step),
      onPick: isStart ? onPickStart : onPickEnd,
      onType: canType ? () => _type(context, title, at, isStart) : null,
    );
    final first = card('Starts at', AppColors.green, start, true);
    final last = card('Ends at', AppColors.red, end, false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Line(
          start: start,
          end: end,
          from: from,
          to: to,
          ball: ball,
          timeOf: timeOf,
          onChanged: (a, b) => a != start ? _moveStart(a) : _moveEnd(b),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            final wide =
                box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 270;
            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [first, const SizedBox(height: 10), last],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: first),
                  const SizedBox(width: 10),
                  Expanded(child: last),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.start,
    required this.end,
    required this.from,
    required this.to,
    required this.ball,
    required this.timeOf,
    required this.onChanged,
  });

  final int start;
  final int end;
  final int from;
  final int to;
  final int? ball;
  final String Function(int) timeOf;
  final void Function(int start, int end) onChanged;

  @override
  Widget build(BuildContext context) {
    const side = 22.0;
    final small = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: AppColors.textMuted,
    );
    double place(int second) =>
        ((second - from) / (to - from)).clamp(0.0, 1.0) * 2 - 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
      decoration: BoxDecoration(
        color: AppColors.iosCardElevated,
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.tealSoft,
              borderRadius: BorderRadius.circular(AppRadii.full),
            ),
            child: Text(
              '${end - start} s clip',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.teal,
              ),
            ),
          ),
          SizedBox(
            height: 46,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (ball case final at?)
                  Positioned.fill(
                    left: side,
                    right: side,
                    child: Align(
                      alignment: Alignment(place(at), 0),
                      child: Container(
                        width: 3,
                        height: 30,
                        decoration: BoxDecoration(
                          color: AppColors.amber,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 8,
                    activeTrackColor: AppColors.teal,
                    inactiveTrackColor: AppColors.iosHairline,
                    activeTickMarkColor: Colors.transparent,
                    inactiveTickMarkColor: Colors.transparent,
                    thumbColor: AppColors.teal,
                    overlayColor: AppColors.teal.withValues(alpha: 0.14),
                    rangeThumbShape: const RoundRangeSliderThumbShape(
                      enabledThumbRadius: 11,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: side,
                    ),
                    showValueIndicator: ShowValueIndicator.onDrag,
                  ),
                  child: RangeSlider(
                    min: from.toDouble(),
                    max: to.toDouble(),
                    divisions: to - from,
                    values: RangeValues(
                      start.clamp(from, to).toDouble(),
                      end.clamp(from, to).toDouble(),
                    ),
                    labels: RangeLabels(timeOf(start), timeOf(end)),
                    semanticFormatterCallback: (value) => timeOf(value.round()),
                    onChanged: (range) {
                      final a = range.start.round();
                      final b = range.end.round();
                      // A handle that waits at the end of the line stays put.
                      final startMoved = a != start.clamp(from, to);
                      final endMoved = b != end.clamp(from, to);
                      if (startMoved || endMoved) {
                        onChanged(startMoved ? a : start, endMoved ? b : end);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Text(timeOf(from), style: small),
                Expanded(
                  child: ball == null
                      ? const SizedBox.shrink()
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 3,
                              height: 11,
                              color: AppColors.amber,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Ball entered',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: small,
                              ),
                            ),
                          ],
                        ),
                ),
                Text(timeOf(to), style: small),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TimeCard extends StatelessWidget {
  const _TimeCard({
    required this.title,
    required this.color,
    required this.time,
    required this.note,
    required this.onStep,
    required this.onPick,
    required this.onType,
  });

  final String title;
  final Color color;
  final String time;
  final String? note;
  final ValueChanged<int> onStep;
  final VoidCallback? onPick;
  final VoidCallback? onType;

  @override
  Widget build(BuildContext context) {
    final start = title.startsWith('S');
    Widget step(int by) => Expanded(
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 38),
          padding: EdgeInsets.zero,
          backgroundColor: AppColors.iosCard,
          foregroundColor: AppColors.textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
          ),
        ),
        onPressed: () => onStep(by),
        child: Text(
          '${by > 0 ? '+' : '−'}${by.abs()}',
          semanticsLabel:
              '$title ${by.abs()} seconds ${by > 0 ? 'later' : 'earlier'}',
          maxLines: 1,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.iosCardElevated,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.iosHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                start ? Icons.play_circle_rounded : Icons.stop_circle_rounded,
                size: 17,
                color: color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onType,
            child: Row(
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      time,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 27,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                if (onType != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.edit_rounded,
                    size: 14,
                    color: AppColors.textMuted,
                    semanticLabel: 'Write the time',
                  ),
                ],
              ],
            ),
          ),
          if (note case final text?)
            Text(
              text,
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              step(-5),
              const SizedBox(width: 5),
              step(-1),
              const SizedBox(width: 5),
              step(1),
              const SizedBox(width: 5),
              step(5),
            ],
          ),
          if (onPick != null) ...[
            const SizedBox(height: 8),
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: onPick,
              child: Text(
                start ? 'Start here' : 'End here',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TypeTime extends StatefulWidget {
  const _TypeTime({required this.title, required this.now});

  final String title;
  final String now;

  @override
  State<_TypeTime> createState() => _TypeTimeState();
}

class _TypeTimeState extends State<_TypeTime> {
  late final _text = TextEditingController(text: widget.now)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.now.length);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final at = parseClipTime(_text.text);
    if (at != null) return Navigator.pop(context, at);
    setState(
      () => _error = 'Write it as minutes:seconds, for example 12:45.',
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _text,
      autofocus: true,
      keyboardType: TextInputType.datetime,
      onChanged: (_) => setState(() => _error = null),
      onSubmitted: (_) => _done(),
      decoration: InputDecoration(
        hintText: '12:45',
        errorText: _error,
        errorMaxLines: 3,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('Set')),
    ],
  );
}
