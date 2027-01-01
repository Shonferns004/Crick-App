import 'api_client.dart';
import 'message_api.dart';
import 'picture_api.dart';

int _int(Object? value) => (value as num?)?.toInt() ?? 0;
String _text(Object? value) => value?.toString().trim() ?? '';
DateTime _time(Object? value) =>
    DateTime.fromMillisecondsSinceEpoch(_int(value));

Map<String, dynamic> _map(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : const {};

List<Map<String, dynamic>> _maps(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
];

/// One card of somebody's year in cricket: what the server counted, by name.
class YearCard {
  const YearCard(this.type, this._facts);

  /// The cards this app can draw; others are left out.
  static const types = {'batting', 'bowling', 'fielding', 'ground', 'people'};

  final String type;
  final Map<String, dynamic> _facts;

  int number(String key) => _int(_facts[key]);
  double? decimal(String key) => (_facts[key] as num?)?.toDouble();
  bool flag(String key) => _facts[key] == true;
  String text(String key) => _text(_facts[key]);

  /// A group of facts, such as `best`; null when there is none.
  YearCard? group(String key) {
    final facts = _map(_facts[key]);
    return facts.isEmpty ? null : YearCard(key, facts);
  }

  static List<YearCard> list(Object? raw) => [
    for (final item in _maps(raw))
      if (types.contains(item['type'])) YearCard(_text(item['type']), item),
  ];
}

/// A photo, or the year in cricket of somebody, for 24 hours.
class Story {
  Story({
    required this.id,
    required this.createdAt,
    this.caption = '',
    this.pictureUrl = '',
    this.year,
    this.cards = const [],
    this.seen = false,
    this.liked = false,
    this.views = 0,
    this.likes = 0,
  });

  factory Story.fromJson(Map<String, dynamic> json) => Story(
    id: _text(json['id']),
    createdAt: _time(json['createdAt']),
    caption: _text(json['caption']),
    pictureUrl: _text(json['pictureUrl']),
    year: json['kind'] == 'innings' ? _int(json['year']) : null,
    cards: YearCard.list(json['cards']),
    seen: json['seen'] == true,
    liked: json['liked'] == true,
    views: _int(json['views']),
    likes: _int(json['likes']),
  );

  final String id;
  final DateTime createdAt;
  final String caption;
  final String pictureUrl;

  /// Null for a photo.
  final int? year;
  final List<YearCard> cards;

  /// Both change while it is looked at.
  bool seen;
  bool liked;

  /// For the person whose story it is.
  final int views;
  final int likes;

  bool get isPhoto => year == null;

  /// A year has a cover and then its cards.
  int get pages => isPhoto ? 1 : cards.length + 1;

  /// Nothing to see: the photo cannot be shown by this server, or no card of
  /// the year is known to this app.
  bool get isEmpty => isPhoto ? pictureUrl.isEmpty : cards.isEmpty;
}

class StoryPerson {
  const StoryPerson({
    required this.id,
    required this.name,
    required this.stories,
    this.avatarUrl = '',
    this.me = false,
  });

  factory StoryPerson.fromJson(Map<String, dynamic> json) => StoryPerson(
    id: _text(json['id']),
    name: _text(json['name']).isEmpty ? 'A player' : _text(json['name']),
    avatarUrl: _text(json['avatarUrl']),
    me: json['me'] == true,
    stories: [
      for (final story in _maps(json['stories']).map(Story.fromJson))
        if (!story.isEmpty) story,
    ],
  );

  final String id;
  final String name;
  final String avatarUrl;
  final bool me;

  /// The first one first.
  final List<Story> stories;

  String get firstName => name.split(RegExp(r'\s+')).first;
  bool get allSeen => stories.every((story) => story.seen);
}

/// What sharing a year would show. Without [cards] there is nothing to share.
typedef CricketYear = ({int year, int matches, List<YearCard> cards});

class StoriesApi {
  const StoriesApi();

  static String _story(String id, [String more = '']) =>
      '/stories/${Uri.encodeComponent(id)}$more';

  /// This person's own stories and those of the people they follow.
  Future<({List<StoryPerson> people, bool canUpload})> list() async {
    final json = await ApiClient().v1('GET', '/stories');
    return (
      people: [
        for (final person in _maps(json['people']).map(StoryPerson.fromJson))
          if (person.stories.isNotEmpty) person,
      ],
      canUpload: json['canUpload'] == true,
    );
  }

  Future<CricketYear> myYear() async {
    final json = await ApiClient().v1('GET', '/me/innings');
    return (
      year: _int(json['year']),
      matches: _int(json['matches']),
      cards: YearCard.list(json['cards']),
    );
  }

  Future<Story> _share(Map<String, dynamic> body) async => Story.fromJson(
    _map((await ApiClient().v1('POST', '/stories', body))['story']),
  );

  Future<Story> shareYear(int year) => _share({'kind': 'innings', 'year': year});

  /// Uploads the photo at [path] of this phone and puts it in the story.
  Future<Story> sharePhoto(String path, String caption) async {
    final sent = await const PictureApi().send(PictureKind.story, path);
    return _share({'kind': 'photo', 'pictureId': sent.id, 'caption': caption});
  }

  Future<void> delete(String id) async {
    await ApiClient().v1('DELETE', _story(id));
  }

  Future<void> markSeen(String id) async {
    await ApiClient().v1('POST', _story(id, '/seen'));
  }

  Future<void> like(String id, {required bool liked}) async {
    await ApiClient().v1(liked ? 'PUT' : 'DELETE', _story(id, '/like'));
  }

  Future<void> report(String id, String reason) async {
    await ApiClient().v1('POST', _story(id, '/report'), {'reason': reason});
  }

  /// Goes into the chat the two have, or starts a request. True for a request.
  Future<bool> answer(String id, String text) async {
    final json = await ApiClient().v1('POST', _story(id, '/messages'), {
      'text': text,
      'clientId': MessageApi.newClientId(),
    });
    return json['conversation'] != null;
  }
}
