import 'package:flutter/material.dart';

import 'data/match_sync.dart';
import 'data/repository.dart';
import 'state/app_state.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = CricketRepository();
  final state = AppState(repository);
  await state.load();
  // Push local teams/matches to Neon in the background; never block startup.
  MatchSync(repository).bootstrap();
  runApp(AppScope(state: state, child: const CricketApp()));
}
