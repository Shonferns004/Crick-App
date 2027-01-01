import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'server_message.dart';

class DiscoveryRef {
  const DiscoveryRef({required this.id, required this.name});

  final String id;
  final String name;

  factory DiscoveryRef.fromJson(Map<String, dynamic> json) => DiscoveryRef(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
  );
}

class DiscoveryUser {
  const DiscoveryUser({
    required this.id,
    required this.username,
    required this.name,
    required this.avatarUrl,
    this.coverUrl = '',
    required this.bio,
    required this.city,
    required this.accountType,
    required this.role,
    required this.playerId,
    required this.teamId,
    required this.teamName,
    required this.followerCount,
    required this.followingCount,
    required this.mutualCount,
    required this.isFollowing,
    required this.isFollowedBy,
    required this.isBlocked,
    required this.isMuted,
    required this.similarity,
    required this.similarityReliable,
    required this.reason,
    required this.reasons,
    required this.favouriteTeams,
    required this.interests,
    required this.tournaments,
    required this.groups,
  });

  final String id;
  final String username;
  final String name;
  final String avatarUrl;
  final String coverUrl;
  final String bio;
  final String city;
  final String accountType;
  final String role;
  final String? playerId;
  final String? teamId;
  final String teamName;
  final int followerCount;
  final int followingCount;
  final int mutualCount;
  final bool isFollowing;
  final bool isFollowedBy;
  final bool isBlocked;
  final bool isMuted;
  final int? similarity;
  final bool similarityReliable;
  final String reason;
  final List<String> reasons;
  final List<DiscoveryRef> favouriteTeams;
  final List<String> interests;
  final List<String> tournaments;
  final List<DiscoveryRef> groups;

  DiscoveryUser copyWith({
    bool? isFollowing,
    bool? isBlocked,
    bool? isMuted,
    int? followerCount,
    int? followingCount,
    String? reason,
  }) => DiscoveryUser(
    id: id,
    username: username,
    name: name,
    avatarUrl: avatarUrl,
    coverUrl: coverUrl,
    bio: bio,
    city: city,
    accountType: accountType,
    role: role,
    playerId: playerId,
    teamId: teamId,
    teamName: teamName,
    followerCount: followerCount ?? this.followerCount,
    followingCount: followingCount ?? this.followingCount,
    mutualCount: mutualCount,
    isFollowing: isFollowing ?? this.isFollowing,
    isFollowedBy: isFollowedBy,
    isBlocked: isBlocked ?? this.isBlocked,
    isMuted: isMuted ?? this.isMuted,
    similarity: similarity,
    similarityReliable: similarityReliable,
    reason: reason ?? this.reason,
    reasons: reasons,
    favouriteTeams: favouriteTeams,
    interests: interests,
    tournaments: tournaments,
    groups: groups,
  );

  factory DiscoveryUser.fromJson(Map<String, dynamic> json) => DiscoveryUser(
    id: json['id'] as String? ?? '',
    username: json['username'] as String? ?? '',
    name: json['name'] as String? ?? 'Player',
    avatarUrl: json['avatarUrl'] as String? ?? '',
    coverUrl: json['coverUrl'] as String? ?? '',
    bio: json['bio'] as String? ?? '',
    city: json['city'] as String? ?? '',
    accountType: json['accountType'] as String? ?? 'player',
    role: json['role'] as String? ?? '',
    playerId: json['playerId'] as String?,
    teamId: json['teamId'] as String?,
    teamName: json['teamName'] as String? ?? '',
    followerCount: (json['followerCount'] as num?)?.toInt() ?? 0,
    followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
    mutualCount: (json['mutualCount'] as num?)?.toInt() ?? 0,
    isFollowing: json['isFollowing'] == true,
    isFollowedBy: json['isFollowedBy'] == true,
    isBlocked: json['isBlocked'] == true,
    isMuted: json['isMuted'] == true,
    similarity: (json['similarity'] as num?)?.toInt(),
    similarityReliable: json['similarityReliable'] == true,
    reason: json['reason'] as String? ?? '',
    reasons:
        (json['reasons'] as List?)?.whereType<String>().toList() ?? const [],
    favouriteTeams:
        (json['favouriteTeams'] as List?)
            ?.whereType<Map>()
            .map((e) => DiscoveryRef.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [],
    interests:
        (json['interests'] as List?)?.whereType<String>().toList() ?? const [],
    tournaments:
        (json['tournaments'] as List?)?.whereType<String>().toList() ??
        const [],
    groups:
        (json['groups'] as List?)
            ?.whereType<Map>()
            .map((e) => DiscoveryRef.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [],
  );
}

class DiscoveryPage {
  const DiscoveryPage({required this.items, required this.nextCursor});

  final List<DiscoveryUser> items;
  final String? nextCursor;

  factory DiscoveryPage.fromJson(Map<String, dynamic> json) => DiscoveryPage(
    items:
        (json['items'] as List?)
            ?.whereType<Map>()
            .map((e) => DiscoveryUser.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [],
    nextCursor: json['nextCursor'] as String?,
  );
}

class DiscoveryGroupMember {
  const DiscoveryGroupMember({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
    required this.groupRole,
  });

  final String id;
  final String name;
  final String username;
  final String role;
  final String groupRole;

  factory DiscoveryGroupMember.fromJson(Map<String, dynamic> json) =>
      DiscoveryGroupMember(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Player',
        username: json['username'] as String? ?? '',
        role: json['role'] as String? ?? '',
        groupRole: json['groupRole'] as String? ?? 'member',
      );
}

class DiscoveryGroup {
  const DiscoveryGroup({
    required this.id,
    required this.name,
    required this.slug,
    required this.description,
    required this.city,
    required this.memberCount,
    required this.isMember,
    required this.members,
  });

  final String id;
  final String name;
  final String slug;
  final String description;
  final String city;
  final int memberCount;
  final bool isMember;
  final List<DiscoveryGroupMember> members;

  factory DiscoveryGroup.fromJson(Map<String, dynamic> json) => DiscoveryGroup(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? 'Cricket group',
    slug: json['slug'] as String? ?? '',
    description: json['description'] as String? ?? '',
    city: json['city'] as String? ?? '',
    memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
    isMember: json['isMember'] == true,
    members:
        (json['members'] as List?)
            ?.whereType<Map>()
            .map(
              (e) => DiscoveryGroupMember.fromJson(e.cast<String, dynamic>()),
            )
            .toList() ??
        const [],
  );
}

class DiscoveryGroupPage {
  const DiscoveryGroupPage({required this.items, required this.nextCursor});

  final List<DiscoveryGroup> items;
  final String? nextCursor;

  factory DiscoveryGroupPage.fromJson(Map<String, dynamic> json) =>
      DiscoveryGroupPage(
        items:
            (json['items'] as List?)
                ?.whereType<Map>()
                .map((e) => DiscoveryGroup.fromJson(e.cast<String, dynamic>()))
                .toList() ??
            const [],
        nextCursor: json['nextCursor'] as String?,
      );
}

class FollowStatus {
  const FollowStatus({
    required this.userId,
    required this.isFollowing,
    required this.isFollowedBy,
    required this.followerCount,
    required this.followingCount,
    required this.mutualCount,
  });

  final String userId;
  final bool isFollowing;
  final bool isFollowedBy;
  final int followerCount;
  final int followingCount;
  final int mutualCount;

  factory FollowStatus.fromJson(Map<String, dynamic> json) => FollowStatus(
    userId: json['userId'] as String? ?? '',
    isFollowing: json['isFollowing'] == true,
    isFollowedBy: json['isFollowedBy'] == true,
    followerCount: (json['followerCount'] as num?)?.toInt() ?? 0,
    followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
    mutualCount: (json['mutualCount'] as num?)?.toInt() ?? 0,
  );
}

class DiscoverySettings {
  const DiscoverySettings({
    required this.discoverable,
    required this.locationDiscovery,
    required this.dismissedCooldownDays,
  });

  final bool discoverable;
  final bool locationDiscovery;
  final int dismissedCooldownDays;

  factory DiscoverySettings.fromJson(Map<String, dynamic> json) =>
      DiscoverySettings(
        discoverable: json['discoverable'] != false,
        locationDiscovery: json['locationDiscovery'] == true,
        dismissedCooldownDays:
            (json['dismissedCooldownDays'] as num?)?.toInt() ?? 30,
      );
}

class SocialNotification {
  const SocialNotification({
    required this.id,
    required this.type,
    required this.entityId,
    required this.isRead,
    required this.createdAt,
    required this.actorId,
    required this.actorName,
    required this.actorUsername,
    required this.actorAvatarUrl,
    this.title = '',
    this.message = '',
  });

  final String id;
  final String type;

  /// Ready-made text from the server, empty for older notifications.
  final String title;
  final String message;
  final String? entityId;
  final bool isRead;
  final int createdAt;
  final String actorId;
  final String actorName;
  final String actorUsername;
  final String actorAvatarUrl;

  factory SocialNotification.fromJson(Map<String, dynamic> json) {
    final actor = json['actor'] is Map
        ? (json['actor'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    return SocialNotification(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? '',
      entityId: json['entityId'] as String?,
      isRead: json['isRead'] == true,
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      actorId: actor['id'] as String? ?? '',
      actorName: actor['name'] as String? ?? 'Cricketer',
      actorUsername: actor['username'] as String? ?? '',
      actorAvatarUrl: actor['avatarUrl'] as String? ?? '',
      title: json['title'] as String? ?? '',
      message: json['message'] as String? ?? '',
    );
  }
}

class DiscoveryApiException implements Exception {
  const DiscoveryApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class DiscoveryApi {
  DiscoveryApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;
  String? _baseCache;

  /// Set at start-up. Gets a working access token when the server says
  /// [stale] has expired, or null when the user has to sign in again.
  static Future<String?> Function(String stale)? renewToken;

  Future<String> _base() async {
    final cached = _baseCache;
    if (cached != null) return cached;
    final base = await _client.baseUrl();
    if (base == null) {
      throw const DiscoveryApiException('Cannot reach the ActiScore server.');
    }
    _baseCache = base;
    return base;
  }

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  Future<Map<String, dynamic>> _json(
    String path,
    String token, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool canRenew = true,
  }) async {
    final base = await _base();
    final uri = Uri.parse('$base/api$path');
    late http.Response res;
    try {
      final headers = _headers(token);
      res = switch (method) {
        'POST' =>
          await http
              .post(
                uri,
                headers: headers,
                body: body == null ? null : jsonEncode(body),
              )
              .timeout(const Duration(seconds: 25)),
        'DELETE' =>
          await http
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 25)),
        'PATCH' =>
          await http
              .patch(
                uri,
                headers: headers,
                body: body == null ? null : jsonEncode(body),
              )
              .timeout(const Duration(seconds: 25)),
        _ =>
          await http
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 25)),
      };
    } catch (_) {
      throw const DiscoveryApiException(
        'Cannot reach ActiScore. Check your connection and try again.',
      );
    }
    if (res.statusCode == 401) {
      final fresh = canRenew ? await renewToken?.call(token) : null;
      if (fresh == null) {
        throw const DiscoveryApiException(
          'Your session has expired. Please sign in again.',
          401,
        );
      }
      return _json(path, fresh, method: method, body: body, canRenew: false);
    }
    Object? decoded;
    try {
      decoded = res.body.isEmpty ? null : jsonDecode(res.body);
    } on FormatException {
      decoded = null; // A proxy or hosting error page, not our server.
    }
    final data = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw DiscoveryApiException(
        serverMessage(res.statusCode, data['error']),
        res.statusCode,
      );
    }
    return data;
  }

  Future<DiscoveryPage> suggestions(
    String token, {
    String category = 'for-you',
    int limit = 20,
    String? cursor,
  }) async {
    final query = <String, String>{
      'category': category,
      'limit': '$limit',
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final path = '/discovery/suggestions?${Uri(queryParameters: query).query}';
    return DiscoveryPage.fromJson(await _json(path, token));
  }

  Future<DiscoveryPage> search(
    String token,
    String value, {
    int limit = 20,
    String? cursor,
  }) async {
    final query = <String, String>{
      'q': value,
      'limit': '$limit',
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final path = '/discovery/search?${Uri(queryParameters: query).query}';
    return DiscoveryPage.fromJson(await _json(path, token));
  }

  /// Who of these [phones] is on ActiScore. The server does not keep them.
  Future<DiscoveryPage> contacts(String token, List<String> phones) async =>
      DiscoveryPage.fromJson(
        await _json(
          '/discovery/contacts',
          token,
          method: 'POST',
          body: {'phones': phones},
        ),
      );

  Future<FollowStatus> follow(String token, String userId) async =>
      FollowStatus.fromJson(
        await _json(
          '/users/${Uri.encodeComponent(userId)}/follow',
          token,
          method: 'POST',
        ),
      );

  Future<FollowStatus> unfollow(String token, String userId) async =>
      FollowStatus.fromJson(
        await _json(
          '/users/${Uri.encodeComponent(userId)}/follow',
          token,
          method: 'DELETE',
        ),
      );

  Future<FollowStatus> followStatus(String token, String userId) async =>
      FollowStatus.fromJson(
        await _json(
          '/users/${Uri.encodeComponent(userId)}/follow-status',
          token,
        ),
      );

  Future<void> dismiss(String token, String userId) async {
    await _json(
      '/discovery/dismiss/${Uri.encodeComponent(userId)}',
      token,
      method: 'POST',
    );
  }

  Future<void> recordEvent(
    String token,
    String event, {
    String? targetUserId,
    String category = '',
  }) async {
    try {
      await _json(
        '/discovery/events',
        token,
        method: 'POST',
        body: {
          'event': event,
          'targetUserId': ?targetUserId,
          'category': category,
        },
      );
    } catch (_) {
      // Analytics must never block the discovery experience.
    }
  }

  Future<DiscoveryPage> myFollowing(
    String token, {
    int limit = 30,
    String? cursor,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final path = '/discovery/following?${Uri(queryParameters: query).query}';
    return DiscoveryPage.fromJson(await _json(path, token));
  }

  Future<DiscoveryPage> followers(
    String token,
    String userId, {
    int limit = 30,
    String? cursor,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final path =
        '/users/${Uri.encodeComponent(userId)}/followers?${Uri(queryParameters: query).query}';
    return DiscoveryPage.fromJson(await _json(path, token));
  }

  Future<DiscoveryPage> following(
    String token,
    String userId, {
    int limit = 30,
    String? cursor,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final path =
        '/users/${Uri.encodeComponent(userId)}/following?${Uri(queryParameters: query).query}';
    return DiscoveryPage.fromJson(await _json(path, token));
  }

  Future<DiscoveryPage> mutualFollowers(
    String token,
    String userId, {
    int limit = 20,
  }) async {
    final path =
        '/users/${Uri.encodeComponent(userId)}/mutual-followers?limit=$limit';
    return DiscoveryPage.fromJson(await _json(path, token));
  }

  Future<Map<String, dynamic>> myCricketProfile(String token) async =>
      _json('/me/cricket-profile', token);

  Future<Map<String, dynamic>> updateCricketProfile(
    String token,
    Map<String, dynamic> body,
  ) async => _json('/me/cricket-profile', token, method: 'PATCH', body: body);

  Future<Map<String, dynamic>> options(String token) async =>
      _json('/discovery/options', token);

  Future<DiscoveryUser> profile(String token, String userId) async =>
      DiscoveryUser.fromJson(
        await _json('/users/${Uri.encodeComponent(userId)}', token),
      );

  Future<List<SocialNotification>> notifications(
    String token, {
    int limit = 30,
  }) async {
    final data = await _json('/notifications?limit=$limit', token);
    return (data['items'] as List?)
            ?.whereType<Map>()
            .map((e) => SocialNotification.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [];
  }

  Future<void> markNotificationsRead(String token) async {
    await _json('/notifications/read', token, method: 'POST');
  }

  Future<DiscoveryGroupPage> groups(
    String token, {
    int limit = 20,
    String? cursor,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    return DiscoveryGroupPage.fromJson(
      await _json('/groups?${Uri(queryParameters: query).query}', token),
    );
  }

  Future<DiscoveryGroup> group(String token, String groupId) async =>
      DiscoveryGroup.fromJson(
        await _json('/groups/${Uri.encodeComponent(groupId)}', token),
      );

  Future<DiscoveryGroup> createGroup(
    String token, {
    required String name,
    String description = '',
    String city = '',
  }) async => DiscoveryGroup.fromJson(
    await _json(
      '/groups',
      token,
      method: 'POST',
      body: {'name': name, 'description': description, 'city': city},
    ),
  );

  Future<DiscoveryGroup> joinGroup(String token, String groupId) async =>
      DiscoveryGroup.fromJson(
        await _json(
          '/groups/${Uri.encodeComponent(groupId)}/join',
          token,
          method: 'POST',
        ),
      );

  Future<void> leaveGroup(String token, String groupId) async {
    await _json(
      '/groups/${Uri.encodeComponent(groupId)}/join',
      token,
      method: 'DELETE',
    );
  }

  Future<List<DiscoveryUser>> blockedUsers(String token) async {
    final data = await _json('/discovery/blocked', token);
    return (data['items'] as List?)
            ?.whereType<Map>()
            .map((e) => DiscoveryUser.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [];
  }

  Future<List<DiscoveryUser>> mutedUsers(String token) async {
    final data = await _json('/discovery/muted', token);
    return (data['items'] as List?)
            ?.whereType<Map>()
            .map((e) => DiscoveryUser.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [];
  }

  Future<void> block(String token, String userId) async {
    await _json(
      '/users/${Uri.encodeComponent(userId)}/block',
      token,
      method: 'POST',
    );
  }

  Future<void> unblock(String token, String userId) async {
    await _json(
      '/users/${Uri.encodeComponent(userId)}/block',
      token,
      method: 'DELETE',
    );
  }

  Future<void> mute(String token, String userId) async {
    await _json(
      '/users/${Uri.encodeComponent(userId)}/mute',
      token,
      method: 'POST',
    );
  }

  Future<void> unmute(String token, String userId) async {
    await _json(
      '/users/${Uri.encodeComponent(userId)}/mute',
      token,
      method: 'DELETE',
    );
  }

  Future<DiscoverySettings> settings(String token) async =>
      DiscoverySettings.fromJson(await _json('/discovery/settings', token));

  Future<DiscoverySettings> updateSettings(
    String token, {
    bool? discoverable,
    bool? locationDiscovery,
    int? dismissedCooldownDays,
  }) async => DiscoverySettings.fromJson(
    await _json(
      '/discovery/settings',
      token,
      method: 'PATCH',
      body: {
        'discoverable': ?discoverable,
        'locationDiscovery': ?locationDiscovery,
        'dismissedCooldownDays': ?dismissedCooldownDays,
      },
    ),
  );

  Future<void> refresh(String token) async {
    await _json('/discovery/refresh', token, method: 'POST');
  }
}
