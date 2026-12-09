import 'package:cricket_app/data/api_client.dart';
import 'package:cricket_app/ui/overlay_event_map.dart';
import 'package:flutter_test/flutter_test.dart';

RemoteOverlayPackage _package(List<(String, String)> graphics) {
  return RemoteOverlayPackage(
    id: 'pkg',
    name: 'Minimal',
    slug: 'minimal',
    version: '0.1.0',
    graphics: [
      for (final (key, name) in graphics)
        RemoteOverlayGraphic(key: key, name: name, file: 'renderer/index.html'),
    ],
  );
}

void main() {
  final minimal = _package(const [
    ('k-four', 'Four'),
    ('k-main', 'Main Scoreboard'),
    ('k-start', 'Match Start'),
    ('k-six', 'Six'),
    ('k-wicket', 'Wicket'),
    ('k-title', 'Match opening Title'),
    ('k-ticker', 'Neon Ticker'),
  ]);

  test('matches boundary and wicket templates by name, not generated key', () {
    expect(overlayKeyForEvent(minimal, 'four'), 'k-four');
    expect(overlayKeyForEvent(minimal, 'six'), 'k-six');
    expect(overlayKeyForEvent(minimal, 'wicket'), 'k-wicket');
  });

  test('missing templates return null so the caller can skip', () {
    expect(overlayKeyForEvent(minimal, 'wide'), isNull);
    expect(overlayKeyForEvent(minimal, 'noBall'), isNull);
    expect(overlayKeyForEvent(minimal, 'batter50'), isNull);
    expect(overlayKeyForEvent(minimal, 'team50'), isNull);
  });

  test('event strip excludes scoreboard, start, title and ticker', () {
    final keys = minimal.graphics
        .where(isOverlayEventGraphic)
        .map((graphic) => graphic.key)
        .toList();
    expect(keys, ['k-four', 'k-six', 'k-wicket']);
  });

  test('team and batter milestone names do not collide', () {
    final mixed = _package(const [
      ('k-team50', 'Team 50'),
      ('k-fifty', 'Batter Fifty'),
    ]);
    expect(overlayKeyForEvent(mixed, 'batter50'), 'k-fifty');
    expect(overlayKeyForEvent(mixed, 'team50'), 'k-team50');
  });

  test('extras and a hat-trick match common naming', () {
    final extras = _package(const [
      ('k-nb', 'No-Ball'),
      ('k-wd', 'Wide'),
      ('k-lb', 'Leg Bye'),
      ('k-ht', 'Hat-Trick'),
    ]);
    expect(overlayKeyForEvent(extras, 'noBall'), 'k-nb');
    expect(overlayKeyForEvent(extras, 'wide'), 'k-wd');
    expect(overlayKeyForEvent(extras, 'legBye'), 'k-lb');
    expect(overlayKeyForEvent(extras, 'hatTrick'), 'k-ht');
  });

  test('stable studio template IDs match without display names', () {
    final keyed = _package(const [
      ('event-six', 'Max hit'),
      ('event-four', 'Cracked away'),
      ('event-wicket', 'Breakthrough'),
      ('event-milestone', 'Landmark'),
    ]);
    expect(overlayKeyForEvent(keyed, 'six'), 'event-six');
    expect(overlayKeyForEvent(keyed, 'four'), 'event-four');
    expect(overlayKeyForEvent(keyed, 'wicket'), 'event-wicket');
    expect(overlayKeyForEvent(keyed, 'batter50'), 'event-milestone');
    expect(keyed.graphics.every(isOverlayEventGraphic), isTrue);
  });

  test(
    'scoreboard, ticker and summaries are persistent, event cards revert',
    () {
      RemoteOverlayGraphic graphic(String name) =>
          RemoteOverlayGraphic(key: name, name: name, file: '');
      expect(isPersistentOverlayGraphic(graphic('Main Scoreboard')), isTrue);
      expect(isPersistentOverlayGraphic(graphic('Neon Ticker')), isTrue);
      expect(isPersistentOverlayGraphic(graphic('Batting summary')), isTrue);
      expect(isPersistentOverlayGraphic(graphic('Six')), isFalse);
      expect(isTransientOverlayGraphic(graphic('Match opening Title')), isTrue);
    },
  );

  test('new-batter cards are found only when the theme has them', () {
    final withCards = _package(const [
      ('k-summary', 'Batting summary'),
      ('k-intro', 'Player Introduction'),
    ]);
    expect(overlayKeyForEvent(withCards, 'batterStats'), 'k-summary');
    expect(overlayKeyForEvent(withCards, 'playerIntro'), 'k-intro');

    final bare = _package(const [('k-six', 'Six')]);
    expect(overlayKeyForEvent(bare, 'batterStats'), isNull);
    expect(overlayKeyForEvent(bare, 'playerIntro'), isNull);
  });
}
