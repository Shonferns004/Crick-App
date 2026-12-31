import 'package:flutter/material.dart';

import 'app.dart';
import 'data/api_client.dart';
import 'data/discovery_api.dart';
import 'data/match_api.dart';
import 'data/repository.dart';
import 'state/app_state.dart';
import 'ui/friendly_error_view.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The user gets a short, calm message. The details stay in the console,
  // where Flutter has already logged them.
  ErrorWidget.builder = (_) => const FriendlyErrorView();
  final repository = CricketRepository();
  final state = AppState(repository);
  DiscoveryApi.renewToken = state.renewAccessToken;
  CricketRepository.account = () => state.userId;
  ApiClient.accessToken = () => state.session?.token ?? '';
  ApiClient.renewToken = state.renewAccessToken;
  await Appearance.load();
  await state.load();
  await repository.loadUnsaved();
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
    if (ok) MatchApi(widget.repository).pushWaiting();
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
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset(
                      'assets/branding/logo.png',
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'ActiScore',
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
                      'Cannot reach ActiScore. Check your internet connection.',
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
