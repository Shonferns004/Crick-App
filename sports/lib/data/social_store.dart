import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Local-only social layer: posts for Community and Looking For, plus the store
/// cart. SharedPreferences keeps it dependency-free; swap for a server later
/// without touching the screens.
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
  });

  final String id;
  final PostKind kind;
  final String author;
  final String title;
  final String body;
  final LookingTag? tag;
  final int likes;
  final DateTime? createdAt;

  SocialPost copyWith({int? likes}) => SocialPost(
    id: id,
    kind: kind,
    author: author,
    title: title,
    body: body,
    tag: tag,
    likes: likes ?? this.likes,
    createdAt: createdAt,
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
    likes: m['likes'] as int? ?? 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int? ?? 0),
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
  static const _postsKey = 'social_posts_v1';
  static const _cartKey = 'store_cart_v1';

  Future<List<SocialPost>> posts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_postsKey);
    if (raw == null || raw.isEmpty) return _seed();
    final decoded = jsonDecode(raw) as List;
    return decoded
        .map((e) => SocialPost.fromJson(Map<String, Object?>.from(e as Map)))
        .toList();
  }

  Future<void> saveAll(List<SocialPost> posts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _postsKey,
      jsonEncode(posts.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> add(SocialPost post) async {
    final all = await posts();
    await saveAll([post, ...all]);
  }

  Future<void> like(String id) async {
    final all = await posts();
    await saveAll(
      all.map((p) => p.id == id ? p.copyWith(likes: p.likes + 1) : p).toList(),
    );
  }

  Future<Map<String, int>> cart() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cartKey);
    if (raw == null || raw.isEmpty) return {};
    return (jsonDecode(raw) as Map).map(
      (k, v) => MapEntry(k as String, v as int),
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
      body:
          'Friendly 25-over game. Ground is booked, we cover travel and lunch.',
      tag: LookingTag.umpire,
      likes: 3,
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
    ),
  ];

  static const products = <Product>[
    Product(
      id: 'bat1',
      name: 'English Willow Bat',
      category: 'Bats',
      price: 8499,
      icon: '🏏',
    ),
    Product(
      id: 'bat2',
      name: 'Kashmir Willow Bat',
      category: 'Bats',
      price: 1899,
      icon: '🏏',
    ),
    Product(
      id: 'ball1',
      name: 'Leather Match Ball',
      category: 'Balls',
      price: 899,
      icon: '🔴',
    ),
    Product(
      id: 'ball2',
      name: 'Practice Ball (3 pack)',
      category: 'Balls',
      price: 649,
      icon: '🟠',
    ),
    Product(
      id: 'pad1',
      name: 'Batting Pads',
      category: 'Protection',
      price: 2499,
      icon: '🦵',
    ),
    Product(
      id: 'glove1',
      name: 'Batting Gloves',
      category: 'Protection',
      price: 1799,
      icon: '🧤',
    ),
    Product(
      id: 'helmet1',
      name: 'Steel Grill Helmet',
      category: 'Protection',
      price: 3299,
      icon: '⛑️',
    ),
    Product(
      id: 'kit1',
      name: 'Full Kit Bag',
      category: 'Kits',
      price: 5999,
      icon: '🎒',
    ),
    Product(
      id: 'shoe1',
      name: 'Spike Shoes',
      category: 'Footwear',
      price: 2899,
      icon: '👟',
    ),
    Product(
      id: 'stump1',
      name: 'Stump Set',
      category: 'Ground',
      price: 1499,
      icon: '🏁',
    ),
  ];
}
