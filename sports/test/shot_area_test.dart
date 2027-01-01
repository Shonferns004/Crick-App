import 'dart:math' as math;

import 'package:actiscore/data/match_details.dart';
import 'package:actiscore/ui/shot_area_sheet.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_server.dart';

/// The wheel that asks where a four, a six or a catch went.
void main() {
  setUpAll(loadAppFonts);

  final wheel = find.byKey(const Key('wagon-wheel'));

  /// Opens the sheet; the list gets its answers.
  Future<List<ShotChoice?>> open(
    WidgetTester t, {
    int? runs = 4,
    bool leftHanded = false,
    Size size = const Size(393, 852),
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    final answers = <ShotChoice?>[];
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(
                await chooseShotArea(
                  context,
                  wheelRuns: false,
                  runs: runs,
                  leftHanded: leftHanded,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    return answers;
  }

  /// A point [far] (a part of the radius) from the batter, [degrees] clockwise
  /// from straight behind.
  Offset at(WidgetTester t, double degrees, [double far = 0.6]) =>
      t.getCenter(wheel) +
      Offset.fromDirection((degrees - 90) * math.pi / 180, t.getSize(wheel).width / 2 * far);

  testWidgets('the line turns with the finger and counts when let go', (t) async {
    final answers = await open(t, runs: 6);
    final lines = find.descendant(of: wheel, matching: find.byType(CustomPaint)).last;
    const red = Color(0xFFE0281E);
    expect(lines, isNot(paints..line(color: red)));

    final finger = await t.startGesture(at(t, 20));
    Future<void> shows(double degrees) async {
      await t.pump();
      final side = t.getSize(wheel).width;
      final center = Offset(side / 2, side / 2);
      // Always out to the rope, however near the finger is.
      final end = center + Offset.fromDirection((degrees - 90) * math.pi / 180, side / 2 * 0.88);
      expect(
        lines,
        paints..something((method, args) {
          if (method != #drawLine) return false;
          expect((args[1] as Offset).dx, moreOrLessEquals(end.dx, epsilon: 0.5));
          expect((args[1] as Offset).dy, moreOrLessEquals(end.dy, epsilon: 0.5));
          expect((args[2] as Paint).color, isSameColorAs(red));
          return true;
        }),
      );
    }

    await shows(20);
    for (final degrees in [70.0, 140.0, 200.0, 290.0]) {
      await finger.moveTo(at(t, degrees, 0.3));
      await shows(degrees);
    }
    // Also outside the ground, and a long way down: the sheet stays.
    await finger.moveTo(at(t, 170, 1.4));
    await shows(170);
    expect(answers, isEmpty);

    await finger.up();
    await t.pump(const Duration(milliseconds: 200));
    expect(wheel, findsOneWidget, reason: 'it shows for a moment what was chosen');
    await t.pumpAndSettle();
    expect(wheel, findsNothing);
    expect(answers.single!.area, ShotArea.longOn);
  });

  for (final leftHanded in [false, true]) {
    testWidgets('every area answers its name, ${leftHanded ? 'left' : 'right'}-handed', (t) async {
      const clockwise = [
        ShotArea.deepFineLeg,
        ShotArea.deepSquareLeg,
        ShotArea.deepMidWicket,
        ShotArea.longOn,
        ShotArea.longOff,
        ShotArea.deepCover,
        ShotArea.deepPoint,
        ShotArea.thirdMan,
      ];
      for (final (i, area) in clockwise.indexed) {
        final answers = await open(t, leftHanded: leftHanded);
        final degrees = i * 45 + 22.5;
        await t.tapAt(at(t, leftHanded ? 360 - degrees : degrees));
        await t.pumpAndSettle();
        expect(answers.single!.area, area);
      }
    });
  }

  testWidgets('letting go on the batter, or beside the ground, chooses nothing', (t) async {
    final answers = await open(t);
    final finger = await t.startGesture(at(t, 100));
    await finger.moveTo(t.getCenter(wheel));
    await finger.up();
    await t.pumpAndSettle();
    await t.tapAt(t.getTopLeft(wheel) + const Offset(6, 6));
    await t.pumpAndSettle();
    expect(wheel, findsOneWidget);
    expect(answers, isEmpty);

    // A second finger does not take the line over.
    final first = await t.startGesture(at(t, 100), pointer: 7);
    final second = await t.startGesture(at(t, 250), pointer: 8);
    await second.up();
    await t.pump(const Duration(milliseconds: 500));
    expect(answers, isEmpty);
    await first.up();
    await t.pumpAndSettle();
    expect(answers.single!.area, ShotArea.deepMidWicket);
  });

  testWidgets('a screen reader chooses by name', (t) async {
    final handle = t.ensureSemantics();
    final answers = await open(t, leftHanded: true);
    for (final area in ShotArea.values) {
      expect(find.semantics.byLabel(area.label), findsOne);
    }
    t.semantics.tap(find.semantics.byLabel('Deep cover'));
    await t.pumpAndSettle();
    expect(answers.single!.area, ShotArea.deepCover);
    handle.dispose();
  });

  testWidgets('it fits on small phones', (t) async {
    for (final size in const [Size(320, 568), Size(360, 640), Size(800, 360)]) {
      await open(t, size: size);
      expect(t.takeException(), isNull, reason: '$size');
      expect(t.getSize(wheel).width, lessThanOrEqualTo(340));
      Navigator.of(t.element(wheel)).pop();
      await t.pumpAndSettle();
    }
  });
}
