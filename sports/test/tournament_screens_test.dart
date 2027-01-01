import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournament_detail_screen.dart';
import 'package:actiscore/ui/tournament_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => AppScope(
  state: AppState(CricketRepository()),
  child: MaterialApp(theme: AppTheme.build(), home: home),
);

final _tournament = Tournament(
  id: 'trn_1',
  name: 'Test',
  city: 'Mumbai',
  ground: 'Ground A',
  organiserName: 'Ankit Shah',
  organiserNumber: '9930344130',
  organiserEmail: 'ankits7295@gmail.com',
  startDate: DateTime(2026, 12, 7),
  endDate: DateTime(2026, 12, 18),
  category: 'OPEN',
  ballType: 'Tennis',
  pitchType: 'Turf',
  matchTypes: const ['Limited Overs'],
  bannerUrl: '',
  logoUrl: '',
  teamTarget: 4,
  needsOfficials: true,
  rounds: const ['League Matches'],
  groups: const [],
  heroes: const {},
  sponsors: const [],
  createdAt: DateTime(2026, 12, 1),
  matchCount: 0,
);

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    400,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 80,
  );
  await tester.pump();
}

void main() {
  testWidgets('tournament form shows every setup option', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app(const TournamentFormScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('Add banner'), findsOneWidget);
    expect(find.text('Add logo'), findsOneWidget);
    expect(find.text('Tournament / series name'), findsOneWidget);
    expect(find.text('City'), findsOneWidget);
    expect(find.text('Grounds'), findsOneWidget);
    expect(find.text('Select ground'), findsOneWidget);
    expect(find.text('Organiser name'), findsOneWidget);
    expect(find.text('Organiser number'), findsOneWidget);
    expect(find.text('Organiser email'), findsOneWidget);

    await _scrollTo(tester, find.text('Tournament dates'));
    expect(find.text('Tournament category'), findsOneWidget);
    expect(find.text('Select ball type'), findsOneWidget);
    expect(find.text('Pitch type'), findsOneWidget);
    expect(find.text('Match type'), findsOneWidget);

    await _scrollTo(tester, find.text('Next'));
    expect(find.text('Next'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tournament form requires a name before continuing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app(const TournamentFormScreen()));
    await tester.pump();

    await _scrollTo(tester, find.text('Next'));
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.text('Enter a tournament name (3+ characters).'),
      findsOneWidget,
    );
  });

  testWidgets('tournament detail renders all eight tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _app(TournamentDetailScreen(tournament: _tournament)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    for (final tab in [
      'Matches',
      'Teams',
      'Points Table',
      'Leaderboard',
      'Stats',
      'Heroes',
      'Sponsors',
      'Profile',
    ]) {
      expect(find.text(tab), findsOneWidget, reason: tab);
    }
    // Organiser buttons stay hidden from everyone else.
    expect(find.text('Schedule'), findsNothing);
    expect(
      find.text('Matches will show up here once the organiser adds them.'),
      findsOneWidget,
    );
  });

  testWidgets('detail tabs open without overflow at 320px', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(320, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _app(TournamentDetailScreen(tournament: _tournament)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    for (final tab in ['Teams', 'Points Table', 'Leaderboard']) {
      final finder = find.text(tab).first;
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: '$tab overflowed');
    }
  });

  testWidgets('a tab opened after scrolling begins right below the tabs', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 560);
    tester.view.padding = const FakeViewPadding(top: 30);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(TournamentDetailScreen(tournament: _tournament)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(
      find.byType(TournamentDetailScreen),
      const Offset(0, -900),
    );
    await tester.pump(const Duration(milliseconds: 400));

    final tabs = tester.getRect(find.byType(TabBar).first);
    expect(tabs.top, 30 + kToolbarHeight);
    expect(tester.getRect(find.byType(TabBarView).first).top, tabs.bottom);
    expect(tester.takeException(), isNull);
  });
}
