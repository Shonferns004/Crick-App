import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/match_api.dart';
import 'package:actiscore/data/scoring_lock.dart';
import 'package:actiscore/data/scoring_results.dart';
import 'package:actiscore/data/server_message.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/app_link.dart';
import 'package:actiscore/ui/qr_code.dart';
import 'package:actiscore/ui/scorer_invite_screen.dart';
import 'package:actiscore/ui/scoring_drawer.dart';
import 'package:actiscore/ui/scoring_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/scoring_server.dart';

/// A server that also knows the routes for changing the scorer.
class _Server extends ScoringServer {
  /// As the live server answered before it got these routes.
  bool old = false;
  bool expired = false;
  int epoch = 1;
  final asked = <(String, Map<String, dynamic>?)>[];

  @override
  Future<Map<String, dynamic>> v1(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    asked.add(('$method $path', body));
    if (old) {
      throw ApiException(
        serverMessage(404, const {
          'code': 'NOT_FOUND',
          'message': 'Route not found',
        }),
        code: 'NOT_FOUND',
        status: 404,
      );
    }
    switch ('$method $path') {
      case 'POST /matches/m1/scorer-code':
        return {
          'code': 'k1.abc',
          'url': 'https://example.com/m/m1?scorer=k1.abc',
        };
      case 'GET /matches/m1/lease':
        return {
          'lease': {'epoch': epoch},
        };
      case 'POST /matches/m1/scorer-code/accept':
        if (expired) {
          throw const ApiException(
            'This code is no longer valid. Ask the scorer to show a new one.',
            code: 'CODE_EXPIRED',
            status: 410,
          );
        }
        return {'matchId': 'm1'};
      case 'POST /matches/m1/scorers':
        return {
          'user': {'id': 'u2', 'name': 'Asha'},
        };
    }
    return const {};
  }

  int count(String route) => asked.where((ask) => ask.$1 == route).length;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScoringLock.clear();
  });
  tearDown(MatchApi.stopRetrying);

  Future<void> openSheet(WidgetTester t, _Server server) async {
    await openScoring(t, server, const ScoringScreen(matchId: 'm1'));
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    await t.tap(find.text('Scorer Settings'));
    await settle(t);
    final option = find.byKey(Key('option-${ScoringOption.changeScorer.name}'));
    await t.ensureVisible(option);
    await t.pump();
    await t.tap(option);
    await settle(t);
    expect(
      find.text('Ask the new scorer to scan below QR Code.'),
      findsOneWidget,
    );
  }

  testWidgets('the QR code is there; once it is scanned scoring stops here', (
    t,
  ) async {
    final server = _Server();
    await openSheet(t, server);
    final code = t.widget<QrCodeView>(find.byType(QrCodeView));
    expect(code.data, 'https://example.com/m/m1?scorer=k1.abc');
    expect(find.text('Try again'), findsNothing);
    expect(t.takeException(), isNull);

    // Nobody has scanned it yet.
    await t.pump(const Duration(seconds: 3));
    await settle(t);
    expect(find.byType(QrCodeView), findsOneWidget);

    server
      ..epoch = 2
      ..save = const SaveResult(
        SaveState.stopped,
        'Asha is scoring this match now.',
      );
    await t.pump(const Duration(seconds: 3));
    await settle(t);
    expect(find.byType(QrCodeView), findsNothing);
    expect(find.textContaining('Asha is scoring'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an old server: words everybody understands, and try again', (
    t,
  ) async {
    final server = _Server()..old = true;
    await openSheet(t, server);
    expect(find.textContaining('Route not found'), findsNothing);
    expect(find.textContaining('server is not updated'), findsOneWidget);
    server.old = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(find.byType(QrCodeView), findsOneWidget);
    expect(find.textContaining('server is not updated'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a player or a phone number is asked to score', (t) async {
    final server = _Server();
    await openSheet(t, server);
    await t.tap(find.byKey(const Key('scorer-teams')));
    await settle(t);
    await t.tap(find.text('Player a3').last);
    await settle(t);
    await t.tap(find.text('Ask to score'));
    await settle(t);
    expect(server.asked.last, isNotNull);
    final asks = server.asked.where((ask) => ask.$1.endsWith('/scorers'));
    expect(asks.single.$2, {'playerId': 'a3'});
    expect(
      find.textContaining('Asha can score this match now'),
      findsOneWidget,
    );

    await t.tap(find.byKey(const Key('scorer-search')));
    await settle(t);
    await t.enterText(find.byKey(const Key('scorer-contact')), 'a@example.com');
    await settle(t);
    await t.tap(find.text('Ask'));
    await settle(t);
    expect(asks.last.$2, {'contact': 'a@example.com'});
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the phone that scanned the code goes on with the match', (
    t,
  ) async {
    final route = routeOfLink(
      Uri.parse('https://example.com/m/m1?scorer=k1.abc'),
    );
    final page = pageForLink(route);
    expect(page, isA<ScorerInviteScreen>());

    final server = _Server();
    await openScoring(t, server, page!);
    expect(server.count('POST /matches/m1/scorer-code/accept'), 1);
    expect(server.asked.first.$2, {'code': 'k1.abc'});
    expect(server.takeOvers, [true]);
    expect(find.byKey(const Key('score')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a code that is too old says so', (t) async {
    final server = _Server()..expired = true;
    await openScoring(
      t,
      server,
      const ScorerInviteScreen(matchId: 'm1', code: 'k1.abc'),
    );
    expect(find.textContaining('no longer valid'), findsOneWidget);
    expect(server.takeOvers, isEmpty);
    server.expired = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(find.byKey(const Key('score')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
