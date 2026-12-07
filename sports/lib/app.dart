import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state/app_state.dart';
import 'ui/auth_gate.dart';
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
        theme: AppTheme.build(),
        builder: (context, child) {
          final theme = Theme.of(context);
          final light = theme.scaffoldBackgroundColor.computeLuminance() > 0.5;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: light
                  ? Brightness.dark
                  : Brightness.light,
              statusBarBrightness: light ? Brightness.light : Brightness.dark,
              systemNavigationBarColor: theme.scaffoldBackgroundColor,
              systemNavigationBarIconBrightness: light
                  ? Brightness.dark
                  : Brightness.light,
            ),
            child: ColoredBox(
              color: theme.scaffoldBackgroundColor,
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },
        home: const AuthGate(),
      ),
    );
  }
}
