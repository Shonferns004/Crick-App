import 'package:cricket_app/data/api_client.dart';
import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/obs_overlay_screen.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _match = RemoteMatchOption(
  matchId: 'abc-123-match',
  status: 'live',
  venue: 'Mumbai',
  overs: 20,
  tournament: 'CrikApp League',
  overlaySlug: 'builtin',
  overlayName: 'CrikApp built-in',
  teamAName: 'Shon11',
  teamAShort: 'SHO',
  teamBName: 'Ucs 12 A',
  teamBShort: 'UCS',
);

void main() {
  testWidgets('all imported overlay packages are listed', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      AppScope(
        state: AppState(CricketRepository()),
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const ObsOverlayScreen(
            match: _match,
            packages: <RemoteOverlayPackage>[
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
              RemoteOverlayPackage(
                id: 'pkg-b',
                name: 'Stadium Edge',
                slug: 'stadium-edge',
                version: '2.0.0',
                graphics: <RemoteOverlayGraphic>[
                  RemoteOverlayGraphic(
                    key: 'ticker',
                    name: 'Neon Ticker',
                    file: 'ticker/index.html',
                  ),
                ],
              ),
            ],
            tickers: <RemoteTicker>[],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final title = find.text('Overlay packages');
    await tester.scrollUntilVisible(
      title,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Neon Strike · v1.0.0'), findsOneWidget);

    await tester.tap(find.text('Neon Strike · v1.0.0'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Stadium Edge · v2.0.0'), findsWidgets);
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
    expect(
      find.textContaining('/overlay/?match=abc-123-match'),
      findsOneWidget,
    );
  });
}
