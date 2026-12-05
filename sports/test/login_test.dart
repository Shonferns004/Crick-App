import 'package:cricket_app/data/repository.dart';
import 'package:cricket_app/state/app_state.dart';
import 'package:cricket_app/ui/login_screen.dart';
import 'package:cricket_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('login screen renders and accepts the OBS operator account', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(CricketRepository());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: AppTheme.build(), home: const LoginScreen()),
      ),
    );

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));

    await tester.enterText(find.byType(TextField).at(0), 'obs_123');
    await tester.enterText(find.byType(TextField).at(1), '123456');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(state.isLoggedIn, isTrue);
    expect(state.isObsOperator, isTrue);
    expect(state.session?.email, 'obs_123');
  });
}
