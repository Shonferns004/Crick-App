import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';

class MatchNotesGroup {
  const MatchNotesGroup({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  factory MatchNotesGroup.fromJson(Map<String, dynamic> json) =>
      MatchNotesGroup(
        title: json['title']?.toString() ?? '',
        lines:
            (json['lines'] as List?)?.map((e) => '$e').toList() ?? const [],
      );
}

class MatchNotes {
  const MatchNotes({
    required this.groups,
    required this.ai,
    required this.summary,
  });

  final List<MatchNotesGroup> groups;
  final bool ai;
  final String summary;

  static const empty = MatchNotes(groups: [], ai: false, summary: '');

  factory MatchNotes.fromJson(Map<String, dynamic> json) => MatchNotes(
    groups:
        (json['groups'] as List?)
            ?.whereType<Map>()
            .map((e) => MatchNotesGroup.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [],
    ai: json['ai'] == true,
    summary: json['summary']?.toString() ?? '',
  );
}

class MatchNotesApi {
  MatchNotesApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;
  String? _baseCache;

  Future<MatchNotes> forMatch(String matchId) async {
    final base = _baseCache ?? await _client.baseUrl();
    if (base == null) throw Exception('Cannot reach the ActiScore server.');
    _baseCache = base;
    final res = await http
        .get(
          Uri.parse('$base/api/matches/${Uri.encodeComponent(matchId)}/notes'),
        )
        .timeout(const Duration(seconds: 25));
    if (res.statusCode >= 400) {
      throw Exception('Notes request failed (${res.statusCode}).');
    }
    final decoded = jsonDecode(res.body);
    return MatchNotes.fromJson(
      decoded is Map<String, dynamic> ? decoded : const {},
    );
  }
}
