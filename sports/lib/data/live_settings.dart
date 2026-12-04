import 'dart:math';

import 'api.dart';

/// Where the video comes from. OBS (or any encoder) pushes RTMP to the media
/// server; the phone only plays the HLS output. That is what makes "works with
/// OBS" possible at all: the app is a player, not an encoder.
class LiveSettings {
  const LiveSettings({
    required this.host,
    this.rtmpPort = 1935,
    this.hlsPort = 8888,
    this.secure = false,
    required this.streamKey,
  });

  final String host;
  final int rtmpPort;
  final int hlsPort;
  final bool secure;
  final String streamKey;

  static const defaults = LiveSettings(
    host: kServerHost,
    rtmpPort: kRtmpPort,
    hlsPort: kHlsPort,
    secure: kLiveSecure,
    streamKey: kStreamKey,
  );

  String get rtmpUrl => 'rtmp://$host:$rtmpPort/live';

  String get _scheme => secure ? 'https' : 'http';

  String get _hlsAuthority {
    final defaultPort = secure ? 443 : 80;
    return hlsPort == defaultPort ? host : '$host:$hlsPort';
  }

  /// HLS playlist the app plays and the watch page uses.
  String get playlistUrl =>
      '$_scheme://$_hlsAuthority/live/$streamKey/index.m3u8';

  /// WebRTC/WHEP endpoint MediaMTX exposes — lower latency than HLS.
  String get whepHint => '$_scheme://$_hlsAuthority/live/$streamKey';

  bool get isConfigured =>
      host.trim().isNotEmpty && streamKey.trim().isNotEmpty;

  LiveSettings copyWith({
    String? host,
    int? rtmpPort,
    int? hlsPort,
    bool? secure,
    String? streamKey,
  }) => LiveSettings(
    host: host ?? this.host,
    rtmpPort: rtmpPort ?? this.rtmpPort,
    hlsPort: hlsPort ?? this.hlsPort,
    secure: secure ?? this.secure,
    streamKey: streamKey ?? this.streamKey,
  );

  static String generateKey() {
    const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random.secure();
    return List.generate(
      12,
      (_) => alphabet[rand.nextInt(alphabet.length)],
    ).join();
  }
}

class LiveSettingsStore {
  /// Streaming is served by the same backend, so the addresses are constants.
  Future<LiveSettings> load() async => LiveSettings.defaults;

  Future<void> save(LiveSettings settings) async {
    // Intentionally ignored: the server address is baked in.
  }
}
