import 'package:actiscore/ui/app_intro.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts how often the app below the intro was built anew.
int _builds = 0;

class _App extends StatefulWidget {
  const _App();

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  @override
  void initState() {
    super.initState();
    _builds++;
  }

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(home: Scaffold(body: Text('Home')));
}

Future<void> _pump(
  WidgetTester tester, {
  bool ready = false,
  bool offline = false,
  bool still = false,
  VoidCallback? onRetry,
}) => tester.pumpWidget(
  Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: AppIntro(
        ready: ready,
        offline: offline,
        onRetry: onRetry ?? () {},
        app: (_) => const _App(),
      ),
    ),
  ),
);

/// Lets [ms] pass in pictures of 20 ms, as on a phone.
Future<void> _pass(WidgetTester tester, int ms) async {
  for (var i = 0; i < ms; i += 20) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

final _home = find.text('Home');
final _name = find.text('Score');

void main() {
  setUp(() => _builds = 0);

  testWidgets('the app opens by itself when the sign is complete', (
    tester,
  ) async {
    await _pump(tester, ready: true);
    await _pass(tester, 1000);
    expect(_name, findsOneWidget);
    // Nothing is built while the sign moves.
    expect(_home, findsNothing);
    await _pass(tester, 700);
    expect(_home, findsOneWidget);
    expect(_name, findsNothing);
    expect(_builds, 1);
    expect(find.text('Connecting…'), findsNothing);
  });

  testWidgets('a slow connection is shown late, then the app opens at once', (
    tester,
  ) async {
    await _pump(tester);
    await _pass(tester, 2000);
    expect(find.text('Connecting…'), findsNothing);
    await _pass(tester, 500);
    expect(find.text('Connecting…'), findsOneWidget);
    expect(_home, findsNothing);
    await _pump(tester, ready: true);
    await _pass(tester, 500);
    expect(_home, findsOneWidget);
    expect(_name, findsNothing);
    expect(_builds, 1);
  });

  testWidgets('without the server it says so and tries again', (tester) async {
    var tries = 0;
    await _pump(tester, offline: true, onRetry: () => tries++);
    await _pass(tester, 1300);
    expect(
      find.text('Cannot reach ActiScore. Check your internet connection.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    expect(tries, 1);
    expect(_home, findsNothing);
    await _pump(tester, ready: true);
    await _pass(tester, 500);
    expect(_home, findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('a tap goes to the end', (tester) async {
    await _pump(tester, ready: true);
    await _pass(tester, 100);
    await tester.tapAt(const Offset(200, 200));
    await _pass(tester, 500);
    expect(_home, findsOneWidget);
    expect(_name, findsNothing);
  });

  testWidgets('without movement when the phone asks for that', (tester) async {
    await _pump(tester, ready: true, still: true);
    await _pass(tester, 300);
    expect(_home, findsOneWidget);
    expect(_name, findsNothing);
    expect(_builds, 1);
  });

  testWidgets('closing the app in the middle leaves nothing behind', (
    tester,
  ) async {
    await _pump(tester, ready: true);
    await _pass(tester, 1160);
    await tester.pumpWidget(const SizedBox());
    await _pass(tester, 3000);
    expect(tester.takeException(), isNull);
  });
}
