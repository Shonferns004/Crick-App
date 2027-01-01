import 'package:intl/intl.dart';

import 'api_client.dart';
import 'message_api.dart';
import 'organiser_api.dart' show readAsViewer;
import 'v1_api.dart';

String _text(Object? value) => value?.toString().trim() ?? '';

Map<String, dynamic> _map(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : const {};

/// What somebody can look for. [id] is the server's name.
enum LookingKind {
  match('match', 'Match', 'Looking for a match'),
  team('team', 'Team', 'Looking for a team'),
  player('players', 'Player', 'Looking for a player'),
  tournament('tournament', 'Tournament', 'Looking for a tournament'),
  teams('tournament_teams', 'Teams for tournament', 'Upcoming tournament'),
  ground('ground', 'Ground', 'Looking for a ground'),
  umpire('umpire', 'Umpire', 'Looking for an umpire'),
  scorer('scorer', 'Scorer', 'Looking for a scorer'),
  commentator('commentator', 'Commentator', 'Looking for a commentator'),
  streamer('streamer', 'Live streamer', 'Looking for a live streamer');

  const LookingKind(this.id, this.label, this.title);

  final String id;
  final String label;
  final String title;

  /// Somebody who works at a match.
  bool get isOfficial =>
      const {umpire, scorer, commentator, streamer}.contains(this);

  static LookingKind? of(Object? id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

/// The choices of a post: the server's names and what people read.
const lookingBalls = {
  'tennis': 'Tennis',
  'leather': 'Leather',
  'other': 'Other',
};
const lookingGrounds = {
  'open': 'Open ground',
  'box': 'Box cricket',
  'turf': 'Turf',
  'indoor': 'Indoor',
};
const lookingDays = {
  'weekends': 'Weekends',
  'weekdays': 'Weekdays',
  'all': 'All days',
};
const lookingFormats = {
  'league': 'League',
  'knockout': 'Knockout',
  'league_knockout': 'League + knockout',
};
const lookingTimings = {
  'day': 'Day',
  'night': 'Night',
  'day_night': 'Day & night',
};
const lookingRoles = {
  'batter': 'Batter',
  'bowler': 'Bowler',
  'all_rounder': 'All-rounder',
  'keeper': 'Wicket-keeper',
};
const lookingPurposes = {'match': 'Match', 'tournament': 'Tournament'};

/// The facts of a post. Empty texts and null: nothing was said.
class LookingDetails {
  const LookingDetails({
    this.team = '',
    this.groundName = '',
    this.tournamentName = '',
    this.tournamentId = '',
    this.prize = '',
    this.style = '',
    this.ball,
    this.ground,
    this.days,
    this.format,
    this.timings,
    this.role,
    this.purpose,
    this.totalTeams,
    this.neededTeams,
    this.overs,
    this.date,
    this.time = '',
  });

  factory LookingDetails.fromJson(Map<String, dynamic> json) {
    String? one(String key, Map<String, String> choices) =>
        choices.containsKey(json[key]) ? json[key] as String : null;
    int? number(String key) => (json[key] as num?)?.toInt();
    return LookingDetails(
      team: _text(json['team']),
      groundName: _text(json['groundName']),
      tournamentName: _text(json['tournamentName']),
      tournamentId: _text(json['tournamentId']),
      prize: _text(json['prize']),
      style: _text(json['style']),
      ball: one('ball', lookingBalls),
      ground: one('ground', lookingGrounds),
      days: one('days', lookingDays),
      format: one('format', lookingFormats),
      timings: one('timings', lookingTimings),
      role: one('role', lookingRoles),
      purpose: one('purpose', lookingPurposes),
      totalTeams: number('totalTeams'),
      neededTeams: number('neededTeams'),
      overs: number('overs'),
      date: DateTime.tryParse(_text(json['date'])),
      time: _text(json['time']),
    );
  }

  final String team;
  final String groundName;
  final String tournamentName;

  /// A tournament of this app, run by the author.
  final String tournamentId;
  final String prize;

  /// "Right-arm off break".
  final String style;
  final String? ball;
  final String? ground;
  final String? days;
  final String? format;
  final String? timings;
  final String? role;
  final String? purpose;
  final int? totalTeams;
  final int? neededTeams;
  final int? overs;
  final DateTime? date;

  /// "18:30".
  final String time;

  Map<String, Object> toJson() => {
    for (final MapEntry(:key, :value) in <String, Object?>{
      'team': team,
      'groundName': groundName,
      'tournamentName': tournamentName,
      'tournamentId': tournamentId,
      'prize': prize,
      'style': style,
      'ball': ball,
      'ground': ground,
      'days': days,
      'format': format,
      'timings': timings,
      'role': role,
      'purpose': purpose,
      'totalTeams': totalTeams,
      'neededTeams': neededTeams,
      'overs': overs,
      'date': date == null ? null : DateFormat('yyyy-MM-dd').format(date!),
      'time': time,
    }.entries)
      if (value != null && value != '') key: value,
  };

  /// "Bowler (Right-arm off break)".
  String get roleText => [
    ?lookingRoles[role],
    if (style.isNotEmpty) role == null ? style : '($style)',
  ].join(' ');

  /// "Sat, 2 Jan 2027 | 7:00 AM".
  String get when => [
    if (date case final date?) DateFormat('EEE, d MMM y').format(date),
    if (clock.isNotEmpty) clock,
  ].join(' | ');

  /// "7:00 AM".
  String get clock {
    final parts = time.split(':').map(int.tryParse).toList();
    return parts.length == 2 && !parts.contains(null)
        ? DateFormat('h:mm a').format(DateTime(2000, 1, 1, parts[0]!, parts[1]!))
        : '';
  }
}

const _bullet = '• ';

/// One wish on the "Looking for" page.
class LookingPost {
  const LookingPost({
    required this.id,
    required this.kind,
    required this.author,
    this.authorId = '',
    this.username = '',
    this.avatarUrl = '',
    this.title = '',
    this.body = '',
    this.details,
    this.city = '',
    this.byWhatsApp = false,
    this.createdAt,
  });

  factory LookingPost.fromJson(Map<String, dynamic> json) {
    final details = _map(json['details']);
    final author = _text(json['author']);
    final at = (json['createdAt'] as num?)?.toInt() ?? 0;
    return LookingPost(
      id: _text(json['id']),
      kind: LookingKind.of(json['tag']) ?? LookingKind.player,
      author: author.isEmpty ? 'Player' : author,
      authorId: _text(json['userId']),
      username: _text(json['username']),
      avatarUrl: _text(json['avatarUrl']),
      title: _text(json['title']),
      body: _text(json['body']),
      details: details.isEmpty ? null : LookingDetails.fromJson(details),
      city: _text(json['city']),
      byWhatsApp: json['contact'] == 'whatsapp',
      createdAt: at == 0 ? null : DateTime.fromMillisecondsSinceEpoch(at),
    );
  }

  final String id;
  final LookingKind kind;
  final String author;
  final String authorId;
  final String username;
  final String avatarUrl;

  /// What the author of an older app wrote, and a summary for older apps.
  final String title;
  final String body;

  /// Null for a post of an older app.
  final LookingDetails? details;
  final String city;

  /// The author shows their number to signed-in people who tap Contact.
  final bool byWhatsApp;
  final DateTime? createdAt;

  /// The post as a sentence; the words between two `**` are the wish itself.
  String get sentence {
    final it = details;
    if (it == null) return title;
    final side = it.team.isEmpty
        ? "$author's team"
        : "$author's team (${it.team})";
    final role = it.roleText;
    return switch (kind) {
      LookingKind.match =>
        '$side is looking for an opponent to play a **match**.',
      LookingKind.team =>
        '$author is looking for a **team** to join'
            '${role.isEmpty ? '' : ' as ${_a(role)}'}.',
      LookingKind.player =>
        '$side is looking for '
            '${role.isEmpty ? 'a **player**' : _a('**$role**')} to join them.',
      LookingKind.tournament => '$side is looking for a **tournament** to play.',
      LookingKind.teams =>
        '$author is an organiser and looks for **teams for a tournament**.',
      LookingKind.ground =>
        '$author is looking for a **ground**'
            '${it.purpose == null ? '' : ' for a ${it.purpose}'}.',
      _ =>
        '$author is looking for ${_a('**${kind.label.toLowerCase()}**')}'
            '${it.purpose == null ? '' : ' for a ${it.purpose}'}.',
    };
  }

  /// "an umpire", "a bowler"; the word may be bold.
  static String _a(String word) =>
      '${RegExp('^[*]*[aeiou]', caseSensitive: false).hasMatch(word) ? 'an' : 'a'} $word';

  /// What matters most, in a few words each.
  List<String> get facts {
    final it = details;
    if (it == null) return const [];
    return [
      if (it.tournamentName.isNotEmpty) it.tournamentName,
      if (it.when.isNotEmpty) it.when,
      if (it.roleText.isNotEmpty) it.roleText,
      if (kind == LookingKind.ground || kind.isOfficial)
        ?lookingPurposes[it.purpose],
      ?lookingDays[it.days],
      if (it.neededTeams case final needed?) _teams(needed, 'needed'),
      if (it.overs case final overs?) '$overs overs',
      ?lookingGrounds[it.ground],
    ];
  }

  static String _teams(int n, String what) =>
      '$n ${n == 1 ? 'team' : 'teams'} $what';

  /// What the author added in their own words.
  String get note => details == null
      ? body
      : body
            .split('\n')
            .where((line) => !line.startsWith(_bullet))
            .join('\n')
            .trim();

  /// The body for the server: the facts for older apps, then the [note].
  static String bodyOf(LookingPost post, String note) => [
    for (final fact in post.facts) '$_bullet$fact',
    if (post.city.isNotEmpty) '$_bullet${post.city}',
    if (note.trim().isNotEmpty) note.trim(),
  ].join('\n');
}

typedef LookingPage = ({List<LookingPost> items, int? next, bool canAnswer});

class LookingApi {
  const LookingApi();

  static String _path(String id) => '/posts/${Uri.encodeComponent(id)}';

  /// The newest first. `canAnswer` is false on a server that is older than
  /// this app: it lists the posts, but knows neither cities nor messages.
  Future<LookingPage> posts({
    LookingKind? kind,
    List<String> cities = const [],
    int offset = 0,
  }) async {
    final query = Uri(
      queryParameters: {
        'kind': 'looking',
        'limit': '20',
        if (offset > 0) 'offset': '$offset',
        'tag': ?kind?.id,
        if (cities.isNotEmpty) 'city': cities,
      },
    ).query;
    final json = await readAsViewer('/posts?$query');
    final canAnswer = json.containsKey('nextOffset');
    final posts = [
      if (json['items'] case final List<dynamic> items)
        for (final item in items)
          if (item is Map) LookingPost.fromJson(_map(item)),
    ];
    return (
      items: canAnswer || kind == null
          ? posts
          : posts.where((post) => post.kind == kind).toList(),
      next: (json['nextOffset'] as num?)?.toInt(),
      canAnswer: canAnswer,
    );
  }

  /// With the chat this person already has about it, if any.
  Future<({LookingPost post, String? chatId})> post(String id) async {
    final json = await readAsViewer(_path(id));
    return (
      post: LookingPost.fromJson(_map(json['post'])),
      chatId: json['conversationId']?.toString(),
    );
  }

  Future<void> create(LookingPost post, {required String note}) =>
      ApiClient().v1('POST', '/posts', {
        'kind': 'looking',
        'tag': post.kind.id,
        'title': _short(post.sentence.replaceAll('**', '')),
        'body': LookingPost.bodyOf(post, note),
        'details': post.details!.toJson(),
        'city': post.city,
        'contact': post.byWhatsApp ? 'whatsapp' : 'message',
      });

  /// The server takes 120 characters.
  static String _short(String text) =>
      text.length <= 120 ? text : '${text.substring(0, 119).trimRight()}…';

  Future<void> delete(String id) => ApiClient().v1('DELETE', _path(id));

  Future<Conversation> message(String id, String text, String clientId) async =>
      Conversation.fromJson(
        _map(
          (await ApiClient().v1('POST', '${_path(id)}/messages', {
            'text': text,
            'clientId': clientId,
          }))['conversation'],
        ),
      );

  /// The WhatsApp number of an author who agreed to show it.
  Future<String> phone(String id) async =>
      _text((await ApiClient().v1('POST', '${_path(id)}/contact'))['phone']);

  Future<void> report(String token, LookingPost post, String reason) =>
      V1Api().reportContent(
        accessToken: token,
        entityType: 'post',
        entityId: post.id,
        reason: reason,
      );
}
