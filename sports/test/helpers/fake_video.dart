import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Stands for the phone's video player: remembers what was opened and played.
class FakeVideo extends VideoPlayerPlatform {
  FakeVideo({this.length = const Duration(seconds: 43)});

  final Duration length;

  /// The addresses, in the order they were opened.
  final List<String> opened = [];

  /// The players that are playing now.
  final Set<int> playing = {};
  final Set<int> alive = {};
  final Map<int, Duration> positions = {};
  final Map<int, StreamController<VideoEvent>> _events = {};

  /// Such addresses do not open.
  bool Function(String url) broken = (_) => false;

  /// Until this is done, no film gets ready.
  Future<void>? wait;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = opened.length;
    final url = options.dataSource.uri ?? '';
    opened.add(url);
    alive.add(id);
    final events = _events[id] = StreamController<VideoEvent>(
      onCancel: () async {},
    );
    unawaited(() async {
      await wait;
      if (events.isClosed) return;
      if (broken(url)) {
        events.addError(
          PlatformException(code: 'VideoError', message: 'no film'),
        );
        return;
      }
      events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: length,
          size: const Size(1280, 720),
        ),
      );
    }());
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    playing.remove(playerId);
    alive.remove(playerId);
    unawaited(_events[playerId]!.close());
  }

  @override
  Future<void> play(int playerId) async => playing.add(playerId);

  @override
  Future<void> pause(int playerId) async => playing.remove(playerId);

  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      positions[playerId] = position;

  @override
  Future<Duration> getPosition(int playerId) async =>
      positions[playerId] ?? Duration.zero;

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);
}
