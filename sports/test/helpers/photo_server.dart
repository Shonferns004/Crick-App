import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every photo of the web with [photo], and with "not found" while it
/// is null.
class PhotoServer {
  PhotoServer([this.photo]) {
    debugNetworkImageHttpClientProvider = () => _Client(this);
    addTearDown(() => debugNetworkImageHttpClientProvider = null);
    addTearDown(PaintingBinding.instance.imageCache.clear);
  }

  Uint8List? photo;
  int asked = 0;
}

class _Client implements HttpClient {
  _Client(this._server);
  final PhotoServer _server;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    _server.asked++;
    return _Request(_server.photo);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Request implements HttpClientRequest {
  _Request(this._photo);
  final Uint8List? _photo;

  @override
  Future<HttpClientResponse> close() async => _Response(_photo);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this._photo);
  final Uint8List? _photo;

  @override
  int get statusCode => _photo == null ? 404 : 200;
  @override
  int get contentLength => _photo?.length ?? 0;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.fromIterable([?_photo]).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  Future<E> drain<E>([E? futureValue]) async => futureValue as E;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
