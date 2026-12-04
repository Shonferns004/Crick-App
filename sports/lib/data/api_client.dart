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
      ? const Duration(seconds: 40)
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

  Future<List<RemoteTicker>> tickers() async {
    final base = await baseUrl();
    if (base == null) return const [];
    try {
      final res = await http
          .get(Uri.parse('$base${ApiPaths.tickers}'))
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
