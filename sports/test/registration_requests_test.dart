import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/ui/registration_requests.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _name = 'Venkatanarasimharajuvaripeta Lakshminarayan';

/// A team as the server sends it; [missing] of its players have not
/// registered yet.
Map<String, dynamic> _team(
  int n,
  String status, {
  int missing = 0,
  String reason = '',
}) => {
  'id': 'reg_$n',
  'teamId': 't$n',
  'team': {
    'id': 't$n',
    'name': 'Team $n Chhatrapati Sambhajinagar Super Strikers',
    'shortName': 'T$n',
    'city': 'Chhatrapati Sambhajinagar',
    'color': 4279592384,
    'logoUrl': '',
    'captainPlayerId': 'p0',
  },
  'status': status,
  'waitReason': reason,
  'playersRequired': true,
  'note': 'We can play on any day, only not on Sunday before ten o\'clock.',
  'createdAt': DateTime.now()
      .subtract(const Duration(days: 2))
      .millisecondsSinceEpoch,
  'roster': [
    for (var i = 0; i < 11; i++)
      {
        'playerId': 'p$i',
        'name': '$_name $i',
        'role': 'batter',
        'registered': i >= missing,
      },
  ],
};

final _teams = [
  _team(1, 'submitted'),
  _team(2, 'waitlisted', missing: 4, reason: 'players'),
  _team(3, 'waitlisted', reason: 'full'),
  _team(4, 'approved'),
  _team(5, 'rejected', reason: 'deadline'),
];

Tournament _cup({bool open = true}) => Tournament.fromJson({
  'id': 'cup',
  'name': 'Monsoon Cup',
  'city': 'Pune',
  'state': 'published',
  'registrationState': open ? 'open' : 'closed',
  'registrationOpen': open,
  'registrationClosesAt': DateTime(2027, 2, 14).millisecondsSinceEpoch,
  'capacity': 128,
  'teamTarget': 128,
  'approvedCount': 101,
});

/// What was tapped, in order.
late List<String> _done;

Future<void> _pump(
  WidgetTester tester, {
  List<Map<String, dynamic>>? teams,
  Tournament? cup,
  double width = 412,
  double text = 1,
  double height = 2600,
}) async {
  _done = [];
  await tester.binding.setSurfaceSize(Size(width, height));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  void note(String what, Map<String, dynamic> reg) =>
      _done.add('$what ${reg['id']}');
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Scaffold(
        body: RegistrationRequests(
          tournament: cup ?? _cup(),
          registrations: teams ?? _teams,
          loaded: true,
          reviewing: const {},
          busy: false,
          onRefresh: () async {},
          onPublish: () => _done.add('publish'),
          onOpen: (open) => _done.add('open $open'),
          onShare: () => _done.add('share'),
          onApprove: (reg) => note('approve', reg),
          onWaitlist: (reg) => note('wait', reg),
          onReject: (reg) => note('reject', reg),
          onRemove: (reg, name) => note('remove', reg),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _card(int n) => find.byKey(ValueKey('reg_$n'));

void main() {
  for (final (width, text) in [(320.0, 1.0), (320.0, 1.3), (412.0, 1.3)]) {
    testWidgets('fits ${width.toInt()} px, text x$text', (tester) async {
      await _pump(tester, width: width, text: text, height: 4000);
      expect(tester.takeException(), isNull);
      for (var n = 1; n <= 5; n++) {
        expect(_card(n), findsOneWidget);
      }
      // The squad of a team that waits for players.
      await tester.tap(
        find.descendant(of: _card(2), matching: find.text('See squad')),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('$_name 10'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the chips show one kind, new ones stand first', (tester) async {
    await _pump(tester);
    for (final label in [
      'All  5',
      'New  1',
      'Waiting  2',
      'Approved  1',
      'Rejected  1',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    double top(int n) => tester.getTopLeft(_card(n)).dy;
    expect([1, 2, 3, 4, 5].map(top).toList(), [1, 2, 3, 4, 5].map(top).toList()..sort());

    await tester.tap(find.text('Waiting  2'));
    await tester.pumpAndSettle();
    expect(_card(1), findsNothing);
    expect(_card(2), findsOneWidget);
    expect(_card(3), findsOneWidget);
    expect(find.text('7 of 11 players registered'), findsOneWidget);
    await tester.tap(find.text('All  5'));
    await tester.pumpAndSettle();
    expect(_card(4), findsOneWidget);
  });

  testWidgets('a team is approved only when everybody has registered', (
    tester,
  ) async {
    await _pump(tester);
    Finder button(int n, String label) =>
        find.descendant(of: _card(n), matching: find.text(label));
    await tester.tap(button(1, 'Approve'));
    await tester.tap(button(1, 'Reject'));
    await tester.tap(button(3, 'Approve'));
    expect(_done, ['approve reg_1', 'reject reg_1', 'approve reg_3']);

    // Four players are missing: it can only be rejected.
    expect(button(2, 'Approve'), findsNothing);
    expect(button(2, 'Reject'), findsOneWidget);
    expect(button(4, 'Approve'), findsNothing);
    expect(button(5, 'Approve'), findsNothing);
  });

  testWidgets('the menu of a card: waiting list, and taking a team out', (
    tester,
  ) async {
    await _pump(tester);
    Future<void> menu(int n, String choice) async {
      await tester.tap(
        find.descendant(of: _card(n), matching: find.byIcon(Icons.more_vert_rounded)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }

    await menu(1, 'Move to waiting list');
    await menu(4, 'Remove team');
    expect(_done, ['wait reg_1', 'remove reg_4']);
  });

  testWidgets('the card at the top opens, closes and shares', (tester) async {
    await _pump(tester);
    expect(find.text('Registration is open'), findsOneWidget);
    expect(find.text('101/128'), findsOneWidget);
    expect(find.text('27 of 128 places are free'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.tap(find.text('Share link'));
    expect(_done, ['open false', 'share']);

    await _pump(tester, cup: _cup(open: false), teams: []);
    expect(find.text('Registration is closed'), findsOneWidget);
    expect(find.text('No team yet'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    expect(_done, ['open true']);
  });
}
