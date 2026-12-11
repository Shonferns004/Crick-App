import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api.dart';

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
  });

  final String matchId;
  final String teamA;
  final String teamB;
  final String battingTeamId;
  final int runs;
  final int wickets;
  final String overs;
  final double runRate;

  String get score => '$runs/$wickets';
  bool get aBatting => battingTeamId == teamA;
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
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Client for the bundled backend. The base URL is compiled in (see api.dart);
/// the client probes the known addresses once and caches the one that answers.
class ApiClient {
  static String? _resolved;
  static DateTime? _failedAt;

  static const _requestTimeout = Duration(seconds: 30);
  static const _cooldown = Duration(seconds: 10);

  /// LAN answers in milliseconds; a sleeping Render instance can take ~40s,
  /// so https candidates get a longer probe.
  Duration _probeTimeoutFor(String candidate) => candidate.startsWith('https')
      // Render's free tier can take close to a minute to wake up.
      ? const Duration(seconds: 75)
      : const Duration(seconds: 2);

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
      return list.map((raw) {
        final m = raw as Map<String, dynamic>;
        final score = (m['score'] ?? const {}) as Map<String, dynamic>;
        return RemoteLive(
          matchId: m['matchId'] as String,
          teamA:
              ((m['teamA'] ?? const {}) as Map<String, dynamic>)['name']
                  as String? ??
              'Team A',
          teamB:
              ((m['teamB'] ?? const {}) as Map<String, dynamic>)['name']
                  as String? ??
              'Team B',
          battingTeamId: m['battingTeamId'] as String? ?? '',
          runs: score['runs'] as int? ?? 0,
          wickets: score['wickets'] as int? ?? 0,
          overs: score['overs'] as String? ?? '0.0',
          runRate: (score['runRate'] as num?)?.toDouble() ?? 0,
        );
      }).toList();
    } catch (_) {
      _markFailed();
      return const [];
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
    final base = await baseUrl();
    if (base == null) return false;
    try {
      final res = await http
          .put(
            Uri.parse('$base/api/matches/$matchId/ticker'),
            headers: {
              'Content-Type': 'application/json',
              'x-sync-key': kSyncKey,
            },
            body: jsonEncode({'text': text}),
          )
          .timeout(const Duration(seconds: 12));
      return res.statusCode >= 200 && res.statusCode < 300;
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
        body['error']?.toString() ?? 'Login failed (${res.statusCode})',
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
      final res = await http
          .post(
            Uri.parse('$base/api/matches/$matchId/officials'),
            headers: {
              'Content-Type': 'application/json',
              'x-sync-key': kSyncKey,
            },
            body: jsonEncode({
              'officials': officials,
              'templateKey': templateKey,
              'assigner': assigner,
            }),
          )
          .timeout(_requestTimeout);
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
    final base = await baseUrl();
    if (base == null) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$base/api/matches/$matchId/$action'),
            headers: {
              'Content-Type': 'application/json',
              'x-sync-key': kSyncKey,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 12));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// Save a full match snapshot (device is the source of truth while scoring).
  /// Tries the resolved base first, then every https candidate — a sleeping
  /// Render instance can take longer than a normal probe.
  Future<bool> saveMatch(Map<String, dynamic> payload, {required String key}) =>
      _post('/api/match', payload, key);

  /// Upload teams/players so a freshly created team or match shows up on the
  /// backend without waiting for the first ball.
  Future<bool> saveCatalog(
    Map<String, dynamic> payload, {
    required String key,
  }) => _post('/api/catalog', payload, key);

  Future<bool> _post(
    String path,
    Map<String, dynamic> payload,
    String key,
  ) async {
    final bases = <String>[];
    final resolved = await baseUrl();
    if (resolved != null) bases.add(resolved);
    for (final candidate in kApiCandidates) {
      if (candidate.startsWith('https') && !bases.contains(candidate))
        bases.add(candidate);
    }
    if (bases.isEmpty) bases.addAll(kApiCandidates);

    for (final base in bases) {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final res = await http
              .post(
                Uri.parse('$base$path'),
                headers: {
                  'Content-Type': 'application/json',
                  'x-sync-key': key,
                },
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 60));
          debugPrint('API POST $base$path -> ${res.statusCode}');
          if (res.statusCode >= 200 && res.statusCode < 300) return true;
        } catch (e) {
          debugPrint('API POST $base$path failed: $e');
          // retry once, then move to the next candidate
        }
      }
    }
    return false;
  }

  Future<bool> deleteMatch(String matchId, {required String key}) =>
      _delete('/api/match/$matchId', key);

  Future<bool> _delete(String path, String key) async {
    final base = await baseUrl();
    final bases = <String>[
      if (base != null) base,
      ...kApiCandidates.where((b) => !b.contains(base ?? '')),
    ];
    for (final b in bases.toSet()) {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final res = await http
              .delete(Uri.parse('$b$path'), headers: {'x-sync-key': key})
              .timeout(const Duration(seconds: 30));
          if (res.statusCode >= 200 && res.statusCode < 300) return true;
        } catch (_) {
          // retry once
        }
      }
    }
    return false;
  }
}
