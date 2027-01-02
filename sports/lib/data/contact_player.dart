import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'models.dart';
import 'session_store.dart';

/// `+919876543210`, or null when [raw] is not a phone number. A number without
/// a country code belongs to [country]. Same rule as the server.
String? phoneE164(String raw, {String country = '91'}) {
  final text = raw.trim();
  var digits = text.replaceAll(RegExp(r'\D'), '');
  final international = text.startsWith('+') || text.startsWith('00');
  if (text.startsWith('00')) digits = digits.substring(2);
  if (!international) {
    if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (digits.length == 10) digits = '$country$digits';
  }
  if (digits.length < 8 || digits.length > 15) return null;
  return '+$digits';
}

/// Only the last four digits: `••••••3210`.
String maskedPhone(String phone) => phone.length < 4
    ? phone
    : '••••••${phone.substring(phone.length - 4)}';

/// Somebody the captain is about to add to a team.
class ContactPlayer {
  ContactPlayer({
    String? id,
    required this.name,
    this.phone,
    this.role = PlayerRole.batter,
  }) : id = id ?? const Uuid().v4();

  static ContactPlayer? fromJson(Object? json) {
    if (json is! Map || json['id'] == null || json['name'] == null) return null;
    return ContactPlayer(
      id: json['id'].toString(),
      name: json['name'].toString(),
      phone: json['phone']?.toString(),
      role: PlayerRole.values.firstWhere(
        (role) => role.name == json['role'],
        orElse: () => PlayerRole.batter,
      ),
    );
  }

  /// Stays the same when saving is tried again, so nobody is added twice.
  final String id;
  final String name;

  /// With country code. Stays on this phone.
  final String? phone;
  final PlayerRole role;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'role': role.name,
    if (phone != null) 'phone': phone,
  };
}

/// Why [player] may be in the list or in the team already. Only a hint: a
/// family can share one number, so the captain decides.
String? sameAsWarning(
  ContactPlayer player, {
  required Iterable<ContactPlayer> others,
  required Map<String, String> squad,
  required Map<String, String> numbers,
}) {
  final name = player.name.trim().toLowerCase();
  final phone = player.phone;
  for (final MapEntry(key: id, value: member) in squad.entries) {
    if (id == player.id) continue;
    if (phone != null && numbers[id] == phone) {
      return 'This number belongs to $member, who is already in the squad.';
    }
    if (member.trim().toLowerCase() == name) {
      return '$member is already in the squad.';
    }
  }
  for (final other in others) {
    if (other.id == player.id) continue;
    if (phone != null && other.phone == phone) {
      return 'Same number as ${other.name} in this list.';
    }
    if (other.name.trim().toLowerCase() == name) {
      return 'The same name is twice in this list.';
    }
  }
  return null;
}

/// Player numbers and players that could not be sent yet. Both are kept in the
/// protected storage of this phone, are never sent anywhere from here, and are
/// deleted on sign-out.
abstract final class PlayerPhones {
  static final _store = SessionStore();
  static const _numbersKey = 'player_numbers';
  static const _unsentKey = 'unsent_players';

  static Future<Map<String, dynamic>> _read(String key) async {
    try {
      final json = jsonDecode(await _store.read(key) ?? '{}');
      return json is Map<String, dynamic> ? json : {};
    } catch (_) {
      return {};
    }
  }

  /// Player id to number.
  static Future<Map<String, String>> numbers() async => {
    for (final entry in (await _read(_numbersKey)).entries)
      entry.key: entry.value.toString(),
  };

  static Future<void> saveNumbers(Map<String, String> added) async {
    if (added.isEmpty) return;
    await _store.write(
      _numbersKey,
      jsonEncode({...await _read(_numbersKey), ...added}),
    );
  }

  static Future<List<ContactPlayer>> unsent(String teamId) async {
    final items = (await _read(_unsentKey))[teamId];
    if (items is! List) return [];
    return items.map(ContactPlayer.fromJson).nonNulls.toList();
  }

  static Future<void> saveUnsent(
    String teamId,
    List<ContactPlayer> players,
  ) async {
    final all = await _read(_unsentKey);
    if (players.isEmpty) {
      if (all.remove(teamId) == null) return;
    } else {
      all[teamId] = [for (final player in players) player.toJson()];
    }
    await _store.write(_unsentKey, jsonEncode(all));
  }

  /// What signing out would delete from this phone for good.
  static Future<({bool numbers, bool unsent})> kept() async => (
    numbers: (await _read(_numbersKey)).isNotEmpty,
    unsent: (await _read(_unsentKey)).isNotEmpty,
  );

  static Future<void> clear() async {
    await _store.delete(_numbersKey);
    await _store.delete(_unsentKey);
  }
}
