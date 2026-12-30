import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/api_client.dart';
import '../data/gallery_api.dart';
import '../data/message_api.dart';
import '../data/photo_files.dart';
import '../data/repository.dart';
import 'retry_queue.dart';

/// A chosen photo that is not in the gallery yet.
class PhotoUpload extends QueuedWork {
  PhotoUpload({
    required super.account,
    required this.tournamentId,
    required this.clientId,
    required this.source,
    this.base,
    this.width = 0,
    this.height = 0,
    super.error,
  });

  final String tournamentId;
  final String clientId;

  /// The photo as it was chosen.
  final String source;

  /// Path of the two files made from it, without their endings; null until
  /// they are made.
  String? base;
  int width;
  int height;

  File get photo => File('$base.jpg');
  File get thumb => File('${base}_t.jpg');

  /// What can be shown meanwhile.
  File get preview => base == null ? File(source) : thumb;

  @override
  Map<String, Object?> toJson() => {
    'account': account,
    'tournament': tournamentId,
    'clientId': clientId,
    'source': source,
    'base': ?base,
    'width': width,
    'height': height,
    'error': ?error,
  };
}

/// Photos on their way to a gallery. They go on while the person does other
/// things in the app, two at a time so that scoring keeps its connection.
class GalleryUploads extends RetryQueue<PhotoUpload> {
  GalleryUploads._() : super('gallery_uploads', workers: 2);

  static final GalleryUploads instance = GalleryUploads._();

  @visibleForTesting
  PhotoFiles files = const PhotoFiles();
  static const _api = GalleryApi();

  final _uploaded = StreamController<(String, GalleryPhoto)>.broadcast(
    sync: true,
  );

  /// The tournament and the photo that everybody can see now.
  Stream<(String, GalleryPhoto)> get uploaded => _uploaded.stream;

  List<PhotoUpload> of(String tournamentId) => [
    for (final item in mine)
      if (item.tournamentId == tournamentId) item,
  ];

  Future<void> add(String tournamentId, List<String> paths) => put([
    for (final path in paths)
      PhotoUpload(
        account: CricketRepository.account(),
        tournamentId: tournamentId,
        clientId: MessageApi.newClientId(),
        source: path,
      ),
  ]);

  @override
  PhotoUpload read(Map<String, dynamic> json) => PhotoUpload(
    account: json['account'] as String,
    tournamentId: json['tournament'] as String,
    clientId: json['clientId'] as String,
    source: json['source'] as String,
    base: json['base'] as String?,
    width: json['width'] as int,
    height: json['height'] as int,
    error: json['error'] as String?,
  );

  @override
  Future<void> deliver(PhotoUpload item) async {
    if (item.base == null) await _prepare(item);
    final photo = await item.photo.readAsBytes();
    final links = await _api.uploadLinks(
      item.tournamentId,
      clientId: item.clientId,
      bytes: photo.length,
      width: item.width,
      height: item.height,
    );
    if (links.photo case final url?) await _api.upload(url, photo);
    if (links.thumb case final url?) {
      await _api.upload(url, await item.thumb.readAsBytes());
    }
    final added = await _api.complete(item.tournamentId, links.id);
    _uploaded.add((item.tournamentId, added));
  }

  Future<void> _prepare(PhotoUpload item) async {
    try {
      final base = '${(await files.folder()).path}/${item.clientId}';
      final (width, height) = await files.shrink(item.source, '$base.jpg');
      await files.thumbnail(item.source, '${base}_t.jpg');
      item
        ..base = base
        ..width = width
        ..height = height;
      await save();
    } catch (_) {
      throw const ApiException(
        'This photo could not be read. Please choose it again.',
        status: 422,
      );
    }
  }

  @override
  void dropped(PhotoUpload item) {
    if (item.base == null) return;
    for (final file in [item.photo, item.thumb]) {
      file.delete().catchError((_) => file);
    }
  }
}
