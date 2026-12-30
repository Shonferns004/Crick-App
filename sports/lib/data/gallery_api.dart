import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'v1_api.dart';

/// A photo of a tournament's gallery.
class GalleryPhoto {
  const GalleryPhoto({
    required this.id,
    required this.url,
    required this.thumbUrl,
    this.width = 1,
    this.height = 1,
    this.caption = '',
    this.addedBy = '',
  });

  factory GalleryPhoto.fromJson(Map<String, dynamic> json) => GalleryPhoto(
    id: json['id']?.toString() ?? '',
    url: json['url']?.toString() ?? '',
    thumbUrl: json['thumbUrl']?.toString() ?? '',
    width: (json['width'] as num?)?.toInt() ?? 1,
    height: (json['height'] as num?)?.toInt() ?? 1,
    caption: json['caption']?.toString() ?? '',
    addedBy: json['addedBy']?.toString() ?? '',
  );

  final String id;
  final String url;

  /// A small copy for the grid.
  final String thumbUrl;
  final int width;
  final int height;
  final String caption;
  final String addedBy;
}

typedef GalleryPage = ({
  List<GalleryPhoto> items,
  String? nextCursor,
  bool canEdit,
});

/// Where the two files of a photo go; null when the server has them already.
typedef UploadLinks = ({String id, String? photo, String? thumb});

class GalleryApi {
  const GalleryApi();

  static String _path(String tournamentId) =>
      '/tournaments/${Uri.encodeComponent(tournamentId)}/media';

  Future<GalleryPage> list(
    String tournamentId, {
    String? cursor,
    int limit = 30,
  }) async {
    final query = Uri(
      queryParameters: {'limit': '$limit', 'cursor': ?cursor},
    ).query;
    final path = '${_path(tournamentId)}?$query';
    final json = ApiClient.accessToken().isEmpty
        ? await V1Api().fetchPublic(path)
        : await ApiClient().v1('GET', path);
    return (
      items: [
        for (final item in (json['items'] as List?) ?? const [])
          GalleryPhoto.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
      nextCursor: json['nextCursor']?.toString(),
      canEdit: json['canEdit'] == true,
    );
  }

  /// [clientId] stays the same each time a photo is tried, so it is only added
  /// once.
  Future<UploadLinks> uploadLinks(
    String tournamentId, {
    required String clientId,
    required int bytes,
    required int width,
    required int height,
  }) async {
    final json = await ApiClient().v1('POST', '${_path(tournamentId)}/uploads', {
      'files': [
        {
          'clientId': clientId,
          'mime': 'image/jpeg',
          'bytes': bytes,
          'width': width,
          'height': height,
        },
      ],
    });
    final item = (json['items'] as List).first as Map;
    return (
      id: item['id'].toString(),
      photo: item['uploadUrl']?.toString(),
      thumb: item['thumbUploadUrl']?.toString(),
    );
  }

  /// Sends a file straight to the storage.
  Future<void> upload(String url, Uint8List bytes) async {
    final http.Response res;
    try {
      res = await http
          .put(
            Uri.parse(url),
            headers: const {'content-type': 'image/jpeg'},
            body: bytes,
          )
          .timeout(const Duration(minutes: 2));
    } catch (_) {
      throw const ApiException('No connection.');
    }
    // Anything else is told by [complete]: the file may be there already.
    if (res.statusCode >= 500 || res.statusCode == 429) {
      throw ApiException('The photo storage is busy.', status: res.statusCode);
    }
  }

  /// The files are sent; from now on everybody sees the photo.
  Future<GalleryPhoto> complete(String tournamentId, String photoId) async {
    final json = await ApiClient().v1(
      'POST',
      '${_path(tournamentId)}/${Uri.encodeComponent(photoId)}/complete',
    );
    return GalleryPhoto.fromJson(
      Map<String, dynamic>.from(json['photo'] as Map),
    );
  }

  Future<void> remove(String tournamentId, String photoId) => ApiClient().v1(
    'DELETE',
    '${_path(tournamentId)}/${Uri.encodeComponent(photoId)}',
  );

  Future<void> report(String tournamentId, String photoId, String reason) =>
      ApiClient().v1(
        'POST',
        '${_path(tournamentId)}/${Uri.encodeComponent(photoId)}/report',
        {'reason': reason},
      );
}
