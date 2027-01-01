/// Answers of the server about stories, for tests.
const yearCards = [
  {
    'type': 'batting', 'innings': 24, 'runs': 615, 'balls': 498, 'fours': 61,
    'sixes': 14, 'thirties': 5, 'fifties': 3, 'hundreds': 0, 'highest': 87,
    'notOut': true, 'wins': {'won': 5, 'of': 8},
  },
  {
    'type': 'bowling', 'innings': 20, 'balls': 411, 'runs': 430,
    'wickets': 31, 'dots': 190, 'threes': 4, 'fives': 1, 'hatTricks': 0,
    'best': {'wickets': 5, 'runs': 17}, 'economy': 6.28,
    'wins': {'won': 4, 'of': 5},
  },
  {
    'type': 'fielding', 'catches': 12, 'caughtAndBowled': 1, 'runOuts': 2,
    'stumpings': 0,
  },
  {'type': 'ground', 'name': 'Thane Municipal Cricket Ground', 'matches': 18, 'grounds': 6},
  {
    'type': 'people', 'beside': 41, 'facing': 187,
    'partner': {'name': 'Omkar Jadhav', 'n': 22},
    'runsAgainst': {'name': 'Sai Pawar', 'n': 64},
    'wicketsOf': {'name': 'Yash More', 'n': 4},
  },
  {'type': 'something new'},
];

Map<String, Object?> yearStory(
  String id, {
  bool seen = false,
  bool liked = false,
  List<Object?> cards = yearCards,
  Duration age = const Duration(minutes: 41),
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'kind': 'innings',
  'createdAt': DateTime.now().subtract(age).millisecondsSinceEpoch,
  'caption': '',
  'pictureUrl': '',
  'year': 2026,
  'cards': cards,
  'seen': seen,
  'liked': liked,
  ...more,
};

Map<String, Object?> photoStory(
  String id, {
  bool seen = false,
  String caption = 'Match day at the maidan',
  Map<String, Object?> more = const {},
}) => {
  ...yearStory(id, seen: seen, cards: const [], more: more),
  'kind': 'photo',
  'year': null,
  'caption': caption,
  'pictureUrl': 'https://photos.example.com/$id.jpg',
};

Map<String, Object?> storyPerson(
  String id,
  String name,
  List<Object?> stories, {
  bool me = false,
  String avatar = '',
}) => {
  'id': id,
  'name': name,
  'username': id,
  'avatarUrl': avatar,
  'me': me,
  'stories': stories,
};

Map<String, Object?> storyPage(List<Object?> people) => {
  'people': people,
  'canUpload': true,
};
