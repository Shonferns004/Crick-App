import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Highlights somebody keeps for later, on this phone. Only their ids: the
/// video stays on YouTube.
abstract final class SavedHighlights {
  static const _key = 'saved_highlights';

  /// The server gives this many at once.
  static const most = 40;

  /// The newest one comes first.
  static final ValueNotifier<List<String>> ids = ValueNotifier(const []);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    ids.value = prefs.getStringList(_key) ?? const [];
  }

  static bool has(String id) => ids.value.contains(id);

  /// Keeps [id], or lets it go. True when it is kept now.
  static Future<bool> toggle(String id) async {
    final keep = !has(id);
    ids.value = [
      if (keep) id,
      for (final other in ids.value)
        if (other != id) other,
    ].take(most).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, ids.value);
    return keep;
  }
}
