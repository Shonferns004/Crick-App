import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api.dart';
import 'api_client.dart';

class BroadcastTheme {
  const BroadcastTheme({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.status,
    required this.version,
    required this.tokens,
    required this.canvas,
  });

  final String id;
  final String name;
  final String description;
  final String category;
  final String status;
  final int version;
  final Map<String, dynamic> tokens;
  final Map<String, dynamic> canvas;

  factory BroadcastTheme.fromJson(Map<String, dynamic> json) => BroadcastTheme(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? 'Theme',
    description: json['description'] as String? ?? '',
    category: json['category'] as String? ?? 'custom',
    status: json['status'] as String? ?? 'draft',
    version: (json['version'] as num?)?.toInt() ?? 0,
    tokens: (json['tokens'] as Map?)?.cast<String, dynamic>() ?? const {},
    canvas: (json['canvas'] as Map?)?.cast<String, dynamic>() ?? const {},
  );
}

class ThemeAssignment {
  const ThemeAssignment({
    required this.matchId,
    required this.themeId,
    required this.themeName,
    required this.versionId,
    required this.version,
    required this.snapshot,
  });

  final String matchId;
  final String? themeId;
  final String? themeName;
  final String? versionId;
  final int version;
  final Map<String, dynamic>? snapshot;

  factory ThemeAssignment.fromJson(Map<String, dynamic> json) =>
      ThemeAssignment(
        matchId: json['matchId'] as String? ?? '',
        themeId: json['themeId'] as String?,
        themeName: json['themeName'] as String?,
        versionId: json['versionId'] as String?,
        version: (json['version'] as num?)?.toInt() ?? 0,
        snapshot: (json['snapshot'] as Map?)?.cast<String, dynamic>(),
      );

  List<Map<String, dynamic>> get components {
    final list = snapshot?['components'];
    if (list is! List) return const [];
    return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }
}

class ThemeApi {
  ThemeApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<List<BroadcastTheme>> available() async {
    final base = await _client.baseUrl();
    if (base == null) return const [];
    try {
      final res = await http
          .get(Uri.parse('$base/api/themes/available'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((e) => BroadcastTheme.fromJson(e.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<ThemeAssignment?> assignment(String matchId) async {
    final base = await _client.baseUrl();
    if (base == null) return null;
    try {
      final res = await http
          .get(Uri.parse('$base/api/matches/$matchId/theme'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) return null;
      return ThemeAssignment.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> assign(String matchId, String themeId) =>
      _write(matchId, method: 'PUT', body: {'themeId': themeId});

  Future<bool> refresh(String matchId) =>
      _write(matchId, method: 'POST', suffix: '/refresh');

  Future<bool> remove(String matchId) => _write(matchId, method: 'DELETE');

  Future<bool> graphic(String matchId, String key, String action) async {
    final base = await _client.baseUrl();
    if (base == null) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$base/api/matches/$matchId/graphics/$key/$action'),
            headers: {'x-sync-key': kSyncKey},
          )
          .timeout(const Duration(seconds: 20));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _write(
    String matchId, {
    required String method,
    String suffix = '',
    Map<String, dynamic>? body,
  }) async {
    final base = await _client.baseUrl();
    if (base == null) return false;
    try {
      final uri = Uri.parse('$base/api/matches/$matchId/theme$suffix');
      final headers = {
        'Content-Type': 'application/json',
        'x-sync-key': kSyncKey,
      };
      final res = switch (method) {
        'PUT' =>
          await http
              .put(uri, headers: headers, body: jsonEncode(body))
              .timeout(const Duration(seconds: 30)),
        'POST' =>
          await http
              .post(uri, headers: headers)
              .timeout(const Duration(seconds: 30)),
        'DELETE' =>
          await http
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 30)),
        _ => throw StateError('unsupported method'),
      };
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<String?> connectionStatus() => _client.test(force: true);
}
