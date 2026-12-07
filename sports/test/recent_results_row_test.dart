import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cricket_app/data/models.dart';
import 'package:cricket_app/domain/live_score.dart';
import 'package:cricket_app/ui/recent_results_row.dart';
import 'package:cricket_app/ui/theme.dart';

Match _match({
  required String id,
  required String resultText,
  int overs = 20,
  DateTime? createdAt,
}) => Match(
  id: id,
  teamAId: 'a_$id',
  teamBId: 'b_$id',
  overs: overs,
  tossWinnerId: 'a_$id',
  tossDecision: TossDecision.bat,
  status: MatchStatus.completed,
  resultText: resultText,
  createdAt: createdAt ?? DateTime(2026, 12, 4),
);

final _teams = <String, Team>{
  'a_m1': const Team(
    id: 'a_m1',
    name: 'Royal Challengers Bangalore',
    shortName: 'RCB',
  ),
  'b_m1': const Team(
    id: 'b_m1',
    name: 'Chennai Super Kings Academy',
    shortName: 'CSK',
  ),
  'a_m2': const Team(id: 'a_m2', name: 'Mumbai', shortName: 'MUM'),
  'b_m2': const Team(id: 'b_m2', name: 'Delhi', shortName: 'DEL'),
  'a_m3': const Team(id: 'a_m3', name: 'A', shortName: 'A'),
  'b_m3': const Team(id: 'b_m3', name: 'B', shortName: 'B'),
};

final _scores = <String, Map<String, LiveScore>>{
  'm1': {
    'a_m1': const LiveScore(
      runs: 187,
      wickets: 6,
      overs: '20.0',
      battingTeamId: 'a_m1',
    ),
    'b_m1': const LiveScore(
      runs: 172,
      wickets: 9,
      overs: '20.0',
      battingTeamId: 'b_m1',
    ),
  },
};

Widget _harness({required double width, required double textScale}) {
  final matches = [
    _match(
      id: 'm1',
      resultText:
          'Royal Challengers Bangalore won by 15 runs after a last-over finish',
    ),
    _match(id: 'm2', resultText: 'Mumbai won by 4 wickets'),
    _match(id: 'm3', resultText: ''),
  ];
  return MaterialApp(
    theme: AppTheme.build(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: RecentResultsRow(
              matches: matches,
              teamFor: (id) => _teams[id],
              scoresFor: (id) => _scores[id],
              onOpen: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final widths = <double>[240, 320, 360, 390, 430, 768];
  final scales = <double>[1.0, 1.15, 1.3, 1.6, 2.0];

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets(
        'recent results render without overflow at ${width.toInt()}px / '
        '${scale}x text',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(_harness(width: width, textScale: scale));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(RecentResultCard), findsNWidgets(3));
          expect(find.text('View scorecard'), findsWidgets);
        },
      );
    }
  }

  testWidgets('long team names are shown in full, not ellipsized', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_harness(width: 390, textScale: 1.0));
    await tester.pumpAndSettle();

    final text = tester.widget<Text>(find.text('Royal Challengers Bangalore'));
    expect(text.overflow, isNot(TextOverflow.ellipsis));
    expect(text.maxLines, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cards share the same height in the row', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_harness(width: 390, textScale: 1.0));
    await tester.pumpAndSettle();

    final heights = tester
        .widgetList<Card>(find.byType(Card))
        .map((card) => tester.getSize(find.byWidget(card)).height)
        .toList();

    expect(heights.length, 3);
    expect(heights.toSet().length, 1, reason: 'all cards should match height');
    expect(heights.first, greaterThan(120));
  });

  testWidgets('card width is clamped on wide screens', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_harness(width: 1200, textScale: 1.0));
    await tester.pumpAndSettle();

    final size = tester.getSize(find.byType(RecentResultCard).first);
    expect(size.width, lessThanOrEqualTo(330));
  });
}
