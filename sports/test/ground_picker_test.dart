import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/ground_picker_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GroundsApi extends V1Api {
  final List<String> added = [];
  final List<String> queries = [];

  @override
  Future<List<Map<String, dynamic>>> searchGrounds({
    required String city,
    String query = '',
  }) async {
    queries.add(query);
    return [
      if ('charkop sector 9'.contains(groundKey(query)))
        {'name': 'Charkop Sector 9', 'city': 'Mumbai', 'matches': 12, 'pitch': ''},
      if (query.isEmpty)
        {'name': 'Wankhede Stadium', 'city': 'Mumbai', 'matches': 3, 'pitch': ''},
    ];
  }

  @override
  Future<void> addGround({
    required String accessToken,
    required String name,
    required String city,
    String photoUrl = '',
  }) async => added.add('$name, $city');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('ground picker shows city-relevant grounds and suggested pitch', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.build(), home: GroundPickerScreen(city: 'Mumbai', api: _GroundsApi())),
    );
    await tester.pump();
    expect(find.text('Wankhede Stadium'), findsOneWidget);
    expect(find.textContaining('Suggested pitch: Turf'), findsWidgets);
    expect(find.text('Eden Gardens'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Eden');
    await tester.pump();
    expect(find.text('Eden Gardens'), findsOneWidget);
    expect(find.text('Use "Eden"'), findsOneWidget);
    await tester.pump();
  });

  testWidgets('grounds from the server are listed once and new ones are shared', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    await state.signInWithV1(
      const V1Session(
        accessToken: 'access_1',
        refreshToken: 'refresh_1',
        expiresIn: 900,
        user: V1User(id: 'u1', name: 'Cap', onboardingCompleted: true),
      ),
    );
    final api = _GroundsApi();
    GroundOption? picked;
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                picked = await Navigator.of(context).push<GroundOption>(
                  MaterialPageRoute(
                    builder: (_) => GroundPickerScreen(city: 'Mumbai', api: api),
                  ),
                );
              },
              child: const Text('Pick'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pick'));
    await tester.pumpAndSettle();
    expect(find.text('Wankhede Stadium'), findsOneWidget);
    expect(find.textContaining('3 matches · Suggested pitch: Turf'), findsOneWidget);
    expect(find.text('Charkop Sector 9'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'sec 9');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.queries.last, 'sec 9');
    expect(find.text('Charkop Sector 9'), findsOneWidget);
    expect(find.text('Wankhede Stadium'), findsNothing);

    await tester.tap(find.text('Use "sec 9"'));
    await tester.pumpAndSettle();
    expect(picked?.name, 'sec 9');
    expect(api.added, ['sec 9, Mumbai']);
  });
}
