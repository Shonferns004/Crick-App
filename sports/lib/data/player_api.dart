import 'api_client.dart';
import 'badge_api.dart';
import 'message_api.dart';
import 'models.dart';
import 'organiser_api.dart' show readAsViewer;
import 'scoring_lock.dart';

/// A player of a team, as the team page shows them.
class SquadPlayer {
  const SquadPlayer({
    required this.id,
    required this.name,
    this.role = PlayerRole.batter,
    this.joined = false,
    this.admin = false,
    this.captain = false,
    this.avatarUrl = '',
  });

  factory SquadPlayer.fromJson(Map<String, dynamic> json) => SquadPlayer(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    role: PlayerRole.values.asNameMap()[json['role']] ?? PlayerRole.batter,
    joined: json['joined'] == true,
    admin: json['admin'] == true,
    captain: json['captain'] == true,
    avatarUrl: json['avatarUrl']?.toString() ?? '',
  );

  final String id;
  final String name;
  final PlayerRole role;

  /// Plays with their own account.
  final bool joined;

  /// May change the team.
  final bool admin;
  final bool captain;
  final String avatarUrl;
}

/// The account behind a player, when there is one.
typedef PlayerUser = ({
  String id,
  String name,
  String username,
  String city,
  String avatarUrl,
  String coverUrl,
  String playingRole,
  String battingStyle,
  String bowlingStyle,
  bool me,
});

/// A tournament the player had a match in, with photos to see.
typedef TournamentGallery = ({String id, String name});

List<TournamentGallery> galleriesOf(Object? json) => [
  if (json is List)
    for (final item in json)
      if (item is Map && '${item['id'] ?? ''}'.isNotEmpty)
        (id: '${item['id']}', name: '${item['name'] ?? ''}'),
];

/// What is known about one player besides their scorecards.
class PlayerCard {
  const PlayerCard({
    required this.id,
    required this.name,
    this.role = PlayerRole.batter,
    this.teamName = '',
    this.teamCity = '',
    this.playerIds = const {},
    this.badges = const [],
    this.galleries = const [],
    this.views = 0,
    this.user,
    this.conversationId,
  });

  factory PlayerCard.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? part(String key) =>
        json[key] is Map ? Map<String, dynamic>.from(json[key] as Map) : null;
    final player = part('player') ?? const {};
    final team = part('team') ?? const {};
    final user = part('user');
    String of(Map<String, dynamic> map, String key) =>
        map[key]?.toString().trim() ?? '';
    return PlayerCard(
      id: of(player, 'id'),
      name: of(player, 'name'),
      role: PlayerRole.values.asNameMap()[player['role']] ?? PlayerRole.batter,
      teamName: of(team, 'name'),
      teamCity: of(team, 'city'),
      playerIds: {
        if (json['playerIds'] case final List<dynamic> ids)
          for (final id in ids) id.toString(),
      },
      badges: [
        if (json['badges'] case final List<dynamic> badges)
          for (final badge in badges)
            if (badge is Map)
              AwardedBadge.fromJson(Map<String, dynamic>.from(badge)),
      ],
      galleries: galleriesOf(json['galleries']),
      views: (json['views'] as num?)?.toInt() ?? 0,
      user: user == null
          ? null
          : (
              id: of(user, 'id'),
              name: of(user, 'name'),
              username: of(user, 'username'),
              city: of(user, 'city'),
              avatarUrl: of(user, 'avatarUrl'),
              coverUrl: of(user, 'coverUrl'),
              playingRole: of(user, 'playingRole'),
              battingStyle: of(user, 'battingStyle'),
              bowlingStyle: of(user, 'bowlingStyle'),
              me: user['me'] == true,
            ),
      conversationId: json['conversationId']?.toString(),
    );
  }

  final String id;
  final String name;
  final PlayerRole role;
  final String teamName;
  final String teamCity;

  /// The same person has one player in each of their teams.
  final Set<String> playerIds;
  final List<AwardedBadge> badges;
  final List<TournamentGallery> galleries;
  final int views;
  final PlayerUser? user;

  /// The chat with this player, when they were written to before.
  final String? conversationId;

  String get city =>
      user != null && user!.city.isNotEmpty ? user!.city : teamCity;
  String get avatarUrl => user?.avatarUrl ?? '';
  bool get me => user?.me ?? false;

  /// In the shape of the signed-in person's own cricket profile.
  Map<String, dynamic> get profile => {
    'name': name,
    'username': user?.username ?? '',
    'avatarUrl': avatarUrl,
    'coverUrl': user?.coverUrl ?? '',
    'city': city,
    'role': user != null && user!.playingRole.isNotEmpty
        ? user!.playingRole
        : role.label,
    'battingStyle': user?.battingStyle ?? '',
    'bowlingStyle': user?.bowlingStyle ?? '',
    'playerId': id,
    'playerIds': [...playerIds],
  };

  /// Follow and message need somebody with an account who is not me.
  bool get canBeContacted => user != null && !me;
}

/// The team page and the players on it.
class PlayerApi {
  const PlayerApi();

  Future<List<SquadPlayer>> squad(String teamId) async {
    final json = await readAsViewer(
      '/teams/${Uri.encodeComponent(teamId)}/squad',
    );
    return [
      if (json['players'] case final List<dynamic> players)
        for (final player in players)
          if (player is Map)
            SquadPlayer.fromJson(Map<String, dynamic>.from(player)),
    ];
  }

  Future<PlayerCard> card(String playerId) async => PlayerCard.fromJson(
    await readAsViewer(
      '/players/${Uri.encodeComponent(playerId)}/card'
      '?deviceId=${Uri.encodeQueryComponent(await ScoringLock.deviceId())}',
    ),
  );

  /// Writes to a player; they decide whether to answer.
  Future<Conversation> message(
    String playerId,
    String text,
    String clientId,
  ) async {
    final json = await ApiClient().v1(
      'POST',
      '/players/${Uri.encodeComponent(playerId)}/messages',
      {'text': text, 'clientId': clientId},
    );
    return Conversation.fromJson(
      Map<String, dynamic>.from(json['conversation'] as Map),
    );
  }

  /// Once more after a "no": the chat knows only the account.
  Future<Conversation> messageAccount(
    String userId,
    String text,
    String clientId,
  ) => message('user:$userId', text, clientId);
}
