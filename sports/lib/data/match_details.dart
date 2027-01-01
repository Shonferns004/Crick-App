/// What a match and a ball carry besides runs and teams. Both are sent to the
/// server as they are; keys this app does not know are kept, so a newer app
/// loses nothing when an older one saves the same match.
library;

/// The wide, no-ball, wagon-wheel and last-batter rules of one match.
class MatchRules {
  const MatchRules({
    this.wideCounts = false,
    this.wideRuns = 1,
    this.noBallCounts = false,
    this.noBallRuns = 1,
    this.ignoreLastOvers = 0,
    this.lastBatter = false,
    this.wheelDots = false,
    this.wheelRuns = false,
    this.wheelStroke = false,
  });

  /// A wide (no-ball) is one of the six balls of the over.
  final bool wideCounts;
  final bool noBallCounts;

  /// Runs given for the wide (no-ball) itself.
  final int wideRuns;
  final int noBallRuns;

  /// In the last overs the normal rules apply again: one run and a new ball.
  final int ignoreLastOvers;

  /// The last batter bats on alone.
  final bool lastBatter;

  /// When to ask where a ball was hit; fours, sixes and outs always ask.
  final bool wheelDots;
  final bool wheelRuns;

  /// Also ask which stroke was played.
  final bool wheelStroke;

  static const standard = MatchRules();

  /// The rules for the next ball, [legalBalls] into an innings of [overs].
  MatchRules at(int legalBalls, int overs) =>
      ignoreLastOvers > 0 && legalBalls >= (overs - ignoreLastOvers) * 6
      ? MatchRules(
          lastBatter: lastBatter,
          wheelDots: wheelDots,
          wheelRuns: wheelRuns,
          wheelStroke: wheelStroke,
        )
      : this;

  MatchRules copyWith({
    bool? wideCounts,
    int? wideRuns,
    bool? noBallCounts,
    int? noBallRuns,
    int? ignoreLastOvers,
    bool? lastBatter,
    bool? wheelDots,
    bool? wheelRuns,
    bool? wheelStroke,
  }) => MatchRules(
    wideCounts: wideCounts ?? this.wideCounts,
    wideRuns: wideRuns ?? this.wideRuns,
    noBallCounts: noBallCounts ?? this.noBallCounts,
    noBallRuns: noBallRuns ?? this.noBallRuns,
    ignoreLastOvers: ignoreLastOvers ?? this.ignoreLastOvers,
    lastBatter: lastBatter ?? this.lastBatter,
    wheelDots: wheelDots ?? this.wheelDots,
    wheelRuns: wheelRuns ?? this.wheelRuns,
    wheelStroke: wheelStroke ?? this.wheelStroke,
  );

  factory MatchRules.fromJson(Object? json) {
    if (json is! Map) return standard;
    int whole(Object? value, int fallback) =>
        value is num ? value.toInt().clamp(0, 20) : fallback;
    return MatchRules(
      wideCounts: json['wideCounts'] == true,
      wideRuns: whole(json['wideRuns'], 1),
      noBallCounts: json['noBallCounts'] == true,
      noBallRuns: whole(json['noBallRuns'], 1),
      ignoreLastOvers: whole(json['ignoreLastOvers'], 0),
      lastBatter: json['lastBatter'] == true,
      wheelDots: json['wheelDots'] == true,
      wheelRuns: json['wheelRuns'] == true,
      wheelStroke: json['wheelStroke'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'wideCounts': wideCounts,
    'wideRuns': wideRuns,
    'noBallCounts': noBallCounts,
    'noBallRuns': noBallRuns,
    'ignoreLastOvers': ignoreLastOvers,
    'lastBatter': lastBatter,
    'wheelDots': wheelDots,
    'wheelRuns': wheelRuns,
    'wheelStroke': wheelStroke,
  };
}

/// How a match ended when the scorer ended it by hand.
class MatchEnding {
  const MatchEnding({
    required this.kind,
    this.winnerId,
    this.reason = '',
    this.allOvers = false,
  });

  /// won, draw or abandoned.
  final String kind;
  final String? winnerId;
  final String reason;

  /// Count every over of both sides for the net run rate.
  final bool allOvers;

  /// "ESW won (Walkover)".
  String inWords(String winner) {
    final why = reason.trim().isEmpty ? '' : ' (${reason.trim()})';
    return switch (kind) {
      'draw' => 'Match drawn$why',
      'abandoned' => 'Match abandoned$why',
      _ => '$winner won$why',
    };
  }

  static MatchEnding? fromJson(Object? json) => json is Map
      ? MatchEnding(
          kind: json['kind']?.toString() ?? '',
          winnerId: json['winnerId']?.toString(),
          reason: json['reason']?.toString() ?? '',
          allOvers: json['allOvers'] == true,
        )
      : null;

  Map<String, Object?> toJson() => {
    'kind': kind,
    if (winnerId != null) 'winnerId': winnerId,
    if (reason.isNotEmpty) 'reason': reason,
    'allOvers': allOvers,
  };
}

/// A remark of the scorer: "New ball taken", with the score when it was made.
class ScorerNote {
  const ScorerNote({required this.text, required this.at, this.score = ''});

  final String text;
  final String score;
  final DateTime at;

  factory ScorerNote.fromJson(Map<Object?, Object?> json) => ScorerNote(
    text: json['text']?.toString() ?? '',
    score: json['score']?.toString() ?? '',
    at: DateTime.fromMillisecondsSinceEpoch(
      (json['at'] as num?)?.toInt() ?? 0,
    ),
  );

  Map<String, Object?> toJson() => {
    'text': text,
    'score': score,
    'at': at.millisecondsSinceEpoch,
  };
}

/// Everything about a match that is not teams, overs, toss or place.
class MatchDetails {
  const MatchDetails([this.raw = const {}]);

  final Map<String, Object?> raw;

  factory MatchDetails.fromJson(Object? json) =>
      json is Map && json.isNotEmpty
      ? MatchDetails(Map<String, Object?>.from(json))
      : const MatchDetails();

  /// A copy with [changes]; a null removes the key.
  MatchDetails change(Map<String, Object?> changes) {
    final next = {...raw, ...changes}..removeWhere((_, value) => value == null);
    return MatchDetails(next);
  }

  bool get isEmpty => raw.isEmpty;

  String _text(String key) => raw[key]?.toString() ?? '';

  Map<String, String> _people(String key) {
    final value = raw[key];
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.value != null) '${entry.key}': '${entry.value}',
    };
  }

  /// "Limited Overs", "Tennis", "Turf": the words shown to people.
  String get format => _text('format');
  String get ballType => _text('ballType');
  String get pitchType => _text('pitchType');

  /// The tournament round this match belongs to.
  String get round => _text('round');

  MatchRules get rules => MatchRules.fromJson(raw['rules']);

  /// The overs (1, 2, 3 ...) of powerplay 1, 2 and 3.
  List<List<int>> get powerPlays => [
    if (raw['powerPlays'] case final List<Object?> lists)
      for (final list in lists)
        [
          if (list is List)
            for (final over in list)
              if (over is num) over.toInt(),
        ],
  ];

  /// Nobody has tossed the coin yet: the toss saved with the match is none.
  bool get tossOpen => raw['tossOpen'] == true;

  /// Why play has stopped: "Drinks", "Rain"; empty while playing.
  String get breakStatus => _text('break');

  /// Team id to player id.
  Map<String, String> get captains => _people('captains');
  Map<String, String> get keepers => _people('keepers');
  Map<String, String> get twelfthMen => _people('twelfthMen');

  List<ScorerNote> get notes => [
    if (raw['notes'] case final List<Object?> notes)
      for (final note in notes)
        if (note is Map) ScorerNote.fromJson(note),
  ];

  MatchEnding? get ending => MatchEnding.fromJson(raw['result']);

  /// The overs of the first innings, when the chase was made shorter.
  int? get firstOvers => (raw['firstOvers'] as num?)?.toInt();

  /// The target was changed by rain (DLS) or by hand.
  bool get isRevised => raw['revised'] is Map;
  String get revisedBy =>
      raw['revised'] is Map ? '${(raw['revised'] as Map)['method'] ?? ''}' : '';

  /// The resources (DLS) each side had, in percent; null while untouched.
  double? get firstResources => _revised('first');
  double? get secondResources => _revised('second');

  /// Overs a side before any were lost.
  int? get oversBefore => _revised('was')?.toInt();

  double? _revised(String key) => raw['revised'] is Map
      ? ((raw['revised'] as Map)[key] as num?)?.toDouble()
      : null;

  /// How the scorer ended innings [number] by hand: "All out", "Declared";
  /// empty for the usual way.
  String endedBy(int number) =>
      raw['ended'] is Map ? '${(raw['ended'] as Map)['$number'] ?? ''}' : '';

  /// Penalty runs the batting side gave away: the other side starts with them.
  List<int> get carried => [
    if (raw['carried'] case final List<Object?> list)
      for (final runs in list)
        if (runs is num) runs.toInt(),
  ];

  /// Corrections of the scorecard, in words.
  List<ScorerNote> get edits => [
    if (raw['edits'] case final List<Object?> edits)
      for (final edit in edits)
        if (edit is Map) ScorerNote.fromJson(edit),
  ];
}

/// The places on the field a ball can be hit to, for a right-handed batter.
enum ShotArea {
  thirdMan('Third man'),
  deepFineLeg('Deep fine leg'),
  deepSquareLeg('Deep square leg'),
  deepMidWicket('Deep mid wicket'),
  longOn('Long on'),
  longOff('Long off'),
  deepCover('Deep cover'),
  deepPoint('Deep point');

  const ShotArea(this.label);
  final String label;

  static ShotArea? of(String? name) {
    for (final area in values) {
      if (area.name == name) return area;
    }
    return null;
  }
}

/// Which side of the stumps the bowler comes from.
enum BowlingSide {
  over('Over the wicket'),
  between('Between the wicket'),
  round('Round the wicket');

  const BowlingSide(this.label);
  final String label;
}

/// What one ball needs besides its runs.
class BallDetails {
  const BallDetails({
    this.shot,
    this.stroke,
    this.ran = false,
    this.counts = false,
    this.given,
    this.via,
    this.side,
    this.how,
    this.brilliant = false,
  });

  static const none = BallDetails();

  final ShotArea? shot;

  /// "Cover drive", when the match asks for it.
  final String? stroke;

  /// A four or six the batters ran: no boundary.
  final bool ran;

  /// This wide or no-ball is one of the six balls of the over.
  final bool counts;

  /// Runs for the wide or no-ball itself; null for the usual one.
  final int? given;

  /// 'bye' or 'legBye': the other runs of a no-ball were not off the bat.
  final String? via;
  final BowlingSide? side;

  /// 'mankad', 'behind', 'bonus': only for the words on the scorecard.
  final String? how;

  /// The scorer marked the catch as a brilliant one.
  final bool brilliant;

  factory BallDetails.fromJson(Object? json) {
    if (json is! Map || json.isEmpty) return none;
    return BallDetails(
      shot: ShotArea.of(json['shot']?.toString()),
      stroke: json['stroke']?.toString(),
      ran: json['ran'] == true,
      counts: json['legal'] == true,
      given: (json['pen'] as num?)?.toInt(),
      via: json['via']?.toString(),
      side: BowlingSide.values
          .where((side) => side.name == json['side']?.toString())
          .firstOrNull,
      how: json['how']?.toString(),
      brilliant: json['brilliant'] == true,
    );
  }

  /// Null when there is nothing to save.
  Map<String, Object?>? toJson() {
    final json = <String, Object?>{
      if (shot != null) 'shot': shot!.name,
      if (stroke != null) 'stroke': stroke,
      if (ran) 'ran': true,
      if (counts) 'legal': true,
      if (given != null && given != 1) 'pen': given,
      if (via != null) 'via': via,
      if (side != null) 'side': side!.name,
      if (how != null) 'how': how,
      if (brilliant) 'brilliant': true,
    };
    return json.isEmpty ? null : json;
  }

  BallDetails copyWith({ShotArea? shot, String? stroke, BowlingSide? side}) =>
      BallDetails(
        shot: shot ?? this.shot,
        stroke: stroke ?? this.stroke,
        ran: ran,
        counts: counts,
        given: given,
        via: via,
        side: side ?? this.side,
        how: how,
        brilliant: brilliant,
      );
}

/// The longest innings that can be scored.
const mostMatchOvers = 999;

/// Up to here the overs of a bowler follow from the overs of the match; for a
/// longer one the scorer types them.
const mostUsualOvers = 50;

/// The most overs one bowler may bowl: a fifth of the innings, and at least
/// two once an innings is five overs or longer.
int oversPerBowlerFor(int overs) =>
    overs < 1 ? 0 : (overs < 5 ? 1 : (overs / 5).ceil().clamp(2, overs));

/// The usual powerplay: six of twenty overs, ten of fifty.
int powerPlayFor(int overs) => switch (overs) {
  < 1 => 0,
  < 5 => 1,
  >= 50 => 10,
  _ => (overs * 0.3).round(),
};
