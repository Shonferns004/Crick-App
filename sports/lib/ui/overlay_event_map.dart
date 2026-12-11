import '../data/api_client.dart';

/// Template name aliases for every scoring event ActiScore can put on the
/// overlay.
///
/// Imported packages use readable names ("Four", "Six", "Wicket") but their
/// keys are generated (`custom-mxemto84`), so lookups always match the graphic
/// name, never the key.
const Map<String, List<String>> kOverlayEventAliases = {
  'hatTrick': ['hat trick', 'hat-trick', 'hattrick'],
  'fiveWicket': ['five for', 'five wicket', '5 wicket', 'fifer'],
  'threeWicket': ['three for', 'three wicket', '3 wicket'],
  'wicket': ['wicket', 'out'],
  'wide': ['wide', 'wd'],
  'noBall': ['no ball', 'noball', 'nb'],
  'bye': ['bye', 'byes'],
  'legBye': ['leg bye', 'leg byes', 'lb'],
  'penalty': ['penalty'],
  'batter200': ['200', 'double hundred', 'milestone'],
  'batter150': ['150', 'milestone'],
  'batter100': ['100', 'hundred', 'milestone'],
  'batter50': ['50', 'fifty', 'milestone'],
  'batter30': ['30', 'thirty', 'milestone'],
  'team200': ['team 200', 'team milestone'],
  'team150': ['team 150', 'team milestone'],
  'team100': ['team 100', 'team hundred', 'team milestone'],
  'team50': ['team 50', 'team fifty', 'team milestone'],
  'six': ['six', 'sixer', 'maximum', 'boundary'],
  'four': ['four', 'boundary'],
  // Cued when a new batter walks in after a wicket.
  'batterStats': [
    'batter stats',
    'batsman stats',
    'batter summary',
    'batsman summary',
    'batting summary',
    'batter',
    'batsman',
  ],
  'playerIntro': [
    'player intro',
    'player introduction',
    'player card',
    'batter card',
    'player profile',
  ],
};

/// Lowercase, replace punctuation with spaces and collapse whitespace so
/// "No-Ball", "no ball" and "NOBALL" all become comparable.
String normalizeOverlayName(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// True when [name] contains one of the [aliases] as a whole word/phrase.
bool overlayNameMatches(String name, List<String> aliases) {
  final normalized = normalizeOverlayName(name);
  if (normalized.isEmpty) return false;
  final haystack = ' $normalized ';
  for (final alias in aliases) {
    final needle = normalizeOverlayName(alias);
    if (needle.isEmpty) continue;
    if (haystack.contains(' $needle ')) return true;
  }
  return false;
}

/// The key of the first graphic in [package] that represents [eventId].
///
/// Matches the template name first and the stable key too, so a package that
/// uses `event-six` / `event-four` style ids works with no name conventions.
/// Returns null when the theme has no template for that event, which callers
/// treat as "skip silently".
String? overlayKeyForEvent(RemoteOverlayPackage package, String eventId) {
  final aliases = kOverlayEventAliases[eventId];
  if (aliases == null) return null;
  for (final graphic in package.graphics) {
    if (_graphicMatchesEvent(graphic, eventId, aliases)) return graphic.key;
  }
  return null;
}

/// Event templates are the ones worth exposing on the scoring pad. Base
/// graphics (scoreboard, ticker, match start/title, intros) stay out.
bool isOverlayEventGraphic(RemoteOverlayGraphic graphic) {
  for (final entry in kOverlayEventAliases.entries) {
    if (_graphicMatchesEvent(graphic, entry.key, entry.value)) return true;
  }
  return false;
}

bool _graphicMatchesEvent(
  RemoteOverlayGraphic graphic,
  String eventId,
  List<String> aliases,
) {
  final name = normalizeOverlayName(graphic.name);
  final key = normalizeOverlayName(graphic.key);
  if (name.isEmpty && key.isEmpty) return false;
  // Skip only when neither the name nor the key qualifies for the event.
  if (_skipForEvent(eventId, name) && _skipForEvent(eventId, key)) return false;
  return overlayNameMatches(graphic.name, aliases) ||
      overlayNameMatches(graphic.key, aliases);
}

/// Base graphics that stay on screen until another cue replaces them.
bool isPersistentOverlayGraphic(RemoteOverlayGraphic graphic) {
  final text = normalizeOverlayName('${graphic.name} ${graphic.key}');
  if (text.contains('scoreboard')) return true;
  if (text.contains('summary')) return true;
  if (text.contains('compact')) return true;
  if (' $text '.contains(' ticker ')) return true;
  return false;
}

/// Events and one-shot cards that auto-revert to the base graphic.
bool isTransientOverlayGraphic(RemoteOverlayGraphic graphic) =>
    !isPersistentOverlayGraphic(graphic);

/// Batter milestones must not hijack team/partnership graphics, and team
/// milestones must only match graphics that actually say "team".
bool _skipForEvent(String eventId, String name) {
  if (eventId.startsWith('team')) return !name.contains('team');
  if (eventId.startsWith('batter')) {
    return name.contains('team') || name.contains('partner');
  }
  return false;
}
