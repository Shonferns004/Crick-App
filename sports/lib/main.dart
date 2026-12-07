import 'package:flutter/material.dart';

import 'app.dart';
import 'data/match_api.dart';
import 'data/repository.dart';
import 'state/app_state.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Never show a bare black frame when a widget throws: surface the error on
  // screen so it can be reported instead of looking like a dead app.
  ErrorWidget.builder = (details) {
    return Material(
      color: AppTheme.bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ListView(
            children: [
              const Row(
                children: [
                  Icon(Icons.error_outline_rounded, color: AppTheme.error),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This screen hit an error',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(
                details.exceptionAsString(),
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: AppTheme.error,
                ),
              ),
              const SizedBox(height: 10),
              SelectableText(
                details.stack?.toString() ?? '',
                style: TextStyle(
                  fontSize: 9,
                  height: 1.35,
                  color: AppTheme.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  };
  final repository = CricketRepository();
  final state = AppState(repository);
  await state.load();
  runApp(Bootstrap(repository: repository, state: state));
}

class Bootstrap extends StatefulWidget {
  const Bootstrap({super.key, required this.repository, required this.state});

  final CricketRepository repository;
  final AppState state;

  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  bool _checking = true;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    setState(() {
      _checking = true;
      _offline = false;
    });
    final ok = await widget.repository.refresh();
    if (ok) {
      MatchApi(widget.repository).bootstrap();
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _offline = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_checking && !_offline) {
      return AppScope(state: widget.state, child: const CricketApp());
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.sports_cricket_rounded,
                      color: AppTheme.primary,
                      size: 34,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'CrikApp',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 10),
                  if (_checking) ...[
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Connecting to the live server…',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Cannot reach CrikApp. Check your internet connection.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _connect,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
