import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/obs_overlay_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _match = RemoteMatchOption(
  matchId: 'abc-123-match',
  status: 'live',
  venue: 'Mumbai',
  overs: 20,
  tournament: 'ActiScore League',
  overlaySlug: 'builtin',
  overlayName: 'ActiScore built-in',
  teamAName: 'Shon11',
  teamAShort: 'SHO',
  teamBName: 'Ucs 12 A',
  teamBShort: 'UCS',
);

const _packages = <RemoteOverlayPackage>[
  RemoteOverlayPackage(
    id: 'pkg-a',
    name: 'Neon Strike',
    slug: 'neon-strike',
    version: '1.0.0',
    graphics: <RemoteOverlayGraphic>[
      RemoteOverlayGraphic(
        key: 'scoreboard',
        name: 'Main scoreboard',
        file: 'scoreboard/index.html',
      ),
    ],
  ),
];

void main() {
  testWidgets('only the OBS link: no package list, intro or ticker controls', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      AppScope(
        state: AppState(CricketRepository()),
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const ObsOverlayScreen(
            match: _match,
            packages: _packages,
            tickers: <RemoteTicker>[
              RemoteTicker(id: 't1', text: 'LIO 33/1 (1.3) vs EAG', kind: 'score'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.text('Single OBS link'), findsOneWidget);
    expect(find.text('Shows on its own'), findsOneWidget);
    expect(find.textContaining('OBS theme'), findsNothing);
    expect(find.textContaining('Theme:'), findsNothing);
    expect(find.text('Overlay packages'), findsNothing);
    expect(find.text('Team intro'), findsNothing);
    expect(find.text('Ticker'), findsNothing);
    expect(find.text('Add to OBS'), findsNothing);
    expect(find.text('Main scoreboard'), findsNothing);
    expect(find.textContaining('LIO 33/1'), findsNothing);
  });

  testWidgets('a match with a theme gets the theme link', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const themed = RemoteMatchOption(
      matchId: 'abc-123-match',
      status: 'live',
      venue: 'Mumbai',
      overs: 20,
      tournament: 'ActiScore League',
      overlaySlug: 'neon-strike',
      overlayName: 'Neon Strike',
      teamAName: 'Shon11',
      teamAShort: 'SHO',
      teamBName: 'Ucs 12 A',
      teamBShort: 'UCS',
    );

    await tester.pumpWidget(
      AppScope(
        state: AppState(CricketRepository()),
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const ObsOverlayScreen(
            match: themed,
            packages: _packages,
            tickers: <RemoteTicker>[],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.textContaining('/neon-strike/abc-123-match'), findsOneWidget);
    expect(find.textContaining('NEON STRIKE'), findsOneWidget);
  });

  testWidgets('OBS link is compact and shows the match id', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      AppScope(
        state: AppState(CricketRepository()),
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const ObsOverlayScreen(
            match: _match,
            packages: <RemoteOverlayPackage>[],
            tickers: <RemoteTicker>[],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Match ID abc-123-match'), findsOneWidget);
    expect(find.byTooltip('Copy OBS link'), findsOneWidget);
    // The old full-width button is gone; the link row stays compact.
    expect(find.text('Copy OBS link'), findsNothing);
    expect(find.textContaining('/live/abc-123-match'), findsOneWidget);
  });
}
