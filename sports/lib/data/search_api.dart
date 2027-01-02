import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'community_api.dart';
import 'models.dart';
import 'organiser_api.dart' show readAsViewer;

/// Somebody the search found: an account, or a player of a team without one.
class FoundPlayer {
  const FoundPlayer({
    required this.name,
    this.playerId,
    this.userId,
    this.username = '',
    this.city = '',
    this.avatarUrl = '',
    this.role = '',
    this.teams = const [],
  });

  factory FoundPlayer.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString().trim() ?? '';
    final role = text('role');
    return FoundPlayer(
      name: text('name').isEmpty ? 'Player' : text('name'),
      playerId: json['playerId']?.toString(),
      userId: json['userId']?.toString(),
      username: text('username'),
      city: text('city'),
      avatarUrl: text('avatarUrl'),
      role: PlayerRole.values.asNameMap()[role]?.label ?? role,
      teams: [
        if (json['teams'] case final List<dynamic> teams)
          for (final team in teams)
            if (team is Map) _team(team),
      ],
    );
  }

  static Team _team(Map<dynamic, dynamic> json) => Team(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    shortName: json['shortName']?.toString() ?? '',
    colorValue: (json['color'] as num?)?.toInt() ?? 0xFF1B5E20,
    city: json['city']?.toString() ?? '',
    logoUrl: json['logoUrl']?.toString() ?? '',
    captainId: json['captainPlayerId']?.toString(),
  );

  final String name;

  /// Null for somebody who has an account and is in no team.
  final String? playerId;
  final String? userId;
  final String username;
  final String city;
  final String avatarUrl;
  final String role;
  final List<Team> teams;
}

class SearchApi {
  const SearchApi();

  Future<CommunityPage<FoundPlayer>> players(
    String query, {
    int offset = 0,
  }) async {
    final json = await readAsViewer(
      '/players/search?${Uri(queryParameters: {'q': query, 'offset': '$offset'}).query}',
    );
    return (
      items: [
        if (json['items'] case final List<dynamic> items)
          for (final item in items)
            if (item is Map)
              FoundPlayer.fromJson(Map<String, dynamic>.from(item)),
      ],
      next: (json['nextOffset'] as num?)?.toInt(),
    );
  }
}

/// What was searched for on this phone, the newest first.
abstract final class RecentSearches {
  static const _key = 'recent_searches';
  static const most = 8;

  static final ValueNotifier<List<String>> all = ValueNotifier(const []);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    all.value = prefs.getStringList(_key) ?? const [];
  }

  static Future<void> add(String query) => _save([
    query,
    for (final other in all.value)
      if (other.toLowerCase() != query.toLowerCase()) other,
  ]);

  static Future<void> clear() => _save(const []);

  static Future<void> _save(List<String> queries) async {
    all.value = queries.take(most).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, all.value);
  }
}
