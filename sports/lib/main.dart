import 'package:flutter/material.dart';

import 'app.dart';
import 'data/api_client.dart';
import 'data/discovery_api.dart';
import 'data/match_api.dart';
import 'data/repository.dart';
import 'state/app_state.dart';
import 'ui/app_intro.dart';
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
  bool _ready = false;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    if (_offline) setState(() => _offline = false);
    final ok = await widget.repository.refresh();
    if (ok) MatchApi(widget.repository).pushWaiting();
    if (!mounted) return;
    setState(() {
      _ready = ok;
      _offline = !ok;
    });
  }

  @override
  Widget build(BuildContext context) => AppIntro(
    ready: _ready,
    offline: _offline,
    onRetry: _connect,
    app: (_) => AppScope(state: widget.state, child: const CricketApp()),
  );
}
