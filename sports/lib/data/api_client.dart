import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'scoring_results.dart';
import 'server_message.dart';

/// One batter at the crease in a live score.
class LiveBatter {
  const LiveBatter({
    required this.name,
    required this.runs,
    required this.balls,
    required this.strikeRate,
    required this.onStrike,
  });

  factory LiveBatter.fromJson(Map<String, dynamic> json) => LiveBatter(
    name: json['name']?.toString() ?? 'Player',
    runs: (json['runs'] as num?)?.toInt() ?? 0,
    balls: (json['balls'] as num?)?.toInt() ?? 0,
    strikeRate: (json['strikeRate'] as num?)?.toDouble() ?? 0,
    onStrike: json['onStrike'] == true,
  );

  final String name;
  final int runs;
  final int balls;
  final double strikeRate;
  final bool onStrike;
}

/// The bowler of a live score.
class LiveBowler {
  const LiveBowler({
    required this.name,
    required this.overs,
    required this.runs,
    required this.wickets,
    required this.economy,
  });

  factory LiveBowler.fromJson(Map<String, dynamic> json) => LiveBowler(
    name: json['name']?.toString() ?? 'Player',
    overs: json['overs']?.toString() ?? '0.0',
    runs: (json['runs'] as num?)?.toInt() ?? 0,
    wickets: (json['wickets'] as num?)?.toInt() ?? 0,
    economy: (json['economy'] as num?)?.toDouble() ?? 0,
  );

  final String name;
  final String overs;
  final int runs;
  final int wickets;
  final double economy;
}

/// The newest ball of the innings, for the FOUR / SIX / OUT graphic.
class LiveLastBall {
  const LiveLastBall({
    required this.id,
    required this.number,
    required this.kind,
    this.batter = '',
    this.dismissed = '',
    this.how = '',
    this.playerName = '',
    this.playerRuns = 0,
    this.playerBalls = 0,
    this.playerFours = 0,
    this.playerSixes = 0,
    this.inningsFours = 0,
    this.inningsSixes = 0,
  });

  factory LiveLastBall.fromJson(Map<String, dynamic> json) {
    final player = json['player'];
    final card = player is Map ? player : const {};
    int number(Object? value) => (value as num?)?.toInt() ?? 0;
    return LiveLastBall(
      id: json['id']?.toString() ?? '',
      number: number(json['number']),
      kind: json['kind']?.toString() ?? 'ball',
      batter: json['batter']?.toString() ?? '',
      dismissed: json['dismissed']?.toString() ?? '',
      how: json['how']?.toString() ?? '',
      playerName: card['name']?.toString() ?? '',
      playerRuns: number(card['runs']),
      playerBalls: number(card['balls']),
      playerFours: number(card['fours']),
      playerSixes: number(card['sixes']),
      inningsFours: number(json['inningsFours']),
      inningsSixes: number(json['inningsSixes']),
    );
  }

  final String id;

  /// Balls bowled in the innings so far, this one included.
  final int number;

  /// four, six, wicket or ball.
  final String kind;
  final String batter;
  final String dismissed;
  final String how;
  final String playerName;
  final int playerRuns;
  final int playerBalls;
  final int playerFours;
  final int playerSixes;
  final int inningsFours;
  final int inningsSixes;
}

class RemoteLive {
  const RemoteLive({
    required this.matchId,
    required this.teamA,
    required this.teamB,
    required this.battingTeamId,
    required this.runs,
    required this.wickets,
    required this.overs,
    required this.runRate,
    this.battingTeam = '',
    this.batters = const [],
    this.bowler,
    this.thisOver = const [],
    this.runsNeeded,
    this.ballsLeft = 0,
    this.inningsNumber = 1,
    this.lastBall,
    this.battingShort = '',
    this.bowlingShort = '',
  });

  final String matchId;
  final String teamA;
  final String teamB;
  final String battingTeamId;
  final int runs;
  final int wickets;
  final String overs;
  final double runRate;
  final String battingTeam;
  final List<LiveBatter> batters;
  final LiveBowler? bowler;

  /// Every ball of this over, for example `4`, `W`, `wd`.
  final List<String> thisOver;

  /// Only while a target is chased.
  final int? runsNeeded;
  final int ballsLeft;

  final int inningsNumber;
  final LiveLastBall? lastBall;
  final String battingShort;
  final String bowlingShort;

  String get score => '$runs/$wickets';
  bool get aBatting => battingTeamId == teamA;

  /// One live score as the server sends it (`/api/live` and `/api/live/:id`).
  factory RemoteLive.fromView(Map<String, dynamic> m) {
    Map<String, dynamic> map(Object? value) =>
        value is Map<String, dynamic> ? value : const <String, dynamic>{};
    final score = map(m['score']);
    final runs = (score['runs'] as num?)?.toInt() ?? 0;
    final target = (m['target'] as num?)?.toInt();
    final balls =
        ((m['overs'] as num?)?.toInt() ?? 0) * 6 -
        ((score['legalBalls'] as num?)?.toInt() ?? 0);
    List<Map<String, dynamic>> rows(Object? value) => [
      if (value is List)
        for (final row in value)
          if (row is Map<String, dynamic>) row,
    ];
    final teams = [m['teamA'], m['teamB']].whereType<Map<String, dynamic>>();
    final batting = teams
        .where((team) => team['id'] == m['battingTeamId'])
        .firstOrNull;
    final bowling = teams
        .where((team) => team['id'] != m['battingTeamId'])
        .firstOrNull;
    String short(Map<String, dynamic>? team) =>
        (team?['shortName'] ?? team?['name'] ?? '').toString().toUpperCase();
    final last = m['lastBall'];
    return RemoteLive(
      battingTeam: batting?['name']?.toString() ?? '',
      batters: rows(m['batters']).map(LiveBatter.fromJson).toList(),
      bowler: rows([m['bowler']]).map(LiveBowler.fromJson).firstOrNull,
      thisOver: [
        if (m['thisOver'] is List)
          for (final ball in m['thisOver'] as List) ball.toString(),
      ],
      runsNeeded: target == null || target <= runs ? null : target - runs,
      ballsLeft: balls < 0 ? 0 : balls,
      matchId: m['matchId']?.toString() ?? '',
      teamA: map(m['teamA'])['name']?.toString() ?? 'Team A',
      teamB: map(m['teamB'])['name']?.toString() ?? 'Team B',
      battingTeamId: m['battingTeamId']?.toString() ?? '',
      runs: runs,
      wickets: (score['wickets'] as num?)?.toInt() ?? 0,
      overs: score['overs']?.toString() ?? '0.0',
      runRate: (score['runRate'] as num?)?.toDouble() ?? 0,
      inningsNumber: (m['inningsNumber'] as num?)?.toInt() ?? 1,
      lastBall: last is Map<String, dynamic> ? LiveLastBall.fromJson(last) : null,
      battingShort: short(batting),
      bowlingShort: short(bowling),
    );
  }
}

class RemoteTicker {
  const RemoteTicker({
    required this.id,
    required this.text,
    required this.kind,
  });
  final String id;
  final String text;
  final String kind;
}

class RemoteMatchOption {
  const RemoteMatchOption({
    required this.matchId,
    required this.status,
    required this.venue,
    required this.overs,
    required this.tournament,
    required this.overlaySlug,
    required this.overlayName,
    required this.teamAName,
    required this.teamAShort,
    required this.teamBName,
    required this.teamBShort,
    this.createdAt,
  });

  final String matchId;
  final String status;
  final String venue;
  final int overs;
  final String tournament;
  final String overlaySlug;
  final String overlayName;
  final String teamAName;
  final String teamAShort;
  final String teamBName;
  final String teamBShort;
  final DateTime? createdAt;

  bool get isLive => status == 'live';
  String get title => '$teamAName vs $teamBName';
  String get shortTitle =>
      '${teamAShort.isEmpty ? teamAName : teamAShort} vs '
      '${teamBShort.isEmpty ? teamBName : teamBShort}';
}

class RemoteOverlayGraphic {
  const RemoteOverlayGraphic({
    required this.key,
    required this.name,
    required this.file,
  });

  final String key;
  final String name;
  final String file;
}

class RemoteOverlayPackage {
  const RemoteOverlayPackage({
    required this.id,
    required this.name,
    required this.slug,
    required this.version,
    required this.graphics,
  });

  final String id;
  final String name;
  final String slug;
  final String version;
  final List<RemoteOverlayGraphic> graphics;
}

class LoginResult {
  const LoginResult({
    required this.id,
    required this.token,
    required this.name,
    required this.email,
    required this.role,
  });

  final String id;
  final String token;
  final String name;
  final String email;
  final String role;
}

class RemoteOfficial {
  const RemoteOfficial({
    required this.id,
    required this.name,
    required this.phone,
    required this.role,
    this.active = true,
  });

  final String id;
  final String name;
  final String phone;
  final String role;
  final bool active;

  static RemoteOfficial fromMap(Map<String, dynamic> map) => RemoteOfficial(
    id: map['id']?.toString() ?? '',
    name: map['name']?.toString() ?? 'Official',
    phone: map['phone']?.toString() ?? '',
    role: map['role']?.toString() ?? 'umpire',
    active: (map['active'] as num?)?.toInt() != 0,
  );
}

class ApiException implements Exception {
  const ApiException(this.message, {this.code = '', this.status = 0});

  final String message;

  /// The HTTP status; 0 when there was no answer.
  final int status;

  /// Worth trying again by itself: no connection, an expired session, too many
  /// requests or a server that is busy.
  bool get temporary =>
      status == 0 || status == 401 || status == 429 || status >= 500;

  /// The server's name for the problem, e.g. `STREAM_CHANGED`.
  final String code;

  @override
  String toString() => message;
}

/// Client for the bundled backend. The base URL is compiled in (see api.dart);
/// the client probes the known addresses once and caches the one that answers.
class ApiClient {
  static String? _resolved;
  static DateTime? _failedAt;

  /// Set at start-up: the signed-in person's token, and how to get a new one
  /// when the server says it has expired.
  static String Function() accessToken = () => '';
  static Future<String?> Function(String stale)? renewToken;

  /// Why the last overlay change was not allowed; null when it was, or when
  /// the server could not be reached.
  static String? refusal;

  /// Sends a request as the signed-in person.
  static Future<http.Response> authorized(
    Future<http.Response> Function(Map<String, String> headers) send,
  ) async {
    Map<String, String> headers(String token) => {
      'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final token = accessToken();
    final res = await send(headers(token));
    if (res.statusCode != 401 || token.isEmpty) return res;
    final fresh = await renewToken?.call(token) ?? '';
    return fresh.isEmpty ? res : send(headers(fresh));
  }

  static bool _accepted(http.Response res) {
    final ok = res.statusCode >= 200 && res.statusCode < 300;
    refusal = res.statusCode == 401 || res.statusCode == 403
        ? serverMessage(res.statusCode, _jsonMap(res.body)['error'])
        : null;
    return ok;
  }

  static const _requestTimeout = Duration(seconds: 30);
  static const _cooldown = Duration(seconds: 10);

  /// LAN answers in milliseconds; a sleeping Render instance can take ~40s,
  /// so https candidates get a longer probe.
  Duration _probeTimeoutFor(String candidate) => candidate.startsWith('https')
      // Render's free tier can take close to a minute to wake up.
      ? const Duration(seconds: 75)
      // Local backend via LAN/adb reverse can take ~2-3s on the first request
      // (cold DB/TCP), so a 2s probe gave false "Cannot reach" errors.
      : const Duration(seconds: 12);

  Future<String?> baseUrl({bool force = false}) async {
    if (!force) {
      if (_resolved != null) return _resolved;
      final failed = _failedAt;
      if (failed != null && DateTime.now().difference(failed) < _cooldown)
        return null;
    }

    for (final candidate in kApiCandidates) {
      try {
        final res = await http
            .get(Uri.parse('$candidate${ApiPaths.health}'))
            .timeout(_probeTimeoutFor(candidate));
        if (res.statusCode == 200) {
          _resolved = candidate;
          _failedAt = null;
          return candidate;
        }
      } catch (_) {
        // try the next address
      }
    }
    _failedAt = DateTime.now();
    return null;
  }

  void _markFailed() {
    _resolved = null;
    _failedAt = DateTime.now();
  }

  /// null when everything is fine, otherwise a short reason for the status card.
  Future<String?> test({bool force = true}) async {
    final base = await baseUrl(force: force);
    if (base == null) return 'Server not reachable on this network';
    return null;
  }

  Future<List<RemoteLive>> live() async {
    final base = await baseUrl();
    if (base == null) return const [];
    try {
      final res = await http
          .get(Uri.parse('$base${ApiPaths.live}'))
          .timeout(_requestTimeout);
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body) as List<dynamic>;
      return [
        for (final raw in list)
          if (raw is Map<String, dynamic>) RemoteLive.fromView(raw),
      ];
    } catch (_) {
      _markFailed();
      return const [];
    }
  }

  /// One live match, quicker than the whole list: the server answers it from
  /// the score it just sent out. Null when it is not live or not reachable.
  Future<RemoteLive?> liveMatch(String matchId) async {
    final base = await baseUrl();
    if (base == null) return null;
    try {
      final res = await http
          .get(Uri.parse('$base${ApiPaths.live}/${Uri.encodeComponent(matchId)}'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body);
      return body is Map<String, dynamic> ? RemoteLive.fromView(body) : null;
    } catch (_) {
      return null;
    }
  }

  /// Full app state (teams, players, matches, innings, events, squads).
  Future<Map<String, dynamic>?> state() async {
    final base = await baseUrl();
    if (base == null) return null;
    try {
      final res = await http
          .get(Uri.parse('$base/api/state'))
          .timeout(_requestTimeout);
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      _markFailed();
      return null;
    }
  }

  Future<bool> setMatchTicker(String matchId, String text) async {
    refusal = null;
    final base = await baseUrl();
    if (base == null) return false;
    try {
      final res = await authorized(
        (headers) => http
            .put(
              Uri.parse('$base/api/matches/$matchId/ticker'),
              headers: headers,
              body: jsonEncode({'text': text}),
            )
            .timeout(const Duration(seconds: 12)),
      );
      return _accepted(res);
    } catch (_) {
      return false;
    }
  }

  Future<List<RemoteTicker>> tickers({String? matchId}) async {
    final base = await baseUrl();
    if (base == null) return const [];
    try {
      final query = matchId == null || matchId.isEmpty
          ? ''
          : '?match=${Uri.encodeQueryComponent(matchId)}';
      final res = await http
          .get(Uri.parse('$base${ApiPaths.tickers}$query'))
          .timeout(_requestTimeout);
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body) as List<dynamic>;
      return list.map((raw) {
        final m = raw as Map<String, dynamic>;
        return RemoteTicker(
          id: m['id'] as String? ?? '',
          text: m['text'] as String? ?? '',
          kind: m['kind'] as String? ?? 'news',
        );
      }).toList();
    } catch (_) {
      _markFailed();
      return const [];
    }
  }

  Future<List<RemoteMatchOption>> matchOptions() async {
    final base = await baseUrl();
    if (base == null) return const [];
    try {
      final res = await http
          .get(Uri.parse('$base${ApiPaths.matchOptions}'))
          .timeout(_requestTimeout);
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body) as List<dynamic>;
      return list.map((raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        final teamA = map['teamA'] is Map
            ? Map<String, dynamic>.from(map['teamA'] as Map)
            : const <String, dynamic>{};
        final teamB = map['teamB'] is Map
            ? Map<String, dynamic>.from(map['teamB'] as Map)
            : const <String, dynamic>{};
        final created = map['createdAt'];
        return RemoteMatchOption(
          matchId: map['matchId']?.toString() ?? '',
          status: map['status']?.toString() ?? 'setup',
          venue: map['venue']?.toString() ?? '',
          overs: (map['overs'] as num?)?.toInt() ?? 0,
          tournament: map['tournament']?.toString().trim().isNotEmpty == true
              ? map['tournament'].toString()
              : 'ActiScore League',
          overlaySlug: map['overlaySlug']?.toString() ?? '',
          overlayName: map['overlayName']?.toString() ?? '',
          teamAName: teamA['name']?.toString() ?? 'Team A',
          teamAShort: teamA['shortName']?.toString() ?? '',
          teamBName: teamB['name']?.toString() ?? 'Team B',
          teamBShort: teamB['shortName']?.toString() ?? '',
          createdAt: created is num
              ? DateTime.fromMillisecondsSinceEpoch(created.toInt())
              : null,
        );
      }).toList();
    } catch (_) {
      _markFailed();
      return const [];
    }
  }

  Future<List<RemoteOverlayPackage>> overlayPackages() async {
    final base = await baseUrl();
    if (base == null) return const [];
    try {
      final res = await http
          .get(Uri.parse('$base${ApiPaths.packages}'))
          .timeout(_requestTimeout);
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .map((raw) {
            final map = Map<String, dynamic>.from(raw as Map);
            final manifest = map['manifest'] is Map
                ? Map<String, dynamic>.from(map['manifest'] as Map)
                : const <String, dynamic>{};
            final graphics = manifest['graphics'] is List
                ? (manifest['graphics'] as List)
                      .whereType<Map>()
                      .map((rawGraphic) {
                        final graphic = Map<String, dynamic>.from(rawGraphic);
                        final key = graphic['key']?.toString() ?? '';
                        return RemoteOverlayGraphic(
                          key: key,
                          name:
                              graphic['name']?.toString().trim().isNotEmpty ==
                                  true
                              ? graphic['name'].toString()
                              : key,
                          file: graphic['file']?.toString() ?? '',
                        );
                      })
                      .where((graphic) => graphic.key.isNotEmpty)
                      .toList()
                : const <RemoteOverlayGraphic>[];
            return RemoteOverlayPackage(
              id: map['id']?.toString() ?? '',
              name: map['name']?.toString() ?? 'Overlay',
              slug: map['slug']?.toString() ?? '',
              version: map['version']?.toString() ?? '1.0.0',
              graphics: graphics,
            );
          })
          .where((pkg) => pkg.slug.isNotEmpty)
          .toList();
    } catch (_) {
      _markFailed();
      return const [];
    }
  }

  Future<LoginResult> login({
    required String email,
    required String password,
  }) async {
    final base = await baseUrl();
    if (base == null) {
      throw const ApiException(
        'Cannot reach the ActiScore server. Check your connection.',
      );
    }
    try {
      final res = await http
          .post(
            Uri.parse('$base${ApiPaths.authLogin}'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(_requestTimeout);
      final body = _jsonMap(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final user = body['user'] is Map
            ? Map<String, dynamic>.from(body['user'] as Map)
            : const <String, dynamic>{};
        return LoginResult(
          id: user['id']?.toString() ?? '',
          token: body['token']?.toString() ?? '',
          name: user['name']?.toString() ?? email,
          email: user['email']?.toString() ?? email,
          role: user['role']?.toString() ?? 'player',
        );
      }
      throw ApiException(
        serverMessage(res.statusCode, body['error']),
      );
    } on ApiException {
      rethrow;
    } catch (_) {
      _markFailed();
      throw const ApiException(
        'Cannot reach the ActiScore server. Check your connection.',
      );
    }
  }

  Future<List<RemoteOfficial>> officials() async {
    final base = await baseUrl();
    if (base == null) return const [];
    try {
      final res = await http
          .get(
            Uri.parse('$base/api/officials'),
            headers: {'x-sync-key': kSyncKey},
          )
          .timeout(_requestTimeout);
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((raw) => RemoteOfficial.fromMap(Map<String, dynamic>.from(raw)))
          .where((official) => official.id.isNotEmpty)
          .toList();
    } catch (_) {
      _markFailed();
      return const [];
    }
  }

  Future<RemoteOfficial?> createOfficial({
    required String name,
    required String phone,
    required String role,
  }) async {
    final base = await baseUrl();
    if (base == null) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$base/api/officials'),
            headers: {
              'Content-Type': 'application/json',
              'x-sync-key': kSyncKey,
            },
            body: jsonEncode({'name': name, 'phone': phone, 'role': role}),
          )
          .timeout(_requestTimeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final map = _jsonMap(res.body);
      if (map.isEmpty) return null;
      return RemoteOfficial.fromMap(map);
    } catch (_) {
      _markFailed();
      return null;
    }
  }

  Future<bool> assignMatchOfficials({
    required String matchId,
    required List<Map<String, Object?>> officials,
    String templateKey = 'officials_assignment',
    String assigner = 'ActiScore',
  }) async {
    if (officials.isEmpty) return true;
    final base = await baseUrl();
    if (base == null) return false;
    try {
      final res = await authorized(
        (headers) => http
            .post(
              Uri.parse('$base/api/matches/$matchId/officials'),
              headers: headers,
              body: jsonEncode({
                'officials': officials,
                'templateKey': templateKey,
                'assigner': assigner,
              }),
            )
            .timeout(_requestTimeout),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) return false;
      final body = _jsonMap(res.body);
      final results = body['officials'];
      if (results is! List) return true;
      return results.every((item) {
        final map = item is Map ? item : const {};
        return map['ok'] == true;
      });
    } catch (_) {
      _markFailed();
      return false;
    }
  }

  static Map<String, dynamic> _jsonMap(String body) {
    try {
      final value = jsonDecode(body);
      return value is Map<String, dynamic> ? value : const {};
    } catch (_) {
      return const {};
    }
  }

  Future<bool> triggerTeamIntro({
    required String matchId,
    required String side,
    int duration = 6500,
  }) => _postControl(matchId, 'intro', {'side': side, 'duration': duration});

  Future<bool> hideTeamIntro(String matchId) =>
      _postControl(matchId, 'intro', {'hide': true});

  Future<bool> showOverlayGraphic({
    required String matchId,
    required String graphic,
    bool transient = false,
    bool hold = false,
    int duration = 6500,
  }) => _postControl(matchId, 'graphic', {
    'graphic': graphic,
    'transient': transient,
    'hold': hold,
    'duration': duration,
  });

  Future<bool> hideOverlay(String matchId, {String? graphic}) =>
      _postControl(matchId, 'graphic', {
        'hide': true,
        if (graphic != null && graphic.isNotEmpty) 'graphic': graphic,
      });

  Future<bool> _postControl(
    String matchId,
    String action,
    Map<String, Object?> payload,
  ) async {
    refusal = null;
    final base = await baseUrl();
    if (base == null) return false;
    try {
      final res = await authorized(
        (headers) => http
            .post(
              Uri.parse('$base/api/matches/$matchId/$action'),
              headers: headers,
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 12)),
      );
      return _accepted(res);
    } catch (_) {
      return false;
    }
  }

  /// Shows a ball on the overlay before its save is written. Saves nothing,
  /// so the answer does not matter.
  Future<void> previewMatch(Map<String, dynamic> payload) async {
    final base = await baseUrl();
    if (base == null) return;
    try {
      await authorized(
        (headers) => http
            .post(
              Uri.parse('$base/api/match'),
              headers: headers,
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 8)),
      );
    } catch (_) {
      // Only the full save counts.
    }
  }

  /// Save a full match snapshot (device is the source of truth while scoring).
  Future<SaveResult> saveMatch(Map<String, dynamic> payload) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final base = await baseUrl();
      if (base == null) return SaveResult.offline;
      try {
        final body = jsonEncode(payload);
        final res = await authorized(
          (headers) => http
              .post(Uri.parse('$base/api/match'), headers: headers, body: body)
              // A ball stuck for a minute held back every ball after it.
              .timeout(const Duration(seconds: 20)),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          return SaveResult.saved;
        }
        final message = serverMessage(
          res.statusCode,
          _jsonMap(res.body)['error'],
        );
        if (const {403, 409, 410}.contains(res.statusCode)) {
          return SaveResult(SaveState.stopped, message);
        }
        if (res.statusCode == 401) return SaveResult(SaveState.waiting, message);
      } catch (error) {
        debugPrint('API POST /api/match failed: $error');
      }
    }
    return SaveResult.offline;
  }

  /// Asks to score a match on this phone.
  Future<LockResult> lockMatch(
    String matchId,
    String deviceId, {
    bool takeOver = false,
  }) async {
    final base = await baseUrl();
    if (base == null) return const LockResult(ScoringLockState.offline);
    try {
      final res = await authorized(
        (headers) => http
            .post(
              Uri.parse('$base/api/v1/matches/$matchId/lease'),
              headers: headers,
              body: jsonEncode({'deviceId': deviceId, 'takeOver': takeOver}),
            )
            .timeout(_requestTimeout),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode == 200) {
        final lease = body['lease'];
        return LockResult(
          ScoringLockState.granted,
          epoch: lease is Map ? (lease['epoch'] as num?)?.toInt() ?? 0 : 0,
          resumed: body['resumed'] == true,
        );
      }
      final error = body['error'];
      final details = error is Map ? error['details'] : null;
      final code = error is Map ? error['code'] : null;
      return LockResult(
        switch (res.statusCode) {
          401 => ScoringLockState.signIn,
          403 || 404 => ScoringLockState.denied,
          409 when code == 'MATCH_FINISHED' => ScoringLockState.finished,
          409 => ScoringLockState.held,
          _ => ScoringLockState.offline,
        },
        message: res.statusCode == 401
            ? 'Your session has expired. Please sign in again.'
            : serverMessage(res.statusCode, error),
        canTakeOver: details is Map && details['canTakeOver'] == true,
      );
    } catch (_) {
      return const LockResult(ScoringLockState.offline);
    }
  }

  /// Ids of the open matches the signed-in person may score, or null when the
  /// server did not answer.
  Future<Set<String>?> scorableMatches() async {
    if (accessToken().isEmpty) return const <String>{};
    final base = await baseUrl();
    if (base == null) return null;
    try {
      final res = await authorized(
        (headers) => http
            .get(Uri.parse('$base/api/v1/me/scoring'), headers: headers)
            .timeout(_requestTimeout),
      );
      final ids = _jsonMap(res.body)['matchIds'];
      if (res.statusCode != 200 || ids is! List) return null;
      return {for (final id in ids) id.toString()};
    } catch (_) {
      return null;
    }
  }

  static const _offline = ApiException(
    'No connection. Please check your internet and try again.',
  );

  /// One call to /api/v1 as the signed-in person. Failures become an
  /// [ApiException] with a message that can be shown as it is.
  Future<Map<String, dynamic>> v1(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (accessToken().isEmpty) {
      throw const ApiException('Please sign in to continue.');
    }
    final base = await baseUrl();
    if (base == null) throw _offline;
    final http.Response res;
    try {
      res = await authorized((headers) async {
        final request = http.Request(method, Uri.parse('$base/api/v1$path'))
          ..headers.addAll(headers);
        if (body != null) request.body = jsonEncode(body);
        return http.Response.fromStream(
          await request.send().timeout(_requestTimeout),
        );
      });
    } catch (_) {
      throw _offline;
    }
    final json = _jsonMap(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) return json;
    throw ApiException(
      res.statusCode == 401
          ? 'Your session has expired. Please sign in again.'
          : serverMessage(res.statusCode, json['error']),
      code: _jsonMap(jsonEncode(json['error']))['code']?.toString() ?? '',
      status: res.statusCode,
    );
  }

  Future<bool> deleteMatch(String matchId) async {
    final base = await baseUrl();
    if (base == null) return false;
    try {
      final res = await authorized(
        (headers) => http
            .delete(Uri.parse('$base/api/match/$matchId'), headers: headers)
            .timeout(_requestTimeout),
      );
      if (res.statusCode == 403) {
        throw const ApiException(
          'Only the person who created this match, or the tournament '
          'organiser, can delete it.',
          code: 'NOT_ALLOWED',
        );
      }
      return res.statusCode >= 200 && res.statusCode < 300;
    } on ApiException {
      rethrow;
    } catch (_) {
      return false;
    }
  }
}
