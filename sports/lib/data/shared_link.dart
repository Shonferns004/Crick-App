import 'api.dart';

/// Web address of a page of the app, such as `/t/<id>`. A build that talks to
/// a server on the local network still shares links that open for everybody.
String publicLink(String path) =>
    '${kPublicBaseUrl.startsWith('https://') ? kPublicBaseUrl : 'https://ticker.acticossportsandevents.com'}$path';

/// Finds the ActiScore link inside [text], which may be a whole WhatsApp
/// message, and returns the place in the app it opens (`/t/…`, `/m/…` or
/// `/invite/…`). Null when there is no link, or when several different links
/// were pasted.
String? routeFromSharedText(String text) {
  final routes = RegExp(
    r'https?://[^\s/]+(/(?:t|m|invite(?:/(?:team|tournament))?)/[A-Za-z0-9_-]+)',
  ).allMatches(text).map((match) => match.group(1)!).toSet();
  return routes.length == 1 ? routes.first : null;
}
