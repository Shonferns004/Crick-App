import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'session_store.dart';
import 'v1_api.dart';

/// Social layer for Community and Looking For plus the demo store cart.
///
/// Posts, likes and reports are persisted on the server via `/api/v1` when an
/// account is signed in. A small SharedPreferences cache is kept for offline
/// reads and as a fallback when the server is unreachable.
enum PostKind { community, looking }

enum LookingTag { players, team, umpire, scorer, ground }

class SocialPost {
  const SocialPost({
    required this.id,
    required this.kind,
    required this.author,
    required this.title,
    required this.body,
    this.tag,
    this.likes = 0,
    this.createdAt,
    this.commentCount = 0,
  });

  final String id;
  final PostKind kind;
  final String author;
  final String title;
  final String body;
  final LookingTag? tag;
  final int likes;
  final DateTime? createdAt;
  final int commentCount;

  SocialPost copyWith({int? likes}) => SocialPost(
    id: id,
    kind: kind,
    author: author,
    title: title,
    body: body,
    tag: tag,
    likes: likes ?? this.likes,
    createdAt: createdAt,
    commentCount: commentCount,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'author': author,
    'title': title,
    'body': body,
    'tag': tag?.name,
    'likes': likes,
    'createdAt': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
  };

  static SocialPost fromJson(Map<String, Object?> m) => SocialPost(
    id: m['id'] as String,
    kind: PostKind.values.firstWhere(
      (e) => e.name == m['kind'],
      orElse: () => PostKind.community,
    ),
    author: m['author'] as String? ?? 'Player',
    title: m['title'] as String? ?? '',
    body: m['body'] as String? ?? '',
    tag: m['tag'] == null
        ? null
        : LookingTag.values.firstWhere(
            (e) => e.name == m['tag'],
            orElse: () => LookingTag.players,
          ),
    likes: (m['likes'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (m['createdAt'] as num?)?.toInt() ?? 0,
    ),
    commentCount: (m['commentCount'] as num?)?.toInt() ?? 0,
  );

  /// Map a server post payload (camelCase) into the UI model.
  static SocialPost fromServer(Map<String, dynamic> m) => SocialPost(
    id: m['id']?.toString() ?? '',
    kind: PostKind.values.firstWhere(
      (e) => e.name == m['kind']?.toString(),
      orElse: () => PostKind.community,
    ),
    author: m['author']?.toString() ?? 'Player',
    title: m['title']?.toString() ?? '',
    body: m['body']?.toString() ?? '',
    tag: m['tag'] == null
        ? null
        : LookingTag.values.firstWhere(
            (e) => e.name == m['tag'].toString(),
            orElse: () => LookingTag.players,
          ),
    likes: (m['likes'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (m['createdAt'] as num?)?.toInt() ?? 0,
    ),
    commentCount: (m['commentCount'] as num?)?.toInt() ?? 0,
  );
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.icon,
  });
  final String id;
  final String name;
  final String category;
  final int price;
  final String icon; // emoji stand-in until real product photography exists
}

class SocialStore {
  SocialStore({
    V1Api? api,
    SessionStore? sessions,
    this.forceRemote = false,
    this.tokenOverride,
  }) : _api = api ?? V1Api(),
       _sessions = sessions ?? SessionStore();

  final V1Api _api;
  final SessionStore _sessions;

  /// Bypass the flutter_tester local fallback (used by unit tests).
  final bool forceRemote;
  final String? tokenOverride;

  static const _postsKey = 'social_posts_v1';
  static const _cacheKey = 'social_posts_cache_v2';
  static const _cartKey = 'store_cart_v1';

  bool get _testMode =>
      !forceRemote &&
      (Platform.environment['FLUTTER_TEST'] == 'true' ||
          Platform.executable.toLowerCase().contains('flutter_tester'));

  Future<String> _token() async =>
      tokenOverride ?? (await _sessions.read('access_token')) ?? '';

  Future<List<SocialPost>> posts({String? kind}) async {
    if (_testMode) return _localPosts();
    try {
      final rows = await _api.fetchPosts(kind: kind, limit: 50);
      final mapped = rows.map(SocialPost.fromServer).toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey,
        jsonEncode(mapped.map((e) => e.toJson()).toList()),
      );
      return mapped;
    } catch (_) {
      return _cachedOrSeed();
    }
  }

  Future<List<SocialPost>> _localPosts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_postsKey);
    if (raw == null || raw.isEmpty) return _seed();
    final decoded = jsonDecode(raw) as List;
    return decoded
        .map((e) => SocialPost.fromJson(Map<String, Object?>.from(e as Map)))
        .toList();
  }

  Future<List<SocialPost>> _cachedOrSeed() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return _seed();
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .map((e) => SocialPost.fromJson(Map<String, Object?>.from(e as Map)))
          .toList();
    } catch (_) {
      return _seed();
    }
  }

  Future<void> saveAll(List<SocialPost> posts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _postsKey,
      jsonEncode(posts.map((e) => e.toJson()).toList()),
    );
  }

  /// Publish a post. Uses the server when signed in, otherwise the local list.
  Future<void> add(SocialPost post) async {
    if (!_testMode) {
      final token = await _token();
      if (token.isNotEmpty) {
        try {
          await _api.createPost(
            accessToken: token,
            kind: post.kind.name,
            title: post.title,
            body: post.body,
            tag: post.tag?.name,
          );
          return;
        } catch (_) {
          // Fall through to local persistence so the composer never loses text.
        }
      }
    }
    final all = await _localPosts();
    await saveAll([post, ...all]);
  }

  /// Toggle a like on the server; falls back to local increment when offline.
  Future<void> like(String id) async {
    if (!_testMode) {
      final token = await _token();
      if (token.isNotEmpty && !id.startsWith('seed')) {
        try {
          await _api.togglePostLike(accessToken: token, postId: id);
          return;
        } catch (_) {
          // fall through to local behaviour
        }
      }
    }
    final all = await _localPosts();
    await saveAll(
      all.map((p) => p.id == id ? p.copyWith(likes: p.likes + 1) : p).toList(),
    );
  }

  /// Create a post and return the server row (or null when stored locally).
  Future<SocialPost?> createOnServer(SocialPost post) async {
    final token = await _token();
    if (token.isEmpty) {
      await add(post);
      return null;
    }
    final json = await _api.createPost(
      accessToken: token,
      kind: post.kind.name,
      title: post.title,
      body: post.body,
      tag: post.tag?.name,
    );
    return SocialPost.fromServer(json);
  }

  Future<void> report({
    required String entityType,
    required String entityId,
    String reason = '',
  }) async {
    final token = await _token();
    if (token.isEmpty) return;
    await _api.reportContent(
      accessToken: token,
      entityType: entityType,
      entityId: entityId,
      reason: reason,
    );
  }

  /// Submit the local cart as a demo order (server computes totals).
  Future<Map<String, dynamic>?> checkoutDemo(Map<String, int> cart) async {
    final token = await _token();
    if (token.isEmpty || cart.isEmpty) return null;
    final items = cart.entries
        .map((e) => <String, dynamic>{'productId': e.key, 'quantity': e.value})
        .toList();
    return _api.createOrder(accessToken: token, items: items);
  }

  Future<Map<String, int>> cart() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cartKey);
    if (raw == null || raw.isEmpty) return {};
    return (jsonDecode(raw) as Map).map(
      (k, v) => MapEntry(k as String, (v as num).toInt()),
    );
  }

  Future<void> saveCart(Map<String, int> cart) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cartKey, jsonEncode(cart));
  }

  List<SocialPost> _seed() => [
    SocialPost(
      id: 'seed1',
      kind: PostKind.community,
      author: 'Riverside XI',
      title: 'Sunday league result',
      body: 'Chased 148 in 18.2 overs. Kabir 64* off 41, and the new ball pair bowled 6 maidens between them.',
      likes: 12,
      createdAt: DateTime.now().subtract(const Duration(hours: 3)),
    ),
    SocialPost(
      id: 'seed2',
      kind: PostKind.community,
      author: 'Nadia K.',
      title: 'Looking for a scorer this weekend',
      body: 'U-16 district match at Oval Maidan, Saturday 9am. Phone scoring is fine, we will share the link.',
      likes: 5,
      createdAt: DateTime.now().subtract(const Duration(hours: 9)),
    ),
    SocialPost(
      id: 'seed3',
      kind: PostKind.looking,
      author: 'Sunil R.',
      title: 'Left-arm spinner available',
      body: 'Available for club matches in and around Pune on weekends. 24 wickets last season, can bat at 8.',
      tag: LookingTag.players,
      likes: 8,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
    SocialPost(
      id: 'seed4',
      kind: PostKind.looking,
      author: 'Green Park CC',
      title: 'Need an umpire, Sunday 10am',
      body: 'Friendly 25-over game. Ground is booked, we cover travel and lunch.',
      tag: LookingTag.umpire,
      likes: 3,
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
    ),
  ];

  static const products = <Product>[
    Product(id: 'bat1', name: 'English Willow Bat', category: 'Bats', price: 8499, icon: '🏏'),
    Product(id: 'bat2', name: 'Kashmir Willow Bat', category: 'Bats', price: 1899, icon: '🏏'),
    Product(id: 'ball1', name: 'Leather Match Ball', category: 'Balls', price: 899, icon: '🔴'),
    Product(id: 'ball2', name: 'Practice Ball (3 pack)', category: 'Balls', price: 649, icon: '🟠'),
    Product(id: 'pad1', name: 'Batting Pads', category: 'Protection', price: 2499, icon: '🦵'),
    Product(id: 'glove1', name: 'Batting Gloves', category: 'Protection', price: 1799, icon: '🧤'),
    Product(id: 'helmet1', name: 'Steel Grill Helmet', category: 'Protection', price: 3299, icon: '⛑️'),
    Product(id: 'kit1', name: 'Full Kit Bag', category: 'Kits', price: 5999, icon: '🎒'),
    Product(id: 'shoe1', name: 'Spike Shoes', category: 'Footwear', price: 2899, icon: '👟'),
    Product(id: 'stump1', name: 'Stump Set', category: 'Ground', price: 1499, icon: '🏁'),
  ];
}
