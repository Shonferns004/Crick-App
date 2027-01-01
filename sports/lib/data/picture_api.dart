import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'api_client.dart';
import 'gallery_api.dart';
import 'photo_files.dart';

enum PictureKind { banner, logo, avatar, cover, story }

/// A ready-made banner or logo that anybody may use.
class Design {
  const Design({required this.id, required this.name, required this.url});

  final String id;
  final String name;
  final String url;
}

/// Banners and logos of tournaments and teams, profile photos, covers and
/// photos for a story.
class PictureApi {
  const PictureApi();

  Future<List<Design>> designs(PictureKind kind) async {
    final json = await ApiClient().v1('GET', '/designs');
    final items = json[kind == PictureKind.logo ? 'logos' : 'banners'];
    return [
      if (items is List)
        for (final item in items)
          if (item is Map)
            Design(
              id: '${item['id']}',
              name: '${item['name']}',
              url: '${item['url']}',
            ),
    ];
  }

  /// Sends a photo of this phone and answers its web address.
  Future<String> upload(PictureKind kind, String path) async =>
      (await send(kind, path)).url;

  /// The same, with the name the server knows the photo by.
  Future<({String id, String url})> send(PictureKind kind, String path) async {
    final folder = await getTemporaryDirectory();
    final small = File(
      '${folder.path}/picture_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    try {
      if (kind == PictureKind.avatar) {
        await const PhotoFiles().portrait(path, small.path);
      } else {
        await const PhotoFiles().shrink(path, small.path);
      }
      final Uint8List bytes = await small.readAsBytes();
      final started = await ApiClient().v1('POST', '/pictures', {
        'kind': kind.name,
        'mime': 'image/jpeg',
        'bytes': bytes.length,
      });
      await const GalleryApi().upload('${started['uploadUrl']}', bytes);
      final done = await ApiClient()
          .v1('POST', '/pictures/${started['id']}/complete');
      return (id: '${started['id']}', url: '${done['url']}');
    } finally {
      if (await small.exists()) await small.delete();
    }
  }
}
