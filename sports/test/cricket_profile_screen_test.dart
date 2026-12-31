import 'dart:async';
import 'dart:io';

import 'package:actiscore/data/cricket_career.dart';
import 'package:actiscore/data/player_api.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/cricket_profile_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A server that never answers.
class _SilentServer extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _SilentClient();
}

class _SilentClient implements HttpClient {
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      Completer<HttpClientRequest>().future;

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  Future<void> pumpProfile(
    WidgetTester tester,
    double width, {
    double textScale = 1.0,
  }) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(Size(width, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = AppState(CricketRepository());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const CricketProfileScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('cricket profile renders header and all eight tabs', (
    tester,
  ) async {
    await pumpProfile(tester, 390);

    expect(tester.takeException(), isNull);
    expect(find.text('Matches'), findsWidgets);
    expect(find.text('Stats'), findsOneWidget);
    expect(find.text('Trophies'), findsOneWidget);
    expect(find.text('Badges'), findsOneWidget);
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.text('Teams'), findsOneWidget);
    expect(find.text('Connections'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('early tabs switch without overflow on a narrow phone', (
    tester,
  ) async {
    await pumpProfile(tester, 320);

    for (final label in ['Stats', 'Trophies', 'Badges']) {
      await tester.tap(find.text(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.takeException(), isNull, reason: '$label tab threw');
    }
  });

  testWidgets('later tabs open after scrolling the tab bar', (tester) async {
    await pumpProfile(tester, 360);

    for (final label in ['Highlights', 'Teams', 'Connections', 'Profile']) {
      final tab = find.text(label).first;
      await tester.ensureVisible(tab);
      await tester.pump();
      await tester.tap(tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.takeException(), isNull, reason: '$label tab threw');
    }
  });

  testWidgets('stats tab shows the career grid', (tester) async {
    await pumpProfile(tester, 390);

    await tester.tap(find.text('Stats'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.text('Career stats'), findsOneWidget);
    expect(find.text('Mat'), findsOneWidget);
    expect(find.text('Runs'), findsOneWidget);
    expect(find.text('SR'), findsOneWidget);
  });

  testWidgets('header and tabs hold up at 1.6x text size', (tester) async {
    await pumpProfile(tester, 320, textScale: 1.6);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Stats'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(tester.takeException(), isNull);
  });

  testWidgets('another player shows before their followers have come', (
    tester,
  ) async {
    final before = HttpOverrides.current;
    HttpOverrides.global = _SilentServer();
    addTearDown(() => HttpOverrides.global = before);
    SharedPreferences.setMockInitialValues({
      'auth_role': 'scorer',
      'auth_id': 'u1',
      'auth_name': 'Omar',
      'auth_token': 'token',
    });
    final state = AppState(CricketRepository());
    await state.load();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: CricketProfileScreen(
            player: PlayerCard.fromJson({
              'player': {'id': 'p1', 'name': 'Bala Murugan', 'role': 'batter'},
              'team': {'name': 'Tala Warriors', 'city': 'Mumbai'},
              'playerIds': ['p1'],
              'views': 4,
              'user': {'id': 'u9', 'name': 'Bala', 'username': 'bala'},
            }),
            career: CricketCareer.empty,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Bala Murugan'), findsOneWidget);

    // Let the waiting requests give up.
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 40));
    }
  });
}
