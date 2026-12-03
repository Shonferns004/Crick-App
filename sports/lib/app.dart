import 'package:flutter/material.dart';

import 'state/app_state.dart';
import 'ui/home_shell.dart';
import 'ui/theme.dart';

class CricketApp extends StatelessWidget {
  const CricketApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) => MaterialApp(
        title: 'Cricket Scorer',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(state.themeVariant, Brightness.light),
        darkTheme: AppTheme.build(state.themeVariant, Brightness.dark),
        themeMode: state.themeMode,
        home: const HomeShell(),
      ),
    );
  }
}
