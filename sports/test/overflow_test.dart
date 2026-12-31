import 'package:actiscore/data/social_store.dart';
import 'package:actiscore/domain/scoring_engine.dart';
import 'package:actiscore/ui/community_posts_screen.dart';
import 'package:actiscore/ui/partnership_section.dart';
import 'package:actiscore/ui/team_detail_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A short screen with the keyboard open. It is wide on purpose: the test font
/// is much wider than the real one, and only height is under test. Flutter reports a RenderFlex overflow
/// as a test failure, so pumping the widget is the check.
Future<void> _pumpSmall(
  WidgetTester tester,
  Widget child, {
  double keyboard = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 480);
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(),
      home: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Align(alignment: Alignment.bottomCenter, child: child),
      ),
    ),
  );
  await tester.pump();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('player form scrolls above the keyboard', (tester) async {
    await _pumpSmall(
      tester,
      const PlayerEditorSheet(teamId: 't1'),
      keyboard: 260,
    );
  });

  testWidgets('post form scrolls above the keyboard', (tester) async {
    await _pumpSmall(
      tester,
      const ComposeSheet(kind: PostKind.looking, author: 'Me'),
      keyboard: 260,
    );
  });

  testWidgets('empty state fits a short area', (tester) async {
    await _pumpSmall(
      tester,
      const SizedBox(
        height: 120,
        child: EmptyState(
          icon: Icons.search,
          title: 'No players found',
          body: 'Try a name, team, role or city.',
        ),
      ),
    );
  });

  testWidgets('partnership section shows both batters', (tester) async {
    final stand = Partnership(wicket: 1, startScore: 0)
      ..batterIds.addAll(['a', 'b'])
      ..batterRuns.addAll({'a': 30, 'b': 12})
      ..batterBalls.addAll({'a': 20, 'b': 11})
      ..runs = 45
      ..balls = 30;
    await _pumpSmall(
      tester,
      PartnershipSection(
        partnerships: [stand],
        nameOf: (id) => id == 'a' ? 'A very long batter name indeed' : 'Rohit',
      ),
    );
    expect(find.text('1st wicket'), findsOneWidget);
    expect(find.text('45 (30)'), findsOneWidget);
    expect(find.text('30 (20)'), findsOneWidget);
    expect(find.text('Rohit'), findsOneWidget);
    expect(find.text('RR 9.00 · Extras 3'), findsOneWidget);
  });
}
