import 'package:cricket_app/ui/floating_tab_bar.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpBar(
  WidgetTester tester, {
  double width = 390,
  bool compact = false,
  int index = 0,
  ValueChanged<int>? onSelect,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(),
      home: Scaffold(
        body: Stack(
          children: [
            FloatingTabBar(
              index: index,
              compact: compact,
              onSelect: onSelect ?? (_) {},
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _bar() => find.byWidgetPredicate(
  (w) =>
      w is AnimatedContainer &&
      w.decoration is BoxDecoration &&
      (w.decoration as BoxDecoration).color == FloatingTabBar.barColor,
);

AnimatedOpacity _labelOpacity(WidgetTester tester, String label) {
  final finder = find
      .ancestor(of: find.text(label), matching: find.byType(AnimatedOpacity))
      .first;
  return tester.widget<AnimatedOpacity>(finder);
}

void main() {
  testWidgets('shows an icon and label for all five tabs', (tester) async {
    await _pumpBar(tester);

    expect(tester.takeException(), isNull);
    for (final tab in kFloatingTabs) {
      expect(find.text(tab.label), findsOneWidget, reason: tab.label);
    }
  });

  testWidgets('watch sits in the centre and cricket is second', (tester) async {
    await _pumpBar(tester);

    expect(kFloatingTabs[1].label, 'Cricket');
    expect(kFloatingTabs[2].label, 'Watch');

    double x(String label) => tester.getCenter(find.text(label)).dx;
    expect(x('Home'), lessThan(x('Cricket')));
    expect(x('Cricket'), lessThan(x('Watch')));
    expect(x('Watch'), lessThan(x('Community')));
    expect(x('Community'), lessThan(x('Store')));
    expect((x('Watch') - 195).abs(), lessThan(8));
  });

  testWidgets('compact mode collapses labels and shrinks the bar', (
    tester,
  ) async {
    await _pumpBar(tester);
    final expandedHeight = tester.getSize(_bar()).height;
    expect(_labelOpacity(tester, 'Watch').opacity, 1);

    await _pumpBar(tester, compact: true);
    await tester.pump(const Duration(milliseconds: 400));

    expect(_labelOpacity(tester, 'Watch').opacity, 0);
    final compactHeight = tester.getSize(_bar()).height;
    expect(compactHeight, lessThan(expandedHeight));
  });

  testWidgets('labels fade back in with a smooth curve', (tester) async {
    await _pumpBar(tester, compact: true);
    expect(_labelOpacity(tester, 'Watch').opacity, 0);

    await _pumpBar(tester, compact: false);
    await tester.pump(const Duration(milliseconds: 250));

    expect(_labelOpacity(tester, 'Watch').opacity, 1);
  });

  testWidgets('tapping a tab reports the index', (tester) async {
    var selected = -1;
    await _pumpBar(tester, onSelect: (i) => selected = i);

    await tester.tap(
      find
          .ancestor(of: find.text('Cricket'), matching: find.byType(InkWell))
          .first,
    );
    await tester.pump();
    expect(selected, 1);

    await tester.tap(
      find
          .ancestor(of: find.text('Store'), matching: find.byType(InkWell))
          .first,
    );
    await tester.pump();
    expect(selected, 4);
  });

  testWidgets('labels stay on one line at 320px', (tester) async {
    await _pumpBar(tester, width: 320);

    final community = tester.getSize(find.text('Community'));
    expect(community.height, lessThanOrEqualTo(15));
    expect(tester.takeException(), isNull);
  });
}
