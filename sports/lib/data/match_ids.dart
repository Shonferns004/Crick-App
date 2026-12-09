import 'dart:math';

/// Generates a short 7-digit numeric match id, e.g. `4821937`.
///
/// Screen/overlay links stay tiny: `https://host/<theme-slug>/<match-id>`.
/// [taken] lets the caller avoid ids already used on this device.
String newMatchId({Set<String> taken = const {}}) {
  final random = Random.secure();
  for (var attempt = 0; attempt < 100; attempt++) {
    final id = (1000000 + random.nextInt(9000000)).toString();
    if (!taken.contains(id)) return id;
  }
  var fallback = 1000000 + (DateTime.now().microsecondsSinceEpoch % 9000000);
  while (taken.contains(fallback.toString())) {
    fallback = fallback >= 9999999 ? 1000000 : fallback + 1;
  }
  return fallback.toString();
}
