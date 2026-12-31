import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state/app_state.dart';
import 'ui/auth_gate.dart';
import 'ui/theme.dart';

class CricketApp extends StatefulWidget {
  const CricketApp({super.key});

  @override
  State<CricketApp> createState() => _CricketAppState();
}

class _CricketAppState extends State<CricketApp> with WidgetsBindingObserver {
  AppState? _state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Cold-start deep link (Android App Links / initial route).
    // Android hands over the whole address, https://…/t/<id>.
    final initial = Uri.tryParse(
      WidgetsBinding.instance.platformDispatcher.defaultRouteName,
    )?.path;
    if (initial != null && initial.length > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _state?.setPendingRoute(initial);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = AppScope.of(context);
  }

  @override
  void didChangePlatformBrightness() => Appearance.followPhone();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Warm-start deep link. The destination is stored as a validated pending
  /// route so login/onboarding can complete before navigating.
  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final path = routeInformation.uri.path;
    if (path.isNotEmpty && path.startsWith('/')) {
      await _state?.setPendingRoute(path);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([state, Appearance.changes]),
      builder: (context, _) => MaterialApp(
        title: 'ActiScore',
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
