import 'dart:convert';

import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/ui/delete_match.dart';
import 'package:actiscore/ui/flow_widgets.dart';
import 'package:actiscore/ui/match_officials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_server.dart';
import 'helpers/setup_server.dart';

class _DeleteServer extends SetupServer {
  ApiException? refuse;
  final deleted = <String>[];

  @override
  Future<bool> deleteMatch(String matchId) async {
    if (refuse case final refuse?) throw refuse;
    deleted.add(matchId);
    return true;
  }
}

/// A page with one button that does [onTap].
Widget _button(void Function(BuildContext context) onTap) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        onPressed: () => onTap(context),
        child: const Text('go'),
      ),
    ),
  ),
);

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a note lies at the top, one at a time, and blocks nothing', (
    t,
  ) async {
    var taps = 0;
    await openSetup(
      t,
      SetupServer(),
      Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: Builder(
            builder: (context) => SizedBox(
              height: 70,
              child: TextButton(
                onPressed: () => flowToast(context, 'Note ${++taps}'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await settleSetup(t);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(t.getRect(find.byType(FlowGlass)).top, lessThan(20));
    expect(t.getSize(find.byType(FlowGlass)).height, 56);
    // The button is under the note.
    await t.tapAt(const Offset(195, 40));
    await settleSetup(t);
    expect(find.text('Note 1'), findsNothing);
    expect(find.text('Note 2'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await settleSetup(t);
    expect(find.byType(FlowGlass), findsNothing, reason: 'it goes by itself');
  });

  testWidgets('deleting a match: a question on glass, then the note', (t) async {
    final server = _DeleteServer()
      ..refuse = const ApiException('Only the organiser can delete this match.');
    await openSetup(
      t,
      server,
      _button(
        (context) => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => _button(
              (context) =>
                  confirmDeleteMatch(context, matchId: 'm1', title: 'One vs Two'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await settleSetup(t);
    Future<void> ask(String answer) async {
      await t.tap(find.text('go').last);
      await settleSetup(t);
      expect(find.text('Delete match'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsWidgets);
      await t.tap(find.text(answer));
      await settleSetup(t);
    }

    await ask('No');
    expect(find.byType(FlowGlass), findsNothing);
    await ask('Yes');
    expect(find.text('Only the organiser can delete this match.'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    server.refuse = null;
    await ask('Yes');
    expect(server.deleted, ['m1']);
    expect(find.text('Match deleted successfully.'), findsOneWidget);
    expect(
      Navigator.of(t.element(find.text('go'))).canPop(),
      isFalse,
      reason: 'back at the first page',
    );
    await t.pump(const Duration(seconds: 4));
    await settleSetup(t);
  });

  testWidgets('long words of a question scroll, the answers stay', (t) async {
    bool? answer;
    await openSetup(
      t,
      SetupServer(),
      _button(
        (context) async => answer = await flowAsk(
          context,
          title: 'Add rounds',
          text: 'You have **not** added rounds. ' * 60,
        ),
      ),
      size: const Size(320, 480),
    );
    await t.tap(find.text('go'));
    await settleSetup(t);
    expect(t.takeException(), isNull);
    expect(t.getRect(find.text('Yes')).bottom, lessThan(470));
    await t.tap(find.text('Yes'));
    await settleSetup(t);
    expect(answer, isTrue);
  });

  testWidgets('officials: cards to the side, people by phone number', (t) async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/officials')) {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {'id': 'o1', 'name': 'Umpire One', 'phone': '919811111111', 'role': 'umpire'},
              {'id': 'o2', 'name': 'Scorer Two', 'phone': '919822222222', 'role': 'scorer'},
            ]),
            200,
          );
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sent.add(body);
        return http.Response(jsonEncode({...body, 'id': 'o3'}), 201);
      }
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      ChosenOfficials? chosen;
      await openSetup(
        t,
        SetupServer(),
        _button(
          (context) async => chosen = await Navigator.of(context)
              .push<ChosenOfficials>(
                MaterialPageRoute(builder: (_) => const MatchOfficialsScreen()),
              ),
        ),
      );
      await t.tap(find.text('go'));
      await settleSetup(t);
      for (final title in ['Select umpires', 'Select scorers', 'Select commentators']) {
        expect(find.text(title), findsOneWidget);
      }
      Rect card(int place) =>
          t.getRect(find.byKey(Key('official-umpire-$place')));
      expect(card(0).top, card(3).top, reason: 'all in one row');
      expect(card(2).right, lessThan(390));
      expect(card(3).right, greaterThan(390), reason: 'the 4th is cut');

      // Somebody from before, found by the number.
      await t.tap(find.byKey(const Key('official-umpire-0')));
      await settleSetup(t);
      expect(find.text('Add Umpire'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Umpire One')).dy,
        lessThan(t.getTopLeft(find.text('Scorer Two')).dy),
      );
      final phone = find.byKey(const Key('official-phone'));
      await t.enterText(phone, '22');
      await t.pump();
      expect(find.text('Umpire One'), findsNothing);
      await t.tap(find.text('Add'));
      await t.pump();
      expect(find.text('Enter mobile no.'), findsOneWidget);
      await t.enterText(phone, '98222 22222');
      await t.pump();
      await t.tap(find.text('Add'));
      await settleSetup(t);
      expect(find.byTooltip('Remove Scorer Two'), findsOneWidget);

      // A new number needs a name.
      await t.ensureVisible(find.byKey(const Key('official-referee-0')));
      await t.pump();
      await t.tap(find.byKey(const Key('official-referee-0')));
      await settleSetup(t);
      expect(find.text('Add Referee'), findsOneWidget);
      await t.enterText(phone, '9833333333');
      await t.pump();
      await t.tap(find.text('Add'));
      await t.pump();
      expect(find.text('Enter name'), findsOneWidget);
      await t.enterText(find.byKey(const Key('official-name')), 'Meera');
      await t.tap(find.text('Add'));
      await settleSetup(t);
      expect(sent, [
        {'name': 'Meera', 'phone': '919833333333', 'role': 'referee'},
      ]);
      expect(find.byTooltip('Remove Meera'), findsOneWidget);
      await t.tap(find.text('Done'));
      await settleSetup(t);
      expect(officialsToSend(chosen!), [
        {'officialId': 'o2', 'role': 'umpire'},
        {'officialId': 'o3', 'role': 'referee'},
      ]);
    }, () => client);
  });

  testWidgets('officials: a number from the contacts brings its name', (t) async {
    await openSetup(
      t,
      SetupServer(),
      AddOfficialScreen(
        role: MatchOfficialRole.streamOperator,
        load: () async => const [],
        taken: const {},
        pickContact: () async =>
            (name: 'Ravi', numbers: const ['+91 98444 44444']),
      ),
    );
    expect(find.text('Add Livestreamer'), findsOneWidget);
    await t.tap(find.byTooltip('Choose from contacts'));
    await settleSetup(t);
    expect(find.text('9844444444'), findsOneWidget);
    expect(find.text('Ravi'), findsOneWidget);
  });
}
