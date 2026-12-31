import 'dart:convert';

import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Loads the app's own fonts. The test font is much wider than they are, so
/// widths are only right with these.
Future<void> loadAppFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  const fonts = {
    'InstrumentSans': [400, 500, 600, 700],
    'WixMadeforDisplay': [600, 700],
    'SplineSansMono': [400, 500, 600],
  };
  for (final MapEntry(key: family, value: weights) in fonts.entries) {
    final loader = FontLoader(family);
    for (final weight in weights) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await loader.load();
  }
}

/// Answers the app's requests from [routes] (path to JSON) and remembers them.
/// A route can also be a function of the request, and answer an
/// [http.Response] for anything but a plain 200. A path that is not listed
/// answers 404.
class FakeServer {
  FakeServer(this.routes);

  final Map<String, Object?> routes;
  final List<String> requests = [];
  final List<Object?> bodies = [];

  /// While true no request gets through, as without a connection.
  bool offline = false;

  int count(String path) => requests.where((r) => r == 'GET $path').length;

  static http.Response error(int status, String code, String message) =>
      http.Response(
        jsonEncode({
          'error': {'code': code, 'message': message},
        }),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Future<T> run<T>(Future<T> Function() body) => http.runWithClient(
    body,
    () => MockClient((request) async {
      if (offline) throw http.ClientException('no connection');
      final path = request.url.path;
      requests.add('${request.method} $path');
      if (request.method != 'GET') {
        final json =
            request.headers['content-type']?.startsWith('application/json') ??
            false;
        bodies.add(json && request.body.isNotEmpty ? jsonDecode(request.body) : null);
      }
      final answer = routes['${request.method} $path'] ?? routes[path];
      final value = answer is Object? Function(http.Request)
          ? answer(request)
          : answer;
      if (value is http.Response) return value;
      return http.Response(
        jsonEncode(value ?? {'error': 'not found'}),
        value == null ? 404 : 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );
}

const longTeamA = 'Royal Challengers Bhayandar Cricket Club';
const longTeamB = 'Sunrisers Ghatkopar Warriors XI';

/// A phone's worth of data with long names: a live match, an upcoming one and
/// finished ones, all of the tournament "[tournament]".
Map<String, Object?> sampleState(String tournament) {
  final teams = [
    const Team(id: 'ta', name: longTeamA, shortName: 'RCBH'),
    const Team(id: 'tb', name: longTeamB, shortName: 'SGWX'),
  ];
  final players = [
    for (final team in ['ta', 'tb'])
      for (var i = 1; i <= 11; i++)
        Player(
          id: '$team$i',
          name: 'Venkatanarasimharajuvaripeta Lakshminarayan $i',
          teamId: team,
        ),
  ];
  Match match(String id, MatchStatus status, [String result = '']) => Match(
    id: id,
    teamAId: 'ta',
    teamBId: 'tb',
    overs: 20,
    tossWinnerId: 'ta',
    tossDecision: TossDecision.bat,
    venue: 'Jawaharlal Nehru International Cricket Stadium, Mumbai',
    tournament: tournament,
    status: status,
    resultText: result,
    createdAt: DateTime(2026, 12, 20),
  );
  final matches = [
    match('m_live', MatchStatus.live),
    match('m_next', MatchStatus.setup),
    for (var i = 0; i < 12; i++)
      match('m_old$i', MatchStatus.completed, '$longTeamA won by 128 runs'),
  ];
  final innings = [
    for (final id in ['m_live', 'm_old0'])
      Innings(
        id: '${id}_i1',
        matchId: id,
        battingTeamId: 'ta',
        bowlingTeamId: 'tb',
        number: 1,
      ),
  ];
  final events = [
    for (final id in ['m_live', 'm_old0'])
      for (var i = 0; i < 40; i++)
        BallEvent(
          id: '${id}_$i',
          inningsId: '${id}_i1',
          seq: i + 1,
          batterId: 'ta${1 + i ~/ 6}',
          nonStrikerId: 'ta11',
          bowlerId: 'tb${1 + i % 5}',
          runsBat: i % 7 == 5 ? 0 : const [4, 6, 1, 2][i % 4],
          isWicket: i % 7 == 5,
          wicketType: i % 7 == 5 ? WicketType.bowled : null,
          dismissedPlayerId: i % 7 == 5 ? 'ta${1 + i ~/ 6}' : null,
        ),
  ];
  return {
    'teams': [for (final t in teams) t.toMap()],
    'players': [for (final p in players) p.toMap()],
    'matches': [for (final m in matches) m.toMap()],
    'innings': [for (final i in innings) i.toMap()],
    'events': [for (final e in events) e.toMap()],
    'matchPlayers': [
      for (final m in ['m_live', 'm_old0'])
        for (final p in players)
          MatchPlayer(
            matchId: m,
            teamId: p.teamId!,
            playerId: p.id,
            battingOrder: 1,
          ).toMap(),
    ],
  };
}

/// A highlight as the server sends it.
Map<String, Object?> sampleHighlight(
  String id, {
  String event = 'six',
  int? start = 754,
  bool video = true,
  bool automatic = false,
  String player = 'Venkatanarasimharajuvaripeta Lakshminarayan',
}) => {
  'id': id,
  'matchId': 'm_live',
  'event': event,
  'ballRef': 'ball_$id',
  'video': video
      ? {'id': 'v1', 'youtubeId': 'aaaaaaaaaaa', 'kind': 'live'}
      : null,
  'startSeconds': start,
  'endSeconds': start == null ? null : start + 20,
  'automaticTime': automatic,
  'player': {'id': 'ta1', 'name': player},
  'team': {'id': 'ta', 'name': longTeamA},
  'tournament': {'id': 'cup1', 'name': 'Maharashtra Inter-District Cup'},
  'match': {'teamA': longTeamA, 'teamB': longTeamB},
  'over': '4.3',
  'innings': 1,
};

/// An app that has read its data from the fake server; signed in when asked.
Future<AppState> startApp({bool signedIn = false}) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(CricketRepository());
  ApiClient.accessToken = () => state.session?.token ?? '';
  addTearDown(() => ApiClient.accessToken = () => '');
  await state.repository.refresh();
  if (signedIn) {
    await state.signInWithV1(
      const V1Session(
        accessToken: 'token',
        refreshToken: 'refresh',
        expiresIn: 900,
        user: V1User(id: 'u1', name: 'Asha', onboardingCompleted: true),
      ),
    );
  }
  return state;
}
