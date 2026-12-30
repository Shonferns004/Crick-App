import 'package:intl/intl.dart';

import 'api_client.dart';
import 'message_api.dart';
import 'organiser_api.dart' show readAsViewer;
import 'v1_api.dart';

int _int(Object? value) => (value as num?)?.toInt() ?? 0;
String _text(Object? value) => value?.toString() ?? '';

Map<String, dynamic> _map(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : const {};

List<Map<String, dynamic>> _maps(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
];

/// "New Delhi" and "Delhi" are one city, as on the server.
String _cityKey(Object? city) => switch (_text(city).trim().toLowerCase()) {
  'new delhi' => 'delhi',
  final key => key,
};

/// A job people list themselves for. The names are the server's.
enum CommunityRole {
  scorer('Scorer', 'scored'),
  umpire('Umpire', 'umpired'),
  commentator('Commentator', 'commentated on'),
  streamer('Streamer', 'streamed');

  const CommunityRole(this.label, this.did);

  final String label;

  /// "You have [did] 12 matches".
  final String did;

  /// "an umpire".
  String get oneOf =>
      '${this == umpire ? 'an' : 'a'} ${label.toLowerCase()}';

  static List<CommunityRole> _list(Object? raw) => [
    for (final role in values)
      if (raw is List && raw.contains(role.name)) role,
  ];
}

enum PlaceKind {
  academy('academy', 'Academy', 'month'),
  boxCricket('box_cricket', 'Box cricket / nets', 'hour');

  const PlaceKind(this.id, this.label, this.per);

  /// The server's name.
  final String id;
  final String label;

  /// What the price is for.
  final String per;
}

/// The order of a list. The names are the server's.
enum CommunitySort {
  /// Most matches or tournaments first: what the server does by itself.
  most(''),
  rating('rating'),
  name('name'),
  nameDown('name_desc');

  const CommunitySort(this.id);

  final String id;
}

/// "₹1,600".
String rupees(int amount) =>
    '₹${NumberFormat.decimalPattern('en_IN').format(amount)}';

/// The parts of a day somebody is free. The names are the server's.
enum DayTime {
  morning('Morning'),
  afternoon('Afternoon'),
  evening('Evening');

  const DayTime(this.label);

  final String label;
}

/// Monday first, as the server counts them (1 to 7).
const weekDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Somebody who scores, umpires, commentates or streams for others.
class CommunityPerson {
  const CommunityPerson({
    required this.id,
    required this.name,
    this.username = '',
    this.avatarUrl = '',
    this.city = '',
    this.roles = const [],
    this.verified = false,
    this.days = const [],
    this.times = const [],
    this.experienceYears,
    this.rateMatch,
    this.rateDay,
    this.about = '',
    this.matches = const {},
    this.visible = true,
    this.suspended = false,
  });

  factory CommunityPerson.fromJson(Map<String, dynamic> json) {
    final name = _text(json['name']).trim();
    final matches = _map(json['matches']);
    return CommunityPerson(
      id: _text(json['id']),
      name: name.isEmpty ? 'Player' : name,
      username: _text(json['username']),
      avatarUrl: _text(json['avatarUrl']),
      city: _text(json['city']),
      roles: CommunityRole._list(json['roles']),
      verified: json['verified'] == true,
      days: [
        if (json['days'] case final List days)
          for (final day in days) _int(day),
      ],
      times: [
        for (final time in DayTime.values)
          if (json['times'] case final List times
              when times.contains(time.name))
            time,
      ],
      experienceYears: (json['experienceYears'] as num?)?.toInt(),
      rateMatch: (json['rateMatch'] as num?)?.toInt(),
      rateDay: (json['rateDay'] as num?)?.toInt(),
      about: _text(json['about']),
      matches: {
        for (final role in CommunityRole.values)
          if (_int(matches[role.name]) > 0) role: _int(matches[role.name]),
      },
      visible: json['visible'] != false,
      suspended: json['status'] == 'suspended',
    );
  }

  final String id;
  final String name;
  final String username;
  final String avatarUrl;
  final String city;
  final List<CommunityRole> roles;

  /// An admin has checked who this is.
  final bool verified;

  /// 1 is Monday. Empty: they have not said.
  final List<int> days;
  final List<DayTime> times;

  /// What they say themselves.
  final int? experienceYears;

  /// What they ask for, in rupees.
  final int? rateMatch;
  final int? rateDay;
  final String about;

  /// Finished matches in the app, counted by the server.
  final Map<CommunityRole, int> matches;

  /// "₹1,600/day · ₹1,000/match", or nothing.
  String get fee => [
    if (rateDay case final rate?) '${rupees(rate)}/day',
    if (rateMatch case final rate?) '${rupees(rate)}/match',
  ].join(' · ');

  /// Only told to the person themselves.
  final bool visible;
  final bool suspended;
}

class CommunityOrganiser {
  const CommunityOrganiser({
    required this.id,
    required this.name,
    this.avatarUrl = '',
    this.city = '',
    this.tournaments = 0,
    this.rating,
    this.reviewCount = 0,
  });

  factory CommunityOrganiser.fromJson(Map<String, dynamic> json) =>
      CommunityOrganiser(
        id: _text(json['id']),
        name: _text(json['name']),
        avatarUrl: _text(json['avatarUrl']),
        city: _text(json['city']),
        tournaments: _int(json['tournamentsOrganised']),
        rating: (json['rating'] as num?)?.toDouble(),
        reviewCount: _int(json['reviewCount']),
      );

  final String id;
  final String name;
  final String avatarUrl;
  final String city;
  final int tournaments;
  final double? rating;
  final int reviewCount;
}

enum PlaceStatus { pending, approved, rejected }

/// An academy, or a place for box cricket and nets.
class CommunityPlace {
  const CommunityPlace({
    required this.id,
    required this.kind,
    required this.name,
    this.city = '',
    this.address = '',
    this.phone = '',
    this.about = '',
    this.price,
    this.ownerId = '',
    this.ownerName = '',
    this.status = PlaceStatus.approved,
  });

  factory CommunityPlace.fromJson(Map<String, dynamic> json) => CommunityPlace(
    id: _text(json['id']),
    kind: PlaceKind.values.firstWhere(
      (kind) => kind.id == json['kind'],
      orElse: () => PlaceKind.academy,
    ),
    name: _text(json['name']),
    city: _text(json['city']),
    address: _text(json['address']),
    phone: _text(json['phone']),
    about: _text(json['about']),
    price: (json['price'] as num?)?.toInt(),
    ownerId: _text(_map(json['owner'])['id']),
    ownerName: _text(_map(json['owner'])['name']),
    status:
        PlaceStatus.values.asNameMap()[json['status']] ?? PlaceStatus.approved,
  );

  final String id;
  final PlaceKind kind;
  final String name;
  final String city;
  final String address;
  final String phone;
  final String about;

  /// In rupees, for a month or an hour ([PlaceKind.per]).
  final int? price;
  final String ownerId;
  final String ownerName;

  /// Only told to the owner; everybody else sees approved places only.
  final PlaceStatus status;

  /// "₹2,500/month", or nothing.
  String get fee => price == null ? '' : '${rupees(price!)}/${kind.per}';

  /// "Station Road, Pune".
  String get where =>
      [address, city].where((part) => part.isNotEmpty).join(', ');
}

/// A ground where matches of the app were played, or that somebody added.
typedef CommunityGround = ({String name, String city, String pitch, int matches});

typedef CommunityPage<T> = ({List<T> items, int? next});

typedef WorkDone = ({CommunityRole role, int matches});

/// This person's own listings, and the jobs their matches suggest.
typedef MyCommunity = ({
  CommunityPerson? person,
  List<WorkDone> suggested,
  List<CommunityPlace> places,
});

/// A server that is older than this app does not know these lists yet.
bool communityMissing(Object error) => switch (error) {
  ApiException(:final status) => status == 404,
  V1ApiException(:final status) => status == 404,
  _ => false,
};

class CommunityApi {
  const CommunityApi();

  /// A value is a text, or a list of texts.
  static String _query(Map<String, Object> values) => Uri(
    queryParameters: {
      for (final MapEntry(:key, :value) in values.entries)
        if (value case String(isNotEmpty: true) || List(isNotEmpty: true))
          key: value,
    },
  ).query;

  static Future<CommunityPage<T>> _page<T>(
    String path,
    Map<String, Object> query,
    T Function(Map<String, dynamic>) read,
  ) async {
    final json = await readAsViewer('$path?${_query(query)}');
    return (
      items: _maps(json['items']).map(read).toList(),
      next: (json['nextOffset'] as num?)?.toInt(),
    );
  }

  static String _person(String id) =>
      '/community/people/${Uri.encodeComponent(id)}';
  static String _place(String id) =>
      '/community/places/${Uri.encodeComponent(id)}';

  Future<CommunityPage<CommunityPerson>> people(
    CommunityRole role, {
    List<String> cities = const [],
    String query = '',
    CommunitySort sort = CommunitySort.most,
    int offset = 0,
  }) => _page('/community/people', {
    'role': role.name,
    'city': cities,
    'q': query,
    'sort': sort.id,
    'offset': '$offset',
  }, CommunityPerson.fromJson);

  Future<CommunityPage<CommunityOrganiser>> organisers({
    List<String> cities = const [],
    String query = '',
    CommunitySort sort = CommunitySort.most,
    int offset = 0,
  }) => _page('/community/organisers', {
    'city': cities,
    'q': query,
    'sort': sort.id,
    'offset': '$offset',
  }, CommunityOrganiser.fromJson);

  Future<CommunityPage<CommunityPlace>> places(
    PlaceKind kind, {
    List<String> cities = const [],
    String query = '',
    CommunitySort sort = CommunitySort.most,
    int offset = 0,
  }) => _page('/community/places', {
    'kind': kind.id,
    'city': cities,
    'q': query,
    'sort': sort.id,
    'offset': '$offset',
  }, CommunityPlace.fromJson);

  /// Up to 100 at once, the most used first.
  Future<CommunityPage<CommunityGround>> grounds({
    List<String> cities = const [],
    String query = '',
  }) async => (
    items: [
      for (final json in _maps(
        (await readAsViewer(
          '/grounds?${_query({'city': cities, 'q': query, 'limit': '100'})}',
        ))['items'],
      ))
        // A search by name also finds grounds of other cities.
        if (cities.isEmpty ||
            cities.any((city) => _cityKey(city) == _cityKey(json['city'])))
        (
          name: _text(json['name']),
          city: _text(json['city']),
          pitch: _text(json['pitch']),
          matches: _int(json['matches']),
        ),
    ],
    next: null,
  );

  /// With the chat this person already has with them, if any.
  Future<({CommunityPerson person, String? chatId})> person(String id) async {
    final json = await readAsViewer(_person(id));
    return (
      person: CommunityPerson.fromJson(_map(json['person'])),
      chatId: json['conversationId']?.toString(),
    );
  }

  Future<({CommunityPlace place, String? chatId})> place(String id) async {
    final json = await readAsViewer(_place(id));
    return (
      place: CommunityPlace.fromJson(_map(json['place'])),
      chatId: json['conversationId']?.toString(),
    );
  }

  Future<Conversation> askPerson(
    String id,
    CommunityRole role,
    String text,
    String clientId,
  ) async => Conversation.fromJson(
    _map(
      (await ApiClient().v1('POST', '${_person(id)}/messages', {
        'role': role.name,
        'text': text,
        'clientId': clientId,
      }))['conversation'],
    ),
  );

  Future<Conversation> askPlace(
    String id,
    String text,
    String clientId,
  ) async => Conversation.fromJson(
    _map(
      (await ApiClient().v1('POST', '${_place(id)}/messages', {
        'text': text,
        'clientId': clientId,
      }))['conversation'],
    ),
  );

  Future<MyCommunity> mine() async {
    final json = await ApiClient().v1('GET', '/me/community');
    return (
      person: json['person'] is Map
          ? CommunityPerson.fromJson(_map(json['person']))
          : null,
      suggested: [
        for (final job in _maps(json['suggested']))
          if (CommunityRole.values.asNameMap()[job['role']] case final role?)
            (role: role, matches: _int(job['matches'])),
      ],
      places: _maps(json['places']).map(CommunityPlace.fromJson).toList(),
    );
  }

  Future<void> savePerson({
    required List<CommunityRole> roles,
    required String city,
    required List<int> days,
    required List<DayTime> times,
    required int? experienceYears,
    required int? rateMatch,
    required int? rateDay,
    required String about,
    required bool visible,
  }) => ApiClient().v1('PUT', '/me/community', {
    'roles': [for (final role in roles) role.name],
    'city': city,
    'days': days,
    'times': [for (final time in times) time.name],
    'experienceYears': experienceYears,
    'rateMatch': rateMatch,
    'rateDay': rateDay,
    'about': about,
    'visible': visible,
  });

  /// A new place, or changes to the one with [id].
  Future<void> savePlace({
    String? id,
    required PlaceKind kind,
    required String name,
    required String city,
    required String address,
    required String phone,
    required int? price,
    required String about,
  }) => ApiClient().v1(
    id == null ? 'POST' : 'PUT',
    id == null ? '/community/places' : _place(id),
    {
      'kind': kind.id,
      'name': name,
      'city': city,
      'address': address,
      'phone': phone,
      'price': price,
      'about': about,
    },
  );

  Future<void> removePlace(String id) =>
      ApiClient().v1('DELETE', _place(id));
}
