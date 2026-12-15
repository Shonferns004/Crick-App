import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'guest_browse_screen.dart';
import 'home_shell.dart';
import 'obs_dashboard_screen.dart';
import 'onboarding_screens.dart';

/// Chooses the root screen for the current session/onboarding state.
/// State changes (sign in, onboarding, guest, sign out) rebuild this gate.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.isGuest) return const GuestBrowseScreen();
    if (!state.isLoggedIn) return const WelcomeScreen();
    if (state.isObsOperator) return const ObsDashboardScreen();
    if (state.needsOnboarding) return const ProfileSetupScreen();
    return const HomeShell();
  }
}
