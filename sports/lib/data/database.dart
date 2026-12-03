import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Thin SQLite wrapper. Schema is intentionally simple and normalised enough
/// that a sync layer can be bolted on later without a migration.
class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;
  Future<Database>? _opening;

  Future<Database> get database {
    final existing = _db;
    if (existing != null) return Future.value(existing);
    return _opening ??= _open().then((db) {
      _db = db;
      return db;
    });
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'cricket_app.db');
    return openDatabase(
      path,
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _create,
    );
  }

  Future<void> _create(Database db, int version) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE teams (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        short_name TEXT NOT NULL,
        color INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE players (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        role TEXT NOT NULL,
        batting_style TEXT NOT NULL,
        bowling_style TEXT NOT NULL,
        team_id TEXT,
        created_at INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_players_team ON players(team_id)');
    batch.execute('''
      CREATE TABLE matches (
        id TEXT PRIMARY KEY,
        team_a_id TEXT NOT NULL,
        team_b_id TEXT NOT NULL,
        overs INTEGER NOT NULL,
        toss_winner_id TEXT NOT NULL,
        toss_decision TEXT NOT NULL,
        venue TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        completed_at INTEGER,
        result_text TEXT NOT NULL DEFAULT ''
      )
    ''');
    batch.execute('''
      CREATE TABLE innings (
        id TEXT PRIMARY KEY,
        match_id TEXT NOT NULL,
        batting_team_id TEXT NOT NULL,
        bowling_team_id TEXT NOT NULL,
        number INTEGER NOT NULL,
        target INTEGER
      )
    ''');
    batch.execute('CREATE INDEX idx_innings_match ON innings(match_id)');
    batch.execute('''
      CREATE TABLE match_players (
        match_id TEXT NOT NULL,
        team_id TEXT NOT NULL,
        player_id TEXT NOT NULL,
        batting_order INTEGER NOT NULL,
        PRIMARY KEY (match_id, player_id)
      )
    ''');
    batch.execute('''
      CREATE TABLE ball_events (
        id TEXT PRIMARY KEY,
        innings_id TEXT NOT NULL,
        seq INTEGER NOT NULL,
        batter_id TEXT NOT NULL,
        non_striker_id TEXT NOT NULL,
        bowler_id TEXT NOT NULL,
        runs_bat INTEGER NOT NULL DEFAULT 0,
        extra_runs INTEGER NOT NULL DEFAULT 0,
        extra_type TEXT NOT NULL,
        is_wicket INTEGER NOT NULL DEFAULT 0,
        wicket_type TEXT,
        dismissed_player_id TEXT,
        fielder_id TEXT
      )
    ''');
    batch.execute('CREATE INDEX idx_events_innings ON ball_events(innings_id, seq)');
    await batch.commit(noResult: true);
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
    _opening = null;
  }
}
