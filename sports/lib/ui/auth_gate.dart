import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'home_shell.dart';
import 'login_screen.dart';
import 'obs_dashboard_screen.dart';

/// Chooses the shell for the signed-in role. State changes (sign in / sign out)
/// rebuild this gate, so no explicit navigation is needed.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.isLoggedIn) return const LoginScreen();
    if (state.isObsOperator) return const ObsDashboardScreen();
    return const HomeShell();
  }
}
