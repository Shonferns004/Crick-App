import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Local follow graph. The app has no social backend yet, so followed player
/// ids are stored on the device and used to build the friends/live feed.
class FollowStore {
  static const _key = 'followed_players_v1';

  Future<Set<String>> ids() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return <String>{};
    try {
      final list = jsonDecode(raw);
      if (list is! List) return <String>{};
      return list.whereType<String>().toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<bool> isFollowing(String playerId) async {
    final current = await ids();
    return current.contains(playerId);
  }

  Future<Set<String>> toggle(String playerId) async {
    final current = await ids();
    if (!current.add(playerId)) current.remove(playerId);
    await _save(current);
    return current;
  }

  Future<void> follow(String playerId) async {
    final current = await ids();
    current.add(playerId);
    await _save(current);
  }

  Future<void> unfollow(String playerId) async {
    final current = await ids();
    current.remove(playerId);
    await _save(current);
  }

  Future<void> _save(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(ids.toList()));
  }
}
