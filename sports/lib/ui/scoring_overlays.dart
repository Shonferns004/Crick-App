import 'dart:async';

import '../data/api_client.dart';
import '../data/models.dart';
import 'overlay_event_map.dart';

/// Shows the graphics of the match's overlay theme while it is scored: the
/// wicket card after a wicket, the batter's card for the next one.
class OverlayCues {
  OverlayCues({
    required this.matchId,
    required this.slug,
    required this.onLoaded,
  });

  final String matchId;

  /// The theme chosen for the match; empty for none.
  final String Function() slug;

  /// The themes are known now.
  final void Function() onLoaded;

  static const _eventMs = 5000;
  static const _cardDelay = Duration(milliseconds: 5200);

  List<RemoteOverlayPackage> _packages = const [];
  Future<List<RemoteOverlayPackage>>? _loading;
  Timer? _card;
  DateTime? _wicketAt;
  bool _gone = false;

  Future<void> warm() async {
    _packages = await (_loading ??= ApiClient().overlayPackages());
    if (!_gone) onLoaded();
  }

  void dispose() {
    _gone = true;
    _card?.cancel();
  }

  /// Another ball or page follows: the batter's card does not come any more.
  void stopCard() {
    _card?.cancel();
    _wicketAt = null;
  }

  void wicketFell() => _wicketAt = DateTime.now();

  /// The overlay package chosen for this match, if it is published.
  RemoteOverlayPackage? get _package {
    final chosen = slug().trim();
    if (chosen.isEmpty || chosen == 'builtin') return null;
    for (final package in _packages) {
      if (package.slug == chosen) return package;
    }
    return null;
  }

  Future<RemoteOverlayPackage?> _ready() async {
    final chosen = slug().trim();
    if (chosen.isEmpty || chosen == 'builtin') return null;
    if (_packages.isEmpty) await warm();
    return _package;
  }

  /// Every template the selected theme ships, so the scorer can cue any of
  /// them: scoreboard, ticker, intros, event cards and custom graphics.
  List<RemoteOverlayGraphic> get templates {
    final seen = <String>{};
    return [
      for (final graphic in _package?.graphics ?? const <RemoteOverlayGraphic>[])
        if (seen.add(graphic.key)) graphic,
    ];
  }

  /// Persistent graphics (scoreboard, ticker, summaries) stay on screen; event
  /// cards and intros play once and return to the base graphic.
  Future<void> show(RemoteOverlayGraphic graphic) async {
    _card?.cancel();
    await ApiClient().showOverlayGraphic(
      matchId: matchId,
      graphic: graphic.key,
      transient: isTransientOverlayGraphic(graphic),
      duration: _eventMs,
    );
  }

  /// Fires the first event template the theme actually has, then stops.
  /// Missing templates are skipped silently.
  Future<void> fire(List<String> eventIds) async {
    if (eventIds.isEmpty) return;
    final package = await _ready();
    if (package == null) return;
    for (final eventId in eventIds) {
      final key = overlayKeyForEvent(package, eventId);
      if (key == null) continue;
      await ApiClient().showOverlayGraphic(
        matchId: matchId,
        graphic: key,
        transient: true,
        duration: _eventMs,
      );
      return;
    }
  }

  /// The card of the batter on strike, once the graphic of the wicket (or of
  /// the milestone) is over.
  void batterCardSoon() {
    final fell = _wicketAt;
    var wait = _cardDelay;
    if (fell != null) {
      wait -= DateTime.now().difference(fell);
      const least = Duration(milliseconds: 800);
      if (wait < least) wait = least;
    }
    _card?.cancel();
    _card = Timer(wait, () => unawaited(_showBatterCard()));
  }

  /// Only when the selected theme actually has a batter or player template.
  Future<void> _showBatterCard() async {
    final package = await _ready();
    if (package == null) return;
    final key =
        overlayKeyForEvent(package, 'batterStats') ??
        overlayKeyForEvent(package, 'playerIntro');
    if (key == null) return;
    await ApiClient().showOverlayGraphic(
      matchId: matchId,
      graphic: key,
      transient: true,
      duration: 6000,
    );
  }
}

/// The score around one ball, to see what it brought.
typedef ScoreAround = ({int batter, int team, int bowlerWickets});

int wicketsOfBowler(List<BallEvent> events, String bowlerId) => events
    .where(
      (ball) =>
          ball.bowlerId == bowlerId &&
          ball.isWicket &&
          ball.wicketType?.creditedToBowler == true,
    )
    .length;

/// What the overlay may show after [ball], the most important first: one ball
/// shows one graphic.
List<String> overlayEventsOf(
  BallEvent ball, {
  required List<BallEvent> events,
  required ScoreAround before,
  required ScoreAround after,
}) {
  final ids = <String>[];
  final byBowler = [
    for (final event in events)
      if (event.bowlerId == ball.bowlerId && event.isDelivery) event,
  ];
  if (byBowler.length >= 3 &&
      byBowler
          .skip(byBowler.length - 3)
          .every((event) => event.wicketType?.creditedToBowler == true)) {
    ids.add('hatTrick');
  }
  for (final (wickets, id) in const [(5, 'fiveWicket'), (3, 'threeWicket')]) {
    if (before.bowlerWickets < wickets && after.bowlerWickets >= wickets) {
      ids.add(id);
    }
  }
  if (ball.countsAsWicket) ids.add('wicket');
  switch (ball.extraType) {
    case ExtraType.wide:
      ids.add('wide');
    case ExtraType.noBall:
      ids.add('noBall');
    case ExtraType.bye:
      ids.add('bye');
    case ExtraType.legBye:
      ids.add('legBye');
    case ExtraType.penalty:
      // A batter who left between two balls is no penalty.
      if (!ball.isWicket) ids.add('penalty');
    case ExtraType.none:
      break;
  }
  for (final runs in const [200, 150, 100, 50, 30]) {
    if (before.batter < runs && after.batter >= runs) ids.add('batter$runs');
  }
  for (final runs in const [200, 150, 100, 50]) {
    if (before.team < runs && after.team >= runs) ids.add('team$runs');
  }
  if (ball.extraType == ExtraType.none) {
    if (ball.isSix) ids.add('six');
    if (ball.isFour) ids.add('four');
  }
  return ids;
}
