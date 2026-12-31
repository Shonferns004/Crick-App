import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

/// Makes the files that are uploaded from a photo somebody chose. They are new
/// JPEGs, so where it was taken and with what stays on the phone.
class PhotoFiles {
  const PhotoFiles();

  static const _longSide = 1600;
  static const _thumbShortSide = 300;

  static Future<(int, int)> _size(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final picture = await ui.ImageDescriptor.encoded(buffer);
    final size = (picture.width, picture.height);
    picture.dispose();
    buffer.dispose();
    return size;
  }

  /// Writes the full-screen photo to [target] and answers its size.
  Future<(int, int)> shrink(String source, String target) async {
    var short = 1200;
    try {
      final (width, height) = await _size(await File(source).readAsBytes());
      final scale = max(1, max(width, height) / _longSide);
      short = (min(width, height) / scale).round();
    } catch (_) {
      // A format only the phone itself can read; its size is not known.
    }
    await _write(source, target, short, 80);
    return _size(await File(target).readAsBytes());
  }

  /// Writes the small photo of the grid to [target].
  Future<void> thumbnail(String source, String target) =>
      _write(source, target, _thumbShortSide, 72);

  /// Writes a profile photo to [target].
  Future<void> portrait(String source, String target) =>
      _write(source, target, 720, 82);

  static Future<void> _write(
    String source,
    String target,
    int shortSide,
    int quality,
  ) async {
    final bytes = await FlutterImageCompress.compressWithFile(
      source,
      // The plugin takes these as the smallest size the photo may get.
      minWidth: shortSide,
      minHeight: shortSide,
      quality: quality,
    );
    if (bytes == null) throw const FormatException('not a photo');
    await File(target).writeAsBytes(bytes, flush: true);
  }

  /// Kept until the photo is uploaded, also when the app is closed.
  Future<Directory> folder() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/gallery_uploads').create(recursive: true);
  }
}
