import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api.dart';
import 'server_message.dart';

/// Error returned by the V2 `/api/v1` surface.
class V1ApiException implements Exception {
  const V1ApiException(
    this.message, {
    this.code = 'UNKNOWN',
    this.status,
    this.retryAfterSeconds,
  });

  final String message;
  final String code;
  final int? status;
  final int? retryAfterSeconds;

  @override
  String toString() => message;
}

class V1User {
  const V1User({
    required this.id,
    this.name = '',
    this.username = '',
    this.email = '',
    this.phoneE164 = '',
    this.role = 'player',
    this.onboardingCompleted = false,
    this.termsVersion,
    this.avatarUrl = '',
  });

  final String id;
  final String name;
  final String username;
  final String email;
  final String phoneE164;
  final String role;
  final bool onboardingCompleted;
  final String? termsVersion;

  /// A photo or one of the cartoon cricketers; empty without a picture.
  final String avatarUrl;

  factory V1User.fromJson(Map<String, dynamic> json) => V1User(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    username: json['username']?.toString() ?? '',
    email: json['email']?.toString() ?? '',
    phoneE164: json['phoneE164']?.toString() ?? '',
    role: json['role']?.toString() ?? 'player',
    onboardingCompleted: json['onboardingCompleted'] == true,
    termsVersion: json['termsVersion']?.toString(),
    avatarUrl: json['avatarUrl']?.toString() ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'username': username,
    'email': email,
    'phoneE164': phoneE164,
    'role': role,
    'onboardingCompleted': onboardingCompleted,
    'termsVersion': termsVersion,
    'avatarUrl': avatarUrl,
  };

  V1User copyWith({
    String? name,
    String? username,
    bool? onboardingCompleted,
    String? avatarUrl,
  }) => V1User(
        id: id,
        name: name ?? this.name,
        username: username ?? this.username,
        email: email,
        phoneE164: phoneE164,
        role: role,
        onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
        termsVersion: termsVersion,
        avatarUrl: avatarUrl ?? this.avatarUrl,
      );
}

/// Address the server gives a WhatsApp sign-up until a real one is added.
bool isPlaceholderEmail(String email) =>
    email.trim().toLowerCase().endsWith('@phone.actiscore.local');

/// Null when [raw] looks like an email address, otherwise what to tell the user.
String? validateEmail(String raw) {
  final email = raw.trim();
  if (email.isEmpty) return 'Email is required.';
  final valid = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@.]{2,}$').hasMatch(email);
  return valid && !isPlaceholderEmail(email)
      ? null
      : 'Enter a valid email address.';
}

/// Answer to "is this username free?".
class UsernameCheck {
  const UsernameCheck({required this.available, this.suggestion});

  final bool available;

  /// A free username to offer when the requested one is taken.
  final String? suggestion;
}

class V1Session {
  const V1Session({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
    this.newUser = false,
    this.onboardingRequired = false,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final V1User user;
  final bool newUser;
  final bool onboardingRequired;

  factory V1Session.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'] is Map
        ? Map<String, dynamic>.from(json['user'] as Map)
        : const <String, dynamic>{};
    final user = V1User.fromJson(userMap);
    return V1Session(
      accessToken: json['accessToken']?.toString() ?? '',
      refreshToken: json['refreshToken']?.toString() ?? '',
      expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 900,
      user: user,
      newUser: json['newUser'] == true,
      onboardingRequired:
          json['onboardingRequired'] == true || !user.onboardingCompleted,
    );
  }
}

class OtpChallenge {
  const OtpChallenge({
    required this.challengeId,
    required this.phoneMasked,
    required this.expiresAt,
    required this.resendAt,
  });

  final String challengeId;
  final String phoneMasked;
  final int expiresAt;
  final int resendAt;

  factory OtpChallenge.fromJson(Map<String, dynamic> json) => OtpChallenge(
    challengeId: json['challengeId']?.toString() ?? '',
    phoneMasked: json['phoneMasked']?.toString() ?? '',
    expiresAt: (json['expiresAt'] as num?)?.toInt() ?? 0,
    resendAt: (json['resendAt'] as num?)?.toInt() ?? 0,
  );

  int resendSecondsFromNow([DateTime? now]) {
    final current = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final diff = resendAt - current;
    if (diff <= 0) return 0;
    return (diff / 1000).ceil();
  }
}

/// Client for `/api/v1` OTP auth + onboarding + public tournament reads.
class V1Api {
  V1Api({
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client(),
       _base = (baseUrl ?? kApiBaseUrl).replaceAll(RegExp(r'/+$'), '');

  final http.Client _client;
  final String _base;
  final Duration timeout;

  Uri _uri(String path) => Uri.parse('$_base/api/v1$path');

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final headers = <String, String>{
      'accept': 'application/json',
      if (body != null) 'content-type': 'application/json',
      if (token != null && token.isNotEmpty) 'authorization': 'Bearer $token',
    };
    try {
      final uri = _uri(path);
      final encoded = body == null ? null : jsonEncode(body);
      late http.Response res;
      switch (method) {
        case 'GET':
          res = await _client.get(uri, headers: headers).timeout(timeout);
        case 'PATCH':
          res = await _client
              .patch(uri, headers: headers, body: encoded)
              .timeout(timeout);
        case 'POST':
          res = await _client
              .post(uri, headers: headers, body: encoded)
              .timeout(timeout);
        case 'DELETE':
          res = await _client.delete(uri, headers: headers).timeout(timeout);
        default:
          res = await _client.get(uri, headers: headers).timeout(timeout);
      }
      final decoded = res.body.isEmpty ? null : jsonDecode(res.body);
      final map = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
      if (res.statusCode >= 200 && res.statusCode < 300) return map;
      final err = map['error'];
      if (err is Map) {
        final details = err['details'];
        throw V1ApiException(
          serverMessage(res.statusCode, err['message']),
          code: err['code']?.toString() ?? 'ERROR',
          status: res.statusCode,
          retryAfterSeconds: details is Map
              ? (details['retryAfterSeconds'] as num?)?.toInt()
              : null,
        );
      }
      throw V1ApiException(
        serverMessage(res.statusCode, null),
        code: 'HTTP_${res.statusCode}',
        status: res.statusCode,
      );
    } on V1ApiException {
      rethrow;
    } on TimeoutException {
      throw const V1ApiException(
        'The server took too long to respond. Please try again.',
        code: 'TIMEOUT',
      );
    } catch (_) {
      throw const V1ApiException(
        'Cannot reach ActiScore. Check your connection and try again.',
        code: 'NETWORK',
      );
    }
  }

  Future<OtpChallenge> sendOtp({required String phone}) async {
    final json = await _send('POST', '/auth/otp/send', body: {'phone': phone});
    return OtpChallenge.fromJson(json);
  }

  Future<OtpChallenge> resendOtp({required String challengeId}) async {
    final json = await _send(
      'POST',
      '/auth/otp/resend',
      body: {'challengeId': challengeId},
    );
    return OtpChallenge.fromJson(json);
  }

  Future<V1Session> verifyOtp({
    required String challengeId,
    required String code,
  }) async {
    final json = await _send(
      'POST',
      '/auth/otp/verify',
      body: {'challengeId': challengeId, 'code': code},
    );
    return V1Session.fromJson(json);
  }

  Future<V1User> completeOnboarding({
    required String accessToken,
    required String name,
    String? username,
    String? email,
    String termsVersion = 'v1',
  }) async {
    final json = await _send(
      'POST',
      '/auth/onboarding',
      token: accessToken,
      body: {
        'name': name,
        if (username != null && username.trim().isNotEmpty)
          'username': username.trim().toLowerCase(),
        if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
        'termsVersion': termsVersion,
      },
    );
    final user = json['user'];
    return V1User.fromJson(
      user is Map ? Map<String, dynamic>.from(user) : const {},
    );
  }

  Future<UsernameCheck> checkUsername(
    String username, {
    String name = '',
    String? accessToken,
  }) async {
    final query = Uri(
      queryParameters: {'username': username, 'name': name},
    ).query;
    final json = await _send(
      'GET',
      '/auth/username-check?$query',
      token: accessToken,
    );
    return UsernameCheck(
      available: json['available'] == true,
      suggestion: json['suggestion']?.toString(),
    );
  }

  static V1User _userFrom(Map<String, dynamic> json) {
    final user = json['user'];
    return V1User.fromJson(
      user is Map ? Map<String, dynamic>.from(user) : const {},
    );
  }

  Future<V1User> fetchMe(String accessToken) async =>
      _userFrom(await _send('GET', '/me', token: accessToken));

  Future<V1User> updateMe({
    required String accessToken,
    required String name,
    required String username,
    required String email,
  }) async => _userFrom(
    await _send(
      'PATCH',
      '/me',
      token: accessToken,
      body: {'name': name, 'username': username, 'email': email},
    ),
  );

  Future<V1Session> refresh({required String refreshToken}) async {
    final json = await _send(
      'POST',
      '/auth/refresh',
      body: {'refreshToken': refreshToken},
    );
    return V1Session.fromJson(json);
  }

  Future<void> logout({required String refreshToken}) async {
    if (refreshToken.isEmpty) return;
    await _send('POST', '/auth/logout', body: {'refreshToken': refreshToken});
  }

  Future<Map<String, dynamic>> fetchPublicTournament(String id) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(id)}',
    );
    final t = json['tournament'];
    return t is Map ? Map<String, dynamic>.from(t) : <String, dynamic>{};
  }

  /* -------------------------------------------- Phase 4/5/6 client calls */

  static List<Map<String, dynamic>> _items(dynamic raw) {
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listMyTeams(String accessToken) async {
    final json = await _send('GET', '/me/teams', token: accessToken);
    return _items(json['items']);
  }

  Future<Map<String, dynamic>> fetchTeam(String teamId) async {
    final json = await _send('GET', '/teams/${Uri.encodeComponent(teamId)}');
    final team = json['team'];
    return team is Map ? Map<String, dynamic>.from(team) : <String, dynamic>{};
  }

  /// Grounds players have used or added; [query] also looks in other cities.
  Future<List<Map<String, dynamic>>> searchGrounds({
    required String city,
    String query = '',
  }) async {
    final params = Uri(queryParameters: {'city': city, 'q': query}).query;
    final json = await _send('GET', '/grounds?$params');
    return _items(json['items']);
  }

  Future<void> addGround({
    required String accessToken,
    required String name,
    required String city,
    String photoUrl = '',
  }) async {
    await _send(
      'POST',
      '/grounds',
      token: accessToken,
      body: {
        'name': name,
        'city': city,
        if (photoUrl.isNotEmpty) 'photoUrl': photoUrl,
      },
    );
  }

  Future<Map<String, dynamic>> createTeam({
    required String accessToken,
    required String name,
    String? shortName,
  }) async {
    final json = await _send(
      'POST',
      '/teams',
      token: accessToken,
      body: {
        'name': name,
        if (shortName != null && shortName.trim().isNotEmpty)
          'shortName': shortName.trim().toUpperCase(),
      },
    );
    final team = json['team'];
    return team is Map ? Map<String, dynamic>.from(team) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> addTeamPlayer({
    required String accessToken,
    required String teamId,
    required String name,
    String role = 'batter',
  }) async {
    final json = await _send(
      'POST',
      '/teams/${Uri.encodeComponent(teamId)}/players',
      token: accessToken,
      body: {'name': name, 'role': role},
    );
    final player = json['player'];
    return player is Map ? Map<String, dynamic>.from(player) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> submitTournamentRegistration({
    required String accessToken,
    required String tournamentId,
    required String teamId,
    required List<String> playerIds,
  }) async {
    final json = await _send(
      'POST',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/registrations',
      token: accessToken,
      body: {'teamId': teamId, 'playerIds': playerIds},
    );
    final reg = json['registration'];
    return reg is Map ? Map<String, dynamic>.from(reg) : <String, dynamic>{};
  }

  /// Entries of the signed-in user's teams in this tournament.
  Future<List<Map<String, dynamic>>> fetchMyEntries(
    String accessToken,
    String tournamentId,
  ) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/my-registrations',
      token: accessToken,
    );
    return _items(json['items']);
  }

  Future<List<Map<String, dynamic>>> fetchFixtures(String tournamentId) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/fixtures',
    );
    return _items(json['items']);
  }

  Future<List<Map<String, dynamic>>> fetchStandings(String tournamentId) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/standings',
    );
    return _items(json['rows']);
  }

  /* ------------------------------------------- Phase 10: community/store/watch */

  Future<List<Map<String, dynamic>>> fetchPosts({String? kind, int limit = 20}) async {
    final query = <String, String>{
      'limit': '$limit',
      if (kind != null && kind.isNotEmpty) 'kind': kind,
    };
    final json = await _send('GET', '/posts?${Uri(queryParameters: query).query}');
    return _items(json['items']);
  }

  Future<Map<String, dynamic>> createPost({
    required String accessToken,
    String kind = 'community',
    required String title,
    required String body,
    String? tag,
  }) async {
    final json = await _send(
      'POST',
      '/posts',
      token: accessToken,
      body: {
        'kind': kind,
        'title': title,
        'body': body,
        if (tag != null && tag.trim().isNotEmpty) 'tag': tag.trim(),
      },
    );
    final post = json['post'];
    return post is Map ? Map<String, dynamic>.from(post) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> fetchPost(String postId) async {
    final json = await _send('GET', '/posts/${Uri.encodeComponent(postId)}');
    return {
      'post': json['post'] is Map ? Map<String, dynamic>.from(json['post'] as Map) : <String, dynamic>{},
      'comments': _items(json['comments']),
    };
  }

  Future<void> deletePost({required String accessToken, required String postId}) async {
    await _send('DELETE', '/posts/${Uri.encodeComponent(postId)}', token: accessToken);
  }

  Future<Map<String, dynamic>> togglePostLike({required String accessToken, required String postId}) async {
    final json = await _send('POST', '/posts/${Uri.encodeComponent(postId)}/like', token: accessToken);
    return {'liked': json['liked'] == true, 'likes': (json['likes'] as num?)?.toInt() ?? 0};
  }

  Future<List<Map<String, dynamic>>> fetchComments(String postId) async {
    final json = await _send('GET', '/posts/${Uri.encodeComponent(postId)}/comments');
    return _items(json['items']);
  }

  Future<Map<String, dynamic>> addComment({
    required String accessToken,
    required String postId,
    required String body,
  }) async {
    final json = await _send(
      'POST',
      '/posts/${Uri.encodeComponent(postId)}/comments',
      token: accessToken,
      body: {'body': body},
    );
    final comment = json['comment'];
    return comment is Map ? Map<String, dynamic>.from(comment) : <String, dynamic>{};
  }

  Future<void> deleteComment({required String accessToken, required String commentId}) async {
    await _send('DELETE', '/comments/${Uri.encodeComponent(commentId)}', token: accessToken);
  }

  Future<Map<String, dynamic>> reportContent({
    required String accessToken,
    required String entityType,
    required String entityId,
    String reason = '',
  }) async {
    final json = await _send(
      'POST',
      '/reports',
      token: accessToken,
      body: {'entityType': entityType, 'entityId': entityId, 'reason': reason},
    );
    final report = json['report'];
    return report is Map ? Map<String, dynamic>.from(report) : <String, dynamic>{};
  }

  Future<List<Map<String, dynamic>>> fetchProducts() async {
    final json = await _send('GET', '/products');
    return _items(json['items']);
  }

  Future<Map<String, dynamic>> createOrder({
    required String accessToken,
    required List<Map<String, dynamic>> items,
  }) async {
    final json = await _send(
      'POST',
      '/orders',
      token: accessToken,
      body: {'items': items},
    );
    final order = json['order'];
    return {
      if (order is Map) ...Map<String, dynamic>.from(order),
      'note': json['note']?.toString() ?? '',
    };
  }

  Future<List<Map<String, dynamic>>> fetchMyOrders(String accessToken) async {
    final json = await _send('GET', '/me/orders', token: accessToken);
    return _items(json['items']);
  }

  Future<List<Map<String, dynamic>>> fetchMyEntitlements(String accessToken) async {
    final json = await _send('GET', '/me/entitlements', token: accessToken);
    return _items(json['items']);
  }

  /// A page anyone may read, also without an account.
  Future<Map<String, dynamic>> fetchPublic(String path) => _send('GET', path);

  Future<void> postPublic(String path, Map<String, dynamic> body) =>
      _send('POST', path, body: body);

  Future<List<Map<String, dynamic>>> fetchLiveStreams() async {
    final json = await _send('GET', '/streams');
    return _items(json['items']);
  }

  Future<List<Map<String, dynamic>>> fetchPublicTournamentAnnouncements(
    String tournamentId,
  ) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/announcements',
    );
    return _items(json['items']);
  }

  Future<List<Map<String, dynamic>>> fetchPublicTournamentTeams(
    String tournamentId,
  ) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/teams',
    );
    return _items(json['items']);
  }

  Future<Map<String, dynamic>> fetchTournamentRules(String tournamentId) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/rules',
    );
    final rules = json['rules'];
    return rules is Map ? Map<String, dynamic>.from(rules) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> fetchTournamentAccess({
    required String tournamentId,
    String? accessToken,
  }) async {
    final json = await _send(
      'GET',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/access',
      token: accessToken,
    );
    final access = json['access'];
    return access is Map ? Map<String, dynamic>.from(access) : <String, dynamic>{};
  }
}
