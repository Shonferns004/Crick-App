import 'dart:convert';
import 'dart:io';

import 'package:actiscore/data/photo_files.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/gallery_uploads.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/gallery.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers/fake_server.dart';

const _media = '/api/v1/tournaments/cup1/media';

/// Copies the file instead of making it smaller, which only a phone can do.
class _TestFiles extends PhotoFiles {
  _TestFiles(this.directory);

  final Directory directory;

  @override
  Future<(int, int)> shrink(String source, String target) async {
    await File(source).copy(target);
    return (1600, 900);
  }

  @override
  Future<void> thumbnail(String source, String target) =>
      File(source).copy(target);

  @override
  Future<Directory> folder() async => directory;
}

/// The server's gallery and the storage behind it.
class _GalleryServer extends FakeServer {
  _GalleryServer({this.canEdit = true, int photos = 0})
    : super({}) {
    for (var i = 1; i <= photos; i++) {
      _photos.add(_photo('p$i'));
    }
    routes.addAll({
      '/api/health': {'ok': true},
      '/api/state': <String, Object?>{},
      _media: (http.Request request) {
        final from = int.tryParse(request.url.queryParameters['cursor'] ?? '') ?? 0;
        final to = from + pageSize;
        return {
          'items': _photos.skip(from).take(pageSize).toList(),
          'nextCursor': to < _photos.length ? '$to' : null,
          'canEdit': canEdit,
        };
      },
      'POST $_media/uploads': (http.Request request) {
        final file = ((jsonDecode(request.body) as Map)['files'] as List).single;
        final clientId = file['clientId'] as String;
        asked.add(clientId);
        final id = _ids.putIfAbsent(clientId, () => 'new${_ids.length + 1}');
        return {
          'items': [
            {
              'id': id,
              'clientId': clientId,
              'uploadUrl': 'https://storage.test/put/$id',
              'thumbUploadUrl': 'https://storage.test/put/${id}_t',
            },
          ],
        };
      },
    });
    for (var i = 1; i <= 5; i++) {
      final id = 'new$i';
      for (final file in [id, '${id}_t']) {
        routes['PUT /put/$file'] = (http.Request request) {
          busy++;
          most = busy > most ? busy : most;
          stored[file] = request.bodyBytes.length;
          busy--;
          return http.Response('{}', 200);
        };
      }
      routes['POST $_media/$id/complete'] = (http.Request request) {
        if (stored[id] == null || stored['${id}_t'] == null) {
          return FakeServer.error(409, 'UPLOAD_MISSING', 'It has not arrived.');
        }
        if (refuse) return FakeServer.error(422, 'VALIDATION', 'Not a photo.');
        if (!_photos.any((p) => p['id'] == id)) _photos.insert(0, _photo(id));
        if (loseAnswer) {
          loseAnswer = false;
          throw http.ClientException('answer lost');
        }
        return {'photo': _photo(id)};
      };
    }
  }

  static Map<String, Object?> _photo(String id) => {
    'id': id,
    'url': 'https://storage.test/$id.jpg',
    'thumbUrl': 'https://storage.test/${id}_t.jpg',
    'width': 1600,
    'height': 900,
    'caption': '',
    'addedBy': 'Asha',
  };

  final bool canEdit;
  static const pageSize = 30;
  final List<Map<String, Object?>> _photos = [];
  final Map<String, String> _ids = {};
  final List<String> asked = [];
  final Map<String, int> stored = {};
  int busy = 0;
  int most = 0;
  bool loseAnswer = false;
  bool refuse = false;

  List<Object?> get ids => [for (final photo in _photos) photo['id']];
}

void main() {
  final uploads = GalleryUploads.instance;
  late Directory folder;

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('gallery_test');
    uploads
      ..reset()
      ..files = _TestFiles(folder);
    CricketRepository.account = () => 'u1';
  });
  tearDown(() {
    uploads.reset();
    CricketRepository.account = () => '';
    folder.deleteSync(recursive: true);
  });

  String chosen(String name) {
    final file = File('${folder.path}/$name')..writeAsStringSync('photo $name');
    return file.path;
  }

  List<String> left() => [
    for (final file in folder.listSync())
      if (file.path.endsWith('.jpg') && !file.path.contains('chosen'))
        file.path,
  ];

  test('photos go up in the background and leave nothing on the phone', () async {
    final server = _GalleryServer();
    await server.run(() async {
      await startApp(signedIn: true);
      final added = <String>[];
      final listening = uploads.uploaded.listen((e) => added.add(e.$2.id));
      await uploads.add('cup1', [for (var i = 0; i < 3; i++) chosen('chosen$i.jpg')]);
      expect(added.toSet(), {'new1', 'new2', 'new3'});
      expect(server.ids.toSet(), {'new1', 'new2', 'new3'});
      expect(uploads.of('cup1'), isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(left(), isEmpty);
      await listening.cancel();
    });
  });

  test('a lost connection and a closed app do not lose or double a photo', () async {
    final server = _GalleryServer();
    await server.run(() async {
      await startApp(signedIn: true);
      server.offline = true;
      await uploads.add('cup1', [chosen('chosen.jpg')]);
      expect(uploads.of('cup1').single.error, isNull);

      // Everything arrives this time, only the last answer does not.
      server
        ..offline = false
        ..loseAnswer = true;
      await uploads.wake();
      expect(uploads.of('cup1'), hasLength(1));

      // The app is closed and started again; the chosen photo is gone from the
      // phone by now.
      uploads.reset();
      File('${folder.path}/chosen.jpg').deleteSync();
      await uploads.wake();
      expect(uploads.of('cup1'), isEmpty);
      expect(server.asked.toSet(), hasLength(1));
      expect(server.ids, ['new1']);
    });
  });

  test('a file that is not a photo says so and does not hold up the rest', () async {
    final server = _GalleryServer();
    await server.run(() async {
      await startApp(signedIn: true);
      await uploads.add('cup1', ['${folder.path}/not_there.jpg', chosen('chosen.jpg')]);
      expect(server.ids, ['new1']);
      final broken = uploads.of('cup1').single;
      expect(broken.error, contains('could not be read'));
      await uploads.discard(broken);
      expect(uploads.of('cup1'), isEmpty);
    });
  });

  test('photos wait while somebody else is signed in', () async {
    final server = _GalleryServer();
    await server.run(() async {
      await startApp(signedIn: true);
      server.offline = true;
      await uploads.add('cup1', [chosen('chosen.jpg')]);
      server.offline = false;
      CricketRepository.account = () => 'u2';
      await uploads.wake();
      expect(server.asked, isEmpty);
      expect(uploads.of('cup1'), isEmpty);
    });
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> show(WidgetTester tester, AppState state, Widget page) async {
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.build(),
          home: page,
        ),
      ),
    );
    await settle(tester);
  }

  const section = Scaffold(
    body: SingleChildScrollView(
      child: GallerySection(tournamentId: 'cup1', tournamentName: 'Monsoon Cup'),
    ),
  );

  testWidgets('visitors see no empty gallery, the organiser can start one', (
    tester,
  ) async {
    for (final canEdit in [false, true]) {
      await _GalleryServer(canEdit: canEdit).run(() async {
        final state = await startApp(signedIn: true);
        await show(tester, state, section);
        expect(find.text('Photos'), canEdit ? findsOneWidget : findsNothing);
        expect(find.text('Add photos'), canEdit ? findsOneWidget : findsNothing);
      });
    }
  });

  testWidgets('the gallery loads more while scrolling', (tester) async {
    final server = _GalleryServer(photos: 75);
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await show(tester, state, section);
      expect(server.count(_media), 1);
      await tester.tap(find.text('See all'));
      await settle(tester);
      await settle(tester);
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await settle(tester);
      }
      expect(server.count(_media), 3);
    });
  });

  testWidgets('swipe, delete and report in the big view', (tester) async {
    final server = _GalleryServer(photos: 3);
    server.routes['DELETE $_media/p2'] = {'ok': true};
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await show(tester, state, section);
      await tester.tap(find.bySemanticsLabel('Photo').at(1));
      await settle(tester);
      await settle(tester);
      expect(find.text('2 of 3'), findsOneWidget);
      expect(find.text('Added by Asha'), findsOneWidget);
      // The organiser deletes; the next photo takes its place.
      await tester.tap(find.byTooltip('Delete photo'));
      await settle(tester);
      expect(server.requests, isNot(contains('DELETE $_media/p2')));
      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(server.requests, contains('DELETE $_media/p2'));
      expect(find.text('2 of 2'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(400, 0), 1500);
      await settle(tester);
      await settle(tester);
      expect(find.text('1 of 2'), findsOneWidget);
    });

    final visitor = _GalleryServer(photos: 1, canEdit: false);
    visitor.routes['POST $_media/p1/report'] = {'ok': true};
    await visitor.run(() async {
      final state = await startApp(signedIn: true);
      await show(tester, state, section);
      await tester.tap(find.bySemanticsLabel('Photo'));
      await settle(tester);
      await settle(tester);
      expect(find.byTooltip('Delete photo'), findsNothing);
      await tester.tap(find.byTooltip('Report photo'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Report'));
      await settle(tester);
      expect(visitor.bodies.last, {
        'reason': 'Shows me without my permission',
      });
    });
  });
}
