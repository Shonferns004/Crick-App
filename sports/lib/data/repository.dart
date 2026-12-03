import 'package:sqflite/sqflite.dart';

import 'database.dart';
import 'models.dart';

/// All persistence goes through here. Screens never touch SQL.
class CricketRepository {
  CricketRepository({AppDatabase? database}) : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<Database> get _db => _database.database;

  // ------------------------------------------------------------------ teams
  Future<List<Team>> getTeams() async {
    final db = await _db;
    final rows = await db.query('teams', orderBy: 'created_at DESC');
    return rows.map(Team.fromMap).toList();
  }

  Future<void> upsertTeam(Team team) async {
    final db = await _db;
    await db.insert('teams', team.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteTeam(String id) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update('players', {'team_id': null}, where: 'team_id = ?', whereArgs: [id]);
      await txn.delete('teams', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ---------------------------------------------------------------- players
  Future<List<Player>> getPlayers({String? teamId}) async {
    final db = await _db;
    final rows = teamId == null
        ? await db.query('players', orderBy: 'name COLLATE NOCASE')
        : await db.query('players', where: 'team_id = ?', whereArgs: [teamId], orderBy: 'name COLLATE NOCASE');
    return rows.map(Player.fromMap).toList();
  }

  Future<void> upsertPlayer(Player player) async {
    final db = await _db;
    await db.insert('players', player.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deletePlayer(String id) async {
    final db = await _db;
    await db.delete('players', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------- matches
  Future<List<Match>> getMatches({int limit = 100}) async {
    final db = await _db;
    final rows = await db.query('matches', orderBy: 'created_at DESC', limit: limit);
    return rows.map(Match.fromMap).toList();
  }

  Future<Match?> getMatch(String id) async {
    final db = await _db;
    final rows = await db.query('matches', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Match.fromMap(rows.first);
  }

  Future<void> upsertMatch(Match match) async {
    final db = await _db;
    await db.insert('matches', match.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteMatch(String id) async {
    final db = await _db;
    await db.transaction((txn) async {
      final innings = await txn.query('innings', where: 'match_id = ?', whereArgs: [id]);
      for (final row in innings) {
        await txn.delete('ball_events', where: 'innings_id = ?', whereArgs: [row['id']]);
      }
      await txn.delete('innings', where: 'match_id = ?', whereArgs: [id]);
      await txn.delete('match_players', where: 'match_id = ?', whereArgs: [id]);
      await txn.delete('matches', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ---------------------------------------------------------------- innings
  Future<List<Innings>> getInnings(String matchId) async {
    final db = await _db;
    final rows = await db.query('innings', where: 'match_id = ?', whereArgs: [matchId], orderBy: 'number');
    return rows.map(Innings.fromMap).toList();
  }

  Future<void> upsertInnings(Innings innings) async {
    final db = await _db;
    await db.insert('innings', innings.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ------------------------------------------------------------ match squad
  Future<List<MatchPlayer>> getMatchPlayers(String matchId, {String? teamId}) async {
    final db = await _db;
    final rows = teamId == null
        ? await db.query('match_players', where: 'match_id = ?', whereArgs: [matchId], orderBy: 'batting_order')
        : await db.query('match_players',
            where: 'match_id = ? AND team_id = ?', whereArgs: [matchId, teamId], orderBy: 'batting_order');
    return rows.map(MatchPlayer.fromMap).toList();
  }

  Future<void> setMatchPlayers(String matchId, List<MatchPlayer> players) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('match_players', where: 'match_id = ?', whereArgs: [matchId]);
      final batch = txn.batch();
      for (final player in players) {
        batch.insert('match_players', player.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  // ----------------------------------------------------------------- events
  Future<List<BallEvent>> getEvents(String inningsId) async {
    final db = await _db;
    final rows = await db.query('ball_events', where: 'innings_id = ?', whereArgs: [inningsId], orderBy: 'seq');
    return rows.map(BallEvent.fromMap).toList();
  }

  Future<int> nextSequence(String inningsId) async {
    final db = await _db;
    final result = await db.rawQuery(
      'SELECT COALESCE(MAX(seq), 0) AS m FROM ball_events WHERE innings_id = ?',
      [inningsId],
    );
    return ((result.first['m'] as int?) ?? 0) + 1;
  }

  Future<void> addEvent(BallEvent event) async {
    final db = await _db;
    await db.insert('ball_events', event.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteLastEvent(String inningsId) async {
    final db = await _db;
    await db.rawDelete(
      'DELETE FROM ball_events WHERE innings_id = ? AND seq = (SELECT MAX(seq) FROM ball_events WHERE innings_id = ?)',
      [inningsId, inningsId],
    );
  }

  Future<void> deleteEventsForInnings(String inningsId) async {
    final db = await _db;
    await db.delete('ball_events', where: 'innings_id = ?', whereArgs: [inningsId]);
  }

  // ------------------------------------------------------------------ stats
  /// Local leaderboard. Deliberately computed from raw events so it always
  /// matches whatever is on the scorecard.
  Future<List<PlayerAggregate>> leaderboard() async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT p.id, p.name,
             COALESCE(SUM(CASE WHEN e.extra_type IN ('none','noBall') THEN e.runs_bat ELSE 0 END), 0) AS runs,
             COALESCE(SUM(CASE WHEN e.is_wicket = 1 AND e.wicket_type NOT IN ('runOut','retiredHurt','obstructing','timedOut') THEN 1 ELSE 0 END), 0) AS wickets,
             COALESCE(SUM(CASE WHEN e.runs_bat = 4 AND e.extra_type IN ('none','noBall') THEN 1 ELSE 0 END), 0) AS fours,
             COALESCE(SUM(CASE WHEN e.runs_bat = 6 AND e.extra_type IN ('none','noBall') THEN 1 ELSE 0 END), 0) AS sixes
      FROM players p
      LEFT JOIN ball_events e ON e.batter_id = p.id OR e.bowler_id = p.id
      GROUP BY p.id, p.name
      HAVING runs > 0 OR wickets > 0 OR fours > 0 OR sixes > 0
      ORDER BY runs DESC, wickets DESC
    ''');
    return rows
        .map((r) => PlayerAggregate(
              playerId: r['id'] as String,
              name: r['name'] as String,
              runs: r['runs'] as int,
              wickets: r['wickets'] as int,
              fours: r['fours'] as int,
              sixes: r['sixes'] as int,
            ))
        .toList();
  }
}

class PlayerAggregate {
  const PlayerAggregate({
    required this.playerId,
    required this.name,
    required this.runs,
    required this.wickets,
    required this.fours,
    required this.sixes,
  });

  final String playerId;
  final String name;
  final int runs;
  final int wickets;
  final int fours;
  final int sixes;
}
