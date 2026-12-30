import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/your_tournaments_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Tournament _t(String id, String name, {DateTime? start, DateTime? end}) =>
    Tournament(
      id: id,
      name: name,
      city: 'Mumbai',
      ground: 'Oval | Azad Maidan',
      organiserName: '',
      organiserNumber: '',
      organiserEmail: '',
      startDate: start,
      endDate: end,
      category: 'OPEN',
      ballType: 'Tennis',
      pitchType: 'Turf',
      matchTypes: const [],
      bannerUrl: '',
      logoUrl: '',
      teamTarget: 0,
      needsOfficials: false,
      rounds: const [],
      groups: const [],
      heroes: const {},
      sponsors: const [],
      createdAt: DateTime(2026, 12, 1),
      matchCount: 0,
    );

class _FakeBrowseApi extends TournamentApi {
  final calls = <String>[];

  @override
  Future<BrowsePage> browse({
    String? token,
    String filter = 'all',
    String status = '',
    String city = '',
    String ballType = '',
    String category = '',
    String query = '',
    int offset = 0,
    int limit = 20,
  }) async {
    calls.add('$filter|$status|$ballType');
    if (filter == 'join') {
      return BrowsePage([
        BrowseTournament(tournament: _t('t3', 'Entry Cup'), status: 'upcoming'),
      ], null);
    }
    return BrowsePage([
      BrowseTournament(
        tournament: _t('t1', 'Twilight T20'),
        status: 'ongoing',
        followerCount: 12,
      ),
      BrowseTournament(
        tournament: _t('t2', 'Own Cup'),
        status: 'past',
        canManage: true,
      ),
    ], null);
  }
}

Future<_FakeBrowseApi> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final api = _FakeBrowseApi();
  await tester.pumpWidget(
    AppScope(
      state: AppState(CricketRepository()),
      child: MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(body: YourTournamentsTab(api: api)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return api;
}

void main() {
  test('status follows the dates', () {
    final now = DateTime(2026, 12, 30, 12);
    expect(
      tournamentStatusOf(_t('a', 'A', start: DateTime(2027, 1, 2)), now),
      'upcoming',
    );
    expect(
      tournamentStatusOf(
        _t('b', 'B', start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 30)),
        now,
      ),
      'ongoing',
    );
    expect(
      tournamentStatusOf(
        _t('c', 'C', start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 20)),
        now,
      ),
      'past',
    );
  });

  testWidgets('tournament cards with chips, status and Follow', (tester) async {
    final api = await _pump(tester);

    expect(tester.takeException(), isNull);
    for (final chip in ['Filters', 'Your', 'Following', 'Join', 'Near me']) {
      expect(find.text(chip), findsOneWidget, reason: chip);
    }
    expect(find.text('TWILIGHT T20'), findsOneWidget);
    expect(find.text('Ongoing'), findsOneWidget);
    expect(find.text('Past'), findsOneWidget);
    expect(find.textContaining('12 followers'), findsOneWidget);
    // Someone else's tournament can be followed; your own goes live.
    expect(find.text('Follow'), findsOneWidget);
    expect(find.text('Go live'), findsOneWidget);
    expect(api.calls.first, 'all||');

    // Following needs an account.
    await tester.tap(find.text('Follow'));
    await tester.pump();
    expect(find.text('Log in to follow tournaments.'), findsOneWidget);
  });

  testWidgets('Join shows tournaments taking entries; tapping again shows all', (
    tester,
  ) async {
    final api = await _pump(tester);

    // The test font is wide, so the chip is past the edge of the screen.
    await tester.ensureVisible(find.text('Join'));
    await tester.tap(find.text('Join'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.calls.last, 'join||');
    expect(find.text('ENTRY CUP'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);

    await tester.tap(find.text('Join'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.calls.last, 'all||');
    expect(find.text('TWILIGHT T20'), findsOneWidget);
  });

  testWidgets('Your asks to log in first', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Your'));
    await tester.pump();
    expect(find.text('Log in to see your tournaments.'), findsOneWidget);
  });

  testWidgets('the filters sheet sets the status', (tester) async {
    final api = await _pump(tester);
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upcoming').last);
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'all|upcoming|');
    expect(find.text('Filters (1)'), findsOneWidget);
  });
}
