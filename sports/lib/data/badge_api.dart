import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';

class AwardedBadge {
  const AwardedBadge({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.imageUrl,
    required this.color,
    required this.matchId,
    required this.earnedAt,
    this.playerName = '',
  });

  final String id;
  final String name;
  final String description;
  final String icon;
  final String imageUrl;
  final String color;
  final String matchId;
  final int earnedAt;
  final String playerName;

  DateTime? get earnedDate =>
      earnedAt > 0 ? DateTime.fromMillisecondsSinceEpoch(earnedAt) : null;

  factory AwardedBadge.fromJson(Map<String, dynamic> json) => AwardedBadge(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? 'Badge',
    description: json['description']?.toString() ?? '',
    icon: json['icon']?.toString() ?? '🏅',
    imageUrl: json['imageUrl']?.toString() ?? '',
    color: json['color']?.toString() ?? '#E8A317',
    matchId: json['matchId']?.toString() ?? '',
    earnedAt: (json['earnedAt'] as num?)?.toInt() ?? 0,
    playerName: json['playerName']?.toString() ?? '',
  );
}

class BadgeApi {
  BadgeApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;
  String? _baseCache;

  Future<Map<String, dynamic>> _get(String path, String? token) async {
    final base = _baseCache ?? await _client.baseUrl();
    if (base == null) throw Exception('Cannot reach the ActiScore server.');
    _baseCache = base;
    final res = await http
        .get(
          Uri.parse('$base/api$path'),
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 25));
    if (res.statusCode >= 400) {
      throw Exception('Badge request failed (${res.statusCode}).');
    }
    final decoded = jsonDecode(res.body);
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  List<AwardedBadge> _items(Map<String, dynamic> data) =>
      (data['items'] as List?)
          ?.whereType<Map>()
          .map((e) => AwardedBadge.fromJson(e.cast<String, dynamic>()))
          .toList() ??
      const [];

  Future<List<AwardedBadge>> mine(String token) async =>
      _items(await _get('/me/badges', token));

  Future<List<AwardedBadge>> forMatch(String matchId) async => _items(
    await _get('/matches/${Uri.encodeComponent(matchId)}/badges', null),
  );
}
