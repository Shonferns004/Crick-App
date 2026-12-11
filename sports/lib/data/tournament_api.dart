import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';

class TournamentGroup {
  const TournamentGroup({
    required this.round,
    required this.name,
    required this.teams,
  });

  final String round;
  final String name;
  final List<String> teams;

  factory TournamentGroup.fromJson(Map<String, dynamic> json) =>
      TournamentGroup(
        round: json['round']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        teams: (json['teams'] as List?)?.map((e) => '$e').toList() ?? const [],
      );

  Map<String, dynamic> toJson() => {
    'round': round,
    'name': name,
    'teams': teams,
  };
}

class Tournament {
  const Tournament({
    required this.id,
    required this.name,
    required this.city,
    required this.ground,
    required this.organiserName,
    required this.organiserNumber,
    required this.organiserEmail,
    required this.startDate,
    required this.endDate,
    required this.category,
    required this.ballType,
    required this.pitchType,
    required this.matchTypes,
    required this.bannerUrl,
    required this.logoUrl,
    required this.teamTarget,
    required this.needsOfficials,
    required this.rounds,
    required this.groups,
    required this.heroes,
    required this.sponsors,
    required this.createdAt,
    required this.matchCount,
  });

  final String id;
  final String name;
  final String city;
  final String ground;
  final String organiserName;
  final String organiserNumber;
  final String organiserEmail;
  final DateTime? startDate;
  final DateTime? endDate;
  final String category;
  final String ballType;
  final String pitchType;
  final List<String> matchTypes;
  final String bannerUrl;
  final String logoUrl;
  final int teamTarget;
  final bool needsOfficials;
  final List<String> rounds;
  final List<TournamentGroup> groups;
  final Map<String, dynamic> heroes;
  final List<dynamic> sponsors;
  final DateTime? createdAt;
  final int matchCount;

  factory Tournament.fromJson(Map<String, dynamic> json) => Tournament(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? 'Tournament',
    city: json['city']?.toString() ?? '',
    ground: json['ground']?.toString() ?? '',
    organiserName: json['organiserName']?.toString() ?? '',
    organiserNumber: json['organiserNumber']?.toString() ?? '',
    organiserEmail: json['organiserEmail']?.toString() ?? '',
    startDate: _date(json['startDate']),
    endDate: _date(json['endDate']),
    category: json['category']?.toString() ?? 'OPEN',
    ballType: json['ballType']?.toString() ?? 'Tennis',
    pitchType: json['pitchType']?.toString() ?? 'Turf',
    matchTypes:
        (json['matchTypes'] as List?)?.map((e) => '$e').toList() ?? const [],
    bannerUrl: json['bannerUrl']?.toString() ?? '',
    logoUrl: json['logoUrl']?.toString() ?? '',
    teamTarget: (json['teamTarget'] as num?)?.toInt() ?? 0,
    needsOfficials: json['needsOfficials'] == true,
    rounds: (json['rounds'] as List?)?.map((e) => '$e').toList() ?? const [],
    groups:
        (json['groups'] as List?)
            ?.whereType<Map>()
            .map((e) => TournamentGroup.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [],
    heroes: (json['heroes'] as Map?)?.cast<String, dynamic>() ?? const {},
    sponsors: (json['sponsors'] as List?) ?? const [],
    createdAt: _date(json['createdAt']),
    matchCount: (json['matchCount'] as num?)?.toInt() ?? 0,
  );

  static DateTime? _date(Object? value) {
    final millis = (value as num?)?.toInt();
    if (millis == null || millis <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(millis);
  }

  String get dateRange {
    if (startDate == null && endDate == null) return 'Dates to be announced';
    String one(DateTime date) =>
        '${date.day.toString().padLeft(2, '0')} ${_months[date.month - 1]} ${date.year}';
    if (startDate != null && endDate != null) {
      return '${one(startDate!)} to ${one(endDate!)}';
    }
    return one(startDate ?? endDate!);
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
}

class TournamentApiException implements Exception {
  const TournamentApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class TournamentApi {
  TournamentApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;
  String? _baseCache;

  Future<String> _base() async {
    final cached = _baseCache;
    if (cached != null) return cached;
    final base = await _client.baseUrl();
    if (base == null) {
      throw const TournamentApiException('Cannot reach the ActiScore server.');
    }
    _baseCache = base;
    return base;
  }

  Future<Map<String, dynamic>> _json(
    String path,
    String token, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final base = await _base();
    final uri = Uri.parse('$base/api$path');
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
    late http.Response res;
    try {
      res = switch (method) {
        'POST' =>
          await http
              .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
              .timeout(const Duration(seconds: 25)),
        'PATCH' =>
          await http
              .patch(uri, headers: headers, body: jsonEncode(body ?? const {}))
              .timeout(const Duration(seconds: 25)),
        'DELETE' =>
          await http
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 25)),
        _ =>
          await http
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 25)),
      };
    } catch (_) {
      throw const TournamentApiException('Cannot reach the ActiScore server.');
    }
    if (res.statusCode >= 400) {
      var message = 'Request failed (${res.statusCode}).';
      try {
        final data = jsonDecode(res.body);
        if (data is Map && data['error'] != null) message = '${data['error']}';
      } catch (_) {
        // keep the generic message
      }
      throw TournamentApiException(message, res.statusCode);
    }
    if (res.body.isEmpty) return const {};
    final decoded = jsonDecode(res.body);
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  Future<List<Tournament>> list(String token, {int limit = 30}) async {
    final data = await _json('/tournaments?limit=$limit', token);
    return (data['items'] as List?)
            ?.whereType<Map>()
            .map((e) => Tournament.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [];
  }

  Future<Tournament> create(String token, Map<String, dynamic> payload) async =>
      Tournament.fromJson(
        await _json('/tournaments', token, method: 'POST', body: payload),
      );

  Future<Tournament> get(String token, String id) async => Tournament.fromJson(
    await _json('/tournaments/${Uri.encodeComponent(id)}', token),
  );

  Future<Tournament> update(
    String token,
    String id,
    Map<String, dynamic> payload,
  ) async => Tournament.fromJson(
    await _json(
      '/tournaments/${Uri.encodeComponent(id)}',
      token,
      method: 'PATCH',
      body: payload,
    ),
  );

  Future<void> delete(String token, String id) async {
    await _json(
      '/tournaments/${Uri.encodeComponent(id)}',
      token,
      method: 'DELETE',
    );
  }
}
