import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

/// Publishes the phone camera to MediaMTX over WHIP (WebRTC HTTP ingest).
/// MediaMTX turns that into HLS/RTMP, so OBS and the app see the same stream.
class WhipPublisher extends ChangeNotifier {
  RTCVideoRenderer? _renderer;
  RTCPeerConnection? _pc;
  MediaStream? _stream;
  bool _live = false;
  bool _connecting = false;
  String? _error;
  String? _location;

  RTCVideoRenderer? get renderer => _renderer;
  bool get isLive => _live;
  bool get isConnecting => _connecting;
  String? get error => _error;
  bool get hasPreview => _renderer?.srcObject != null;

  Future<void> start({required String whipUrl}) async {
    if (_connecting || _live) return;
    _error = null;
    _connecting = true;
    notifyListeners();

    try {
      _renderer ??= RTCVideoRenderer();
      await _renderer!.initialize();

      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {
          'facingMode': 'environment',
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
          'frameRate': {'ideal': 30},
        },
      });
      _stream = stream;
      _renderer!.srcObject = stream;
      notifyListeners();

      final pc = await createPeerConnection({
        'iceServers': [
          {'urls': 'stun:stun.l.google.com:19302'},
        ],
        'sdpSemantics': 'unified-plan',
        'bundlePolicy': 'max-bundle',
      });
      _pc = pc;

      for (final track in stream.getTracks()) {
        await pc.addTrack(track, stream);
      }

      final offer = await pc.createOffer({
        'offerToReceiveAudio': false,
        'offerToReceiveVideo': false,
      });
      await pc.setLocalDescription(offer);
      await _waitForIce(pc);

      final local = await pc.getLocalDescription();
      final sdp = local?.sdp ?? offer.sdp ?? '';
      final res = await http
          .post(
            Uri.parse(whipUrl),
            headers: {'Content-Type': 'application/sdp'},
            body: sdp,
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw 'Server rejected the stream (${res.statusCode}). Is MediaMTX running on that host?';
      }

      await pc.setRemoteDescription(RTCSessionDescription(res.body, 'answer'));
      _location = res.headers['location'];
      _live = true;
    } catch (err) {
      _error = err.toString().replaceFirst('Exception: ', '');
      await stop(notify: false);
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }

  Future<void> _waitForIce(RTCPeerConnection pc) {
    final completer = Completer<void>();
    pc.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !completer.isCompleted) {
        completer.complete();
      }
    };
    return completer.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () {},
    );
  }

  Future<void> stop({bool notify = true}) async {
    final location = _location;
    _location = null;
    _live = false;

    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;

    try {
      await _stream?.dispose();
    } catch (_) {}
    _stream = null;

    if (_renderer != null) _renderer!.srcObject = null;

    if (location != null) {
      try {
        await http
            .delete(Uri.parse(location))
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
    }

    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    stop(notify: false);
    _renderer?.dispose();
    super.dispose();
  }
}
