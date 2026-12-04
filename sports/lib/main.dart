import 'package:flutter/material.dart';

import 'data/match_api.dart';
import 'data/repository.dart';
import 'state/app_state.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = CricketRepository();
  final state = AppState(repository);
  await state.load();
  // Supabase is the only source of truth; wait for the initial pull.
  await repository.refresh();
  MatchApi(repository).bootstrap();
  runApp(AppScope(state: state, child: const CricketApp()));
}
