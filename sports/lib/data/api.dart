/// Override with `--dart-define=API_BASE=https://your-app.onrender.com`.
const String _apiOverride = String.fromEnvironment('API_BASE');

/// Backend endpoints, baked into the app so there is nothing to configure.
///
/// The server can be reached on more than one address depending on which
/// network the phone is on, so the client probes these in order and uses the
/// first one that answers `/api/health`.
const List<String> kApiCandidates = <String>[
  // An explicit --dart-define=API_BASE wins outright. Mixing servers is how the
  // app ends up scoring a match that the OBS overlay can never see.
  if (_apiOverride != '') ...[
    _apiOverride,
  ] else ...[
    'https://crikapp-api.onrender.com', // hosted API
    // 'http://192.168.0.139:5000', // local backend on Wi-Fi
    // 'http://127.0.0.1:5000', // adb reverse over USB
  ],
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

/// Live streaming runs inside the backend process (MediaMTX child).
/// Override at build time: --dart-define=LIVE_HOST=100.x.x.x
const String _liveHostOverride = String.fromEnvironment('LIVE_HOST');
const String kServerHost = _liveHostOverride != '' ? _liveHostOverride : '192.168.1.170';
const int kRtmpPort = int.fromEnvironment('LIVE_RTMP_PORT', defaultValue: 1935);
const int kHlsPort = int.fromEnvironment('LIVE_HLS_PORT', defaultValue: 8888);
const int kWebrtcPort = int.fromEnvironment('LIVE_WEBRTC_PORT', defaultValue: 8889);
const bool kLiveSecure = bool.fromEnvironment('LIVE_SECURE');
const String kStreamKey = String.fromEnvironment('STREAM_KEY', defaultValue: 'cricket');
const String kSyncKey = String.fromEnvironment('SYNC_KEY', defaultValue: 'cricket');
