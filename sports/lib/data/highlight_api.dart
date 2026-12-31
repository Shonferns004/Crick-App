import 'api_client.dart';
import 'match_video.dart';
import 'models.dart';
import 'v1_api.dart';

enum HighlightEvent {
  four('Four'),
  six('Six'),
  wicket('Wicket'),
  // `catch` is a word of the language.
  caught('Catch', 'catch'),
  milestone('Milestone');

  const HighlightEvent(this.label, [String? code]) : _code = code;

  final String label;
  final String? _code;
  String get code => _code ?? name;

  static HighlightEvent parse(Object? code) =>
      values.where((event) => event.code == code).firstOrNull ?? milestone;
}

/// What the last ball most likely is: the event and the player it belongs to.
/// [batterRuns] is the batter's score after the ball.
({HighlightEvent event, String playerId})? suggestHighlight(
  BallEvent ball, {
  required int batterRuns,
}) {
  if (ball.countsAsWicket) {
    final type = ball.wicketType;
    if (type == WicketType.caught) {
      return (
        event: HighlightEvent.caught,
        playerId: ball.fielderId ?? ball.bowlerId,
      );
    }
    return (
      event: HighlightEvent.wicket,
      playerId: (type?.creditedToBowler ?? false)
          ? ball.bowlerId
          : ball.dismissedPlayerId ?? ball.batterId,
    );
  }
  final offBat =
      ball.extraType == ExtraType.none || ball.extraType == ExtraType.noBall
      ? ball.runsBat
      : 0;
  final before = batterRuns - offBat;
  if (offBat > 0 && batterRuns ~/ 50 > before ~/ 50) {
    return (event: HighlightEvent.milestone, playerId: ball.batterId);
  }
  return switch (offBat) {
    4 => (event: HighlightEvent.four, playerId: ball.batterId),
    6 => (event: HighlightEvent.six, playerId: ball.batterId),
    _ => null,
  };
}

/// A place in a video, like 1:04:09.
String clipTime(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = seconds % 3600 ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return hours == 0
      ? '$minutes:$rest'
      : '$hours:${minutes.toString().padLeft(2, '0')}:$rest';
}

/// The seconds in "75", "1:15" or "1:04:09"; null for anything else.
int? parseClipTime(String text) {
  final parts = text.trim().split(':');
  if (parts.length > 3) return null;
  var seconds = 0;
  for (final (i, part) in parts.indexed) {
    final value = RegExp(r'^\d{1,5}$').hasMatch(part) ? int.parse(part) : null;
    if (value == null || (i > 0 && value > 59)) return null;
    seconds = seconds * 60 + value;
  }
  return seconds <= 24 * 3600 ? seconds : null;
}

typedef Named = ({String id, String name});

Named? _named(Object? raw) => raw is Map
    ? (id: raw['id']?.toString() ?? '', name: raw['name']?.toString() ?? '')
    : null;

/// A YouTube video of a match.
class HighlightVideo {
  const HighlightVideo({
    required this.id,
    required this.youtubeId,
    this.recorded = false,
    this.startedAt,
    this.offsetSeconds = 0,
  });

  factory HighlightVideo.fromJson(Map<String, dynamic> json) => HighlightVideo(
    id: json['id']?.toString() ?? '',
    youtubeId: json['youtubeId']?.toString() ?? '',
    recorded: json['kind'] == 'recorded',
    startedAt: (json['startedAt'] as num?)?.toInt(),
    offsetSeconds: (json['offsetSeconds'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String youtubeId;
  final bool recorded;

  /// When its first second was filmed, on the server's clock in milliseconds;
  /// null until it is known.
  final int? startedAt;
  final int offsetSeconds;

  /// Whether times of marked balls can be worked out on their own.
  bool get startKnown => startedAt != null;

  /// The second of the video that was filmed at [time], on the server's clock.
  /// Null while the start is not known, and before the video began.
  int? secondAt(int time) {
    final started = startedAt;
    if (started == null) return null;
    final second = ((time - started) / 1000).round() + offsetSeconds;
    return second < 0 ? null : second;
  }
}

/// One marked moment of a match.
class Highlight {
  const Highlight({
    required this.id,
    required this.matchId,
    required this.event,
    this.ballRef,
    this.video,
    this.startSeconds,
    this.endSeconds,
    this.automaticTime = false,
    this.player,
    this.team,
    this.tournament,
    this.teamA = '',
    this.teamB = '',
    this.over,
    this.innings,
  });

  factory Highlight.fromJson(Map<String, dynamic> json) {
    final match = json['match'] is Map ? json['match'] as Map : const {};
    final video = json['video'];
    return Highlight(
      id: json['id']?.toString() ?? '',
      matchId: json['matchId']?.toString() ?? '',
      event: HighlightEvent.parse(json['event']),
      ballRef: json['ballRef']?.toString(),
      video: video is Map
          ? HighlightVideo.fromJson(Map<String, dynamic>.from(video))
          : null,
      startSeconds: (json['startSeconds'] as num?)?.toInt(),
      endSeconds: (json['endSeconds'] as num?)?.toInt(),
      automaticTime: json['automaticTime'] == true,
      player: _named(json['player']),
      team: _named(json['team']),
      tournament: _named(json['tournament']),
      teamA: match['teamA']?.toString() ?? '',
      teamB: match['teamB']?.toString() ?? '',
      over: json['over']?.toString(),
      innings: (json['innings'] as num?)?.toInt(),
    );
  }

  final String id;
  final String matchId;
  final HighlightEvent event;
  final String? ballRef;

  /// Null until the match has a YouTube link.
  final HighlightVideo? video;

  /// Null until the place in the video is known.
  final int? startSeconds;
  final int? endSeconds;

  /// Worked out from when the ball was scored, not set by a person.
  final bool automaticTime;
  final Named? player;
  final Named? team;
  final Named? tournament;
  final String teamA;
  final String teamB;

  /// The ball, like 4.3; null when it was marked in the video only.
  final String? over;
  final int? innings;

  /// How long the clip is; null until its place is known.
  int? get length => switch ((startSeconds, endSeconds)) {
    (final int start, final int end) when end > start => end - start,
    _ => null,
  };

  /// "Over 4.3 · 2nd innings"; empty for a moment without a ball.
  String get when => [
    if (over != null) 'Over $over',
    if (over != null)
      switch (innings) {
        1 => '1st innings',
        2 => '2nd innings',
        // Super Overs come after the two innings.
        final int n when n > 2 => 'Super Over',
        _ => '',
      },
  ].where((part) => part.isNotEmpty).join(' · ');

  bool get playable => video != null && startSeconds != null;
  String get matchTitle => '$teamA vs $teamB';
  String get title =>
      player == null ? event.label : '${event.label} · ${player!.name}';

  /// One line that says what happened.
  String get headline {
    final name = player?.name ?? '';
    if (name.isEmpty) return event.label;
    return switch (event) {
      HighlightEvent.four => '$name hits a four',
      HighlightEvent.six => '$name hits a six',
      HighlightEvent.wicket => 'Wicket: $name',
      HighlightEvent.caught => 'Catch by $name',
      HighlightEvent.milestone => '$name reaches a milestone',
    };
  }

  String get link => youtubeWatchUrl(video!.youtubeId, startSeconds ?? 0);
  String get shareText => [
    title,
    matchTitle,
    if (tournament case final cup?) cup.name,
    link,
  ].join('\n');
}

typedef HighlightPage = ({List<Highlight> items, String? nextCursor});
typedef MatchHighlights = ({
  bool canEdit,

  /// The newest one comes first.
  List<HighlightVideo> videos,
  List<Highlight> items,

  /// How far the server's clock is ahead of this phone, in milliseconds.
  int serverAhead,
});

/// What the list can be narrowed to, by kind: tournaments, teams, players and
/// matches.
typedef HighlightFilters = Map<String, List<Named>>;

class HighlightApi {
  const HighlightApi();

  static List<Map<String, dynamic>> _maps(Object? raw) => [
    if (raw is List)
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
  ];

  static String _match(String id) => '/matches/${Uri.encodeComponent(id)}';

  /// [filter] holds player, team, tournament or match ids, `event` (one or
  /// more codes with commas) and `ids`.
  Future<HighlightPage> list({
    Map<String, String> filter = const {},
    String? cursor,
  }) async {
    final query = Uri(
      queryParameters: {...filter, 'cursor': ?cursor},
    ).query;
    final json = await V1Api().fetchPublic(
      '/highlights${query.isEmpty ? '' : '?$query'}',
    );
    return (
      items: _maps(json['items']).map(Highlight.fromJson).toList(),
      nextCursor: json['nextCursor']?.toString(),
    );
  }

  Future<HighlightFilters> filters() async {
    final json = await V1Api().fetchPublic('/highlights/filters');
    return {
      for (final kind in ['tournaments', 'teams', 'players', 'matches'])
        kind: _maps(json[kind]).map(_named).nonNulls.toList(),
    };
  }

  /// Everything marked in one match; for its scorers also what cannot be
  /// played yet.
  Future<MatchHighlights> ofMatch(String matchId) async {
    final path = '${_match(matchId)}/highlights';
    final json = ApiClient.accessToken().isEmpty
        ? await V1Api().fetchPublic(path)
        : await ApiClient().v1('GET', path);
    final here = DateTime.now().millisecondsSinceEpoch;
    return (
      canEdit: json['canEdit'] == true,
      videos: _maps(json['videos']).map(HighlightVideo.fromJson).toList(),
      items: _maps(json['items']).map(Highlight.fromJson).toList(),
      serverAhead: ((json['now'] as num?)?.toInt() ?? here) - here,
    );
  }

  /// [startedAt] is when the video's first second was filmed, if known.
  Future<void> addVideo(
    String matchId, {
    required String url,
    required bool recorded,
    DateTime? startedAt,
  }) => ApiClient().v1('POST', '${_match(matchId)}/videos', {
    'url': url,
    'kind': recorded ? 'recorded' : 'live',
    if (startedAt != null) 'startedAt': startedAt.millisecondsSinceEpoch,
  });

  Future<void> shiftVideo(String matchId, String videoId, int offsetSeconds) =>
      ApiClient().v1(
        'PATCH',
        '${_match(matchId)}/videos/${Uri.encodeComponent(videoId)}',
        {'offsetSeconds': offsetSeconds},
      );

  Future<void> removeVideo(String matchId, String videoId) => ApiClient().v1(
    'DELETE',
    '${_match(matchId)}/videos/${Uri.encodeComponent(videoId)}',
  );

  static Highlight _one(Map<String, dynamic> json) =>
      Highlight.fromJson(Map<String, dynamic>.from(json['highlight'] as Map));

  /// Marks a ball that was scored [ago], or a place in a video. A ball's clip
  /// starts [leadSeconds] before it and is [clipSeconds] long.
  Future<Highlight> mark(
    String matchId, {
    required HighlightEvent event,
    String? playerId,
    String? ballRef,
    Duration? ago,
    int? leadSeconds,
    int? clipSeconds,
    String? videoId,
    int? startSeconds,
    int? endSeconds,
  }) async => _one(
    await ApiClient().v1('POST', '${_match(matchId)}/highlights', {
      'event': event.code,
      'playerId': ?playerId,
      'ballRef': ?ballRef,
      if (ago != null) 'agoSeconds': ago.inSeconds,
      'leadSeconds': ?leadSeconds,
      'clipSeconds': ?clipSeconds,
      'videoId': ?videoId,
      'startSeconds': ?startSeconds,
      'endSeconds': ?endSeconds,
    }),
  );

  /// [applyToVideo] moves every automatic time of the video along.
  Future<Highlight> update(
    String id, {
    required HighlightEvent event,
    required String? playerId,
    required int startSeconds,
    required int endSeconds,
    bool applyToVideo = false,
  }) async => _one(
    await ApiClient().v1('PATCH', '/highlights/${Uri.encodeComponent(id)}', {
      'event': event.code,
      'playerId': playerId,
      'startSeconds': startSeconds,
      'endSeconds': endSeconds,
      'applyToVideo': applyToVideo,
    }),
  );

  Future<void> remove(String id) =>
      ApiClient().v1('DELETE', '/highlights/${Uri.encodeComponent(id)}');
}
