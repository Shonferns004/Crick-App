import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api.dart';
import 'api_client.dart';

/// Replay engine status returned by ActiScore.
class ReplayStatus {
  const ReplayStatus({
    required this.connected,
    required this.engine,
    required this.engineLabel,
    required this.recording,
    required this.bufferSeconds,
    required this.phase,
    required this.status,
    required this.message,
    this.requestId,
    this.matchId,
    this.eventType = '',
    this.ballId = '',
    this.speed = 1,
    this.camera = 'auto',
    this.clipDurationMs = 0,
    this.clipPath = '',
    this.error,
    this.autoHighlight = 'broadcast',
    this.autoDelayMs = 4500,
    this.switchInMs = 1400,
    this.switchOutMs = 800,
  });

  final bool connected;
  final String engine;
  final String engineLabel;
  final bool recording;
  final int bufferSeconds;
  final String phase;
  final String status;
  final String message;
  final String? requestId;
  final String? matchId;
  final String eventType;
  final String ballId;
  final double speed;
  final String camera;
  final int clipDurationMs;
  final String clipPath;
  final String? error;
  final String autoHighlight;
  final int autoDelayMs;
  final int switchInMs;
  final int switchOutMs;

  bool get busy => const {
    'preparing',
    'replay-in',
    'switching',
    'playing',
    'replay-out',
    'returning',
  }.contains(phase);

  bool get playing => phase == 'playing';
  bool get ready => connected && !busy;

  factory ReplayStatus.fromJson(Map<String, dynamic> json) {
    final settings = (json['settings'] ?? const {}) as Map<String, dynamic>;
    final error = json['error'];
    return ReplayStatus(
      connected: json['connected'] == true,
      engine: (json['engine'] ?? 'offline').toString(),
      engineLabel: (json['engineLabel'] ?? json['engine'] ?? 'Replay engine').toString(),
      recording: json['recording'] == true,
      bufferSeconds: (json['bufferSeconds'] as num?)?.toInt() ??
          (settings['bufferSeconds'] as num?)?.toInt() ??
          30,
      phase: (json['phase'] ?? 'idle').toString(),
      status: (json['status'] ?? 'idle').toString(),
      message: (json['message'] ?? '').toString(),
      requestId: json['requestId']?.toString(),
      matchId: json['matchId']?.toString(),
      eventType: (json['eventType'] ?? '').toString(),
      ballId: (json['ballId'] ?? '').toString(),
      speed: (json['speed'] as num?)?.toDouble() ??
          (settings['speed'] as num?)?.toDouble() ??
          1,
      camera: (json['camera'] ?? settings['camera'] ?? 'auto').toString(),
      clipDurationMs: (json['clipDurationMs'] as num?)?.toInt() ?? 0,
      clipPath: (json['clipPath'] ?? '').toString(),
      error: error is Map ? (error['message'] ?? error['code'] ?? '').toString() : error?.toString(),
      autoHighlight: (settings['autoHighlight'] ?? 'broadcast').toString(),
      autoDelayMs: (settings['autoDelayMs'] as num?)?.toInt() ?? 4500,
      switchInMs: (settings['switchInMs'] as num?)?.toInt() ?? 1400,
      switchOutMs: (settings['switchOutMs'] as num?)?.toInt() ?? 800,
    );
  }

  factory ReplayStatus.disconnected([String? matchId]) => ReplayStatus(
    connected: false,
    engine: 'offline',
    engineLabel: 'No video engine',
    recording: false,
    bufferSeconds: 30,
    phase: 'idle',
    status: 'disconnected',
    message: 'Start the local replay bridge on the OBS/vMix PC.',
    matchId: matchId,
  );
}

class ReplaySettings {
  const ReplaySettings({
    required this.bufferSeconds,
    required this.autoHighlight,
    required this.autoDelayMs,
    required this.switchInMs,
    required this.switchOutMs,
    required this.speed,
    required this.camera,
  });

  final int bufferSeconds;
  final String autoHighlight;
  final int autoDelayMs;
  final int switchInMs;
  final int switchOutMs;
  final double speed;
  final String camera;

  factory ReplaySettings.fromMap(Map<String, dynamic> map) => ReplaySettings(
    bufferSeconds: (map['bufferSeconds'] as num?)?.toInt() ?? 30,
    autoHighlight: (map['autoHighlight'] ?? 'broadcast').toString(),
    autoDelayMs: (map['autoDelayMs'] as num?)?.toInt() ?? 4500,
    switchInMs: (map['switchInMs'] as num?)?.toInt() ?? 1400,
    switchOutMs: (map['switchOutMs'] as num?)?.toInt() ?? 800,
    speed: (map['speed'] as num?)?.toDouble() ?? 1,
    camera: (map['camera'] ?? 'auto').toString(),
  );
}

class ReplayApi {
  Future<String> _base() async {
    final base = await ApiClient().baseUrl();
    if (base == null) throw const ApiException('Cannot reach the ActiScore server.');
    return base;
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'x-sync-key': kSyncKey,
  };

  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final base = await _base();
    final uri = Uri.parse('$base/api$path');
    late http.Response res;
    if (method == 'POST') {
      res = await http.post(uri, headers: _headers, body: jsonEncode(body ?? {}));
    } else if (method == 'PATCH') {
      res = await http.patch(uri, headers: _headers, body: jsonEncode(body ?? {}));
    } else {
      res = await http.get(uri, headers: _headers);
    }
    final decoded = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body);
    if (res.statusCode >= 400) {
      final message = decoded is Map ? (decoded['error'] ?? decoded['message'] ?? 'Replay request failed') : 'Replay request failed';
      throw ApiException(message.toString());
    }
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  Future<ReplayStatus> status(String matchId) async {
    final json = await _json('GET', '/replay/status?matchId=${Uri.encodeQueryComponent(matchId)}');
    return ReplayStatus.fromJson(json);
  }

  Future<ReplaySettings> settings() async {
    final json = await _json('GET', '/replay/settings');
    final map = (json['settings'] ?? const {}) as Map<String, dynamic>;
    return ReplaySettings.fromMap(map);
  }

  Future<ReplaySettings> updateSettings(Map<String, dynamic> patch) async {
    final json = await _json('PATCH', '/replay/settings', body: patch);
    final map = (json['settings'] ?? const {}) as Map<String, dynamic>;
    return ReplaySettings.fromMap(map);
  }

  Future<ReplayStatus> start({
    required String matchId,
    String eventType = '',
    String? ballId,
    double speed = 1,
    String camera = 'auto',
    int bufferSeconds = 30,
  }) async {
    final json = await _json('POST', '/replay/start', body: {
      'matchId': matchId,
      'eventType': eventType,
      'ballId': ballId,
      'speed': speed,
      'camera': camera,
      'bufferSeconds': bufferSeconds,
      'saveHighlight': true,
    });
    return ReplayStatus.fromJson(json);
  }

  Future<ReplayStatus> cancel(String matchId, {String? requestId}) async {
    final json = await _json('POST', '/replay/cancel', body: {
      'matchId': matchId,
      'requestId': requestId,
    });
    return ReplayStatus.fromJson(json);
  }

  Future<ReplayStatus> returnLive(String matchId, {String? requestId}) async {
    final json = await _json('POST', '/replay/return-live', body: {
      'matchId': matchId,
      'requestId': requestId,
    });
    return ReplayStatus.fromJson(json);
  }
}
