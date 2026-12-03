/// Override with `--dart-define=API_BASE=https://your-app.onrender.com`.
const String _apiOverride = String.fromEnvironment('API_BASE');

/// Backend endpoints, baked into the app so there is nothing to configure.
///
/// The server can be reached on more than one address depending on which
/// network the phone is on, so the client probes these in order and uses the
/// first one that answers `/api/health`.
const List<String> kApiCandidates = <String>[
  if (_apiOverride.isNotEmpty) _apiOverride,
  'http://192.168.1.170:5000', // PC Ethernet
  'http://192.168.0.123:5000', // PC Wi-Fi
  'http://127.0.0.1:5000', // adb reverse over USB
];

/// Preferred address. Kept for places that just need to show something.
const String kApiBaseUrl = 'http://192.168.1.170:5000';

/// Paths used by the app. Keep them in one place so a route rename is one edit.
class ApiPaths {
  static const health = '/api/health';
  static const live = '/api/live';
  static const tickers = '/api/tickers';
  static const matches = '/api/matches';
  static const posts = '/api/posts';
  static const products = '/api/products';
}

/// Live streaming runs inside the same backend process (MediaMTX child).
const String kServerHost = '192.168.1.170';
const int kRtmpPort = 1935;
const int kHlsPort = 8888;
const String kStreamKey = 'cricket';
