import 'dart:async';

import 'api_client.dart';
import 'scoring_lock.dart';
import 'tournament_api.dart';
import 'v1_api.dart';

int _int(Object? value) => (value as num?)?.toInt() ?? 0;

DateTime _time(Object? ms) => DateTime.fromMillisecondsSinceEpoch(_int(ms));

Map<String, dynamic> _map(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : const {};

List<Map<String, dynamic>> _maps(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
];

/// Tells the server that somebody opened a tournament or a match. Nobody waits
/// for it, and nothing happens when it does not arrive.
void countView({String? tournamentId, String? matchId}) => unawaited(() async {
  final path = tournamentId != null
      ? '/tournaments/${Uri.encodeComponent(tournamentId)}/view'
      : '/matches/${Uri.encodeComponent(matchId!)}/view';
  try {
    if (ApiClient.accessToken().isNotEmpty) {
      await ApiClient().v1('POST', path);
    } else {
      await V1Api().postPublic(path, {'deviceId': await ScoringLock.deviceId()});
    }
  } catch (_) {
    // Only a number.
  }
}());

typedef DayCount = ({DateTime date, int views, int followers});
typedef MatchViews = ({String id, String title, int views});

/// How a tournament is doing, for its organiser.
class TournamentInsights {
  const TournamentInsights({
    required this.days,
    required this.topMatches,
    this.approved = 0,
    this.waiting = 0,
    this.rejected = 0,
    this.withdrawn = 0,
    this.views = 0,
    this.followers = 0,
    this.photos = 0,
    this.enquiries = 0,
    required this.updatedAt,
  });

  factory TournamentInsights.fromJson(Map<String, dynamic> json) {
    final registrations = _map(json['registrations']);
    final totals = _map(json['totals']);
    return TournamentInsights(
      days: [
        for (final day in _maps(json['days']))
          (
            date: _time(day['date']),
            views: _int(day['views']),
            followers: _int(day['followers']),
          ),
      ],
      topMatches: [
        for (final match in _maps(json['topMatches']))
          (
            id: match['id'].toString(),
            title: '${match['teamA']} vs ${match['teamB']}',
            views: _int(match['views']),
          ),
      ],
      approved: _int(registrations['approved']),
      waiting: _int(registrations['waiting']),
      rejected: _int(registrations['rejected']),
      withdrawn: _int(registrations['withdrawn']),
      views: _int(totals['views']),
      followers: _int(totals['followers']),
      photos: _int(totals['photos']),
      enquiries: _int(totals['enquiries']),
      updatedAt: _time(json['updatedAt']),
    );
  }

  /// The last 30 days, today at the end.
  final List<DayCount> days;
  final List<MatchViews> topMatches;
  final int approved;
  final int waiting;
  final int rejected;
  final int withdrawn;
  final int views;
  final int followers;
  final int photos;
  final int enquiries;
  final DateTime updatedAt;
}

typedef MyReview = ({int rating, String text});
typedef OrganiserReview = ({
  String id,
  int rating,
  String text,
  String name,
  String avatarUrl,
  DateTime updatedAt,
});

class Organiser {
  const Organiser({
    required this.id,
    required this.name,
    this.city = '',
    this.bio = '',
    this.avatarUrl = '',
    this.tournamentsOrganised = 0,
    this.rating,
    this.reviewCount = 0,
    this.canReview = false,
    this.myReview,
  });

  factory Organiser.fromJson(Map<String, dynamic> json) {
    final organiser = _map(json['organiser']);
    final mine = json['myReview'];
    return Organiser(
      id: organiser['id']?.toString() ?? '',
      name: organiser['name']?.toString() ?? '',
      city: organiser['city']?.toString() ?? '',
      bio: organiser['bio']?.toString() ?? '',
      avatarUrl: organiser['avatarUrl']?.toString() ?? '',
      tournamentsOrganised: _int(organiser['tournamentsOrganised']),
      rating: (organiser['rating'] as num?)?.toDouble(),
      reviewCount: _int(organiser['reviewCount']),
      canReview: json['canReview'] == true,
      myReview: mine is Map
          ? (rating: _int(mine['rating']), text: mine['text']?.toString() ?? '')
          : null,
    );
  }

  final String id;
  final String name;
  final String city;
  final String bio;
  final String avatarUrl;
  final int tournamentsOrganised;

  /// Average of all reviews; null while there are none.
  final double? rating;
  final int reviewCount;

  /// This person's team has played in one of the organiser's tournaments.
  final bool canReview;
  final MyReview? myReview;
}

/// Reads something everybody may see. With an account the answer fits that
/// person, e.g. without the people they blocked.
Future<Map<String, dynamic>> readAsViewer(String path) =>
    ApiClient.accessToken().isEmpty
    ? V1Api().fetchPublic(path)
    : ApiClient().v1('GET', path);

class OrganiserApi {
  const OrganiserApi();

  static String _path(String userId) =>
      '/organisers/${Uri.encodeComponent(userId)}';

  Future<TournamentInsights> insights(String tournamentId) async =>
      TournamentInsights.fromJson(
        await ApiClient().v1(
          'GET',
          '/tournaments/${Uri.encodeComponent(tournamentId)}/insights',
        ),
      );

  Future<Organiser> organiser(String userId) async =>
      Organiser.fromJson(await readAsViewer(_path(userId)));

  Future<BrowsePage> tournaments(String userId, {int offset = 0}) async {
    final json = await readAsViewer(
      '${_path(userId)}/tournaments?offset=$offset',
    );
    return BrowsePage(
      _maps(json['items']).map(BrowseTournament.fromJson).toList(),
      (json['nextOffset'] as num?)?.toInt(),
    );
  }

  Future<({List<OrganiserReview> items, String? nextCursor})> reviews(
    String userId, {
    String? cursor,
  }) async {
    final query = cursor == null
        ? ''
        : '?cursor=${Uri.encodeQueryComponent(cursor)}';
    final json = await readAsViewer('${_path(userId)}/reviews$query');
    return (
      items: [
        for (final item in _maps(json['items']))
          (
            id: item['id'].toString(),
            rating: _int(item['rating']),
            text: item['text']?.toString() ?? '',
            name: _map(item['reviewer'])['name']?.toString() ?? '',
            avatarUrl: _map(item['reviewer'])['avatarUrl']?.toString() ?? '',
            updatedAt: _time(item['updatedAt']),
          ),
      ],
      nextCursor: json['nextCursor']?.toString(),
    );
  }

  Future<void> saveReview(String userId, int rating, String text) =>
      ApiClient().v1('PUT', '${_path(userId)}/review', {
        'rating': rating,
        'text': text,
      });

  Future<void> removeReview(String userId) =>
      ApiClient().v1('DELETE', '${_path(userId)}/review');

  Future<void> reportReview(String reviewId, String reason) => ApiClient().v1(
    'POST',
    '/organiser-reviews/${Uri.encodeComponent(reviewId)}/report',
    {'reason': reason},
  );
}
