import 'dart:convert';

import 'package:actiscore/data/social_store.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('SocialStore uses the server when signed in and falls back to local when offline', () async {
    final calls = <http.Request>[];
    var fail = false;
    final client = MockClient((request) async {
      calls.add(request);
      if (fail) return http.Response('boom', 500);
      final path = request.url.path;
      http.Response reply(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );
      if (path.endsWith('/posts') && request.method == 'GET') {
        return reply({
          'items': [
            {
              'id': 'p1',
              'kind': 'looking',
              'author': 'Alice',
              'title': 'Need umpire',
              'body': 'Sunday 10am',
              'tag': 'umpire',
              'likes': 4,
              'commentCount': 2,
              'createdAt': 1800000000000,
            },
          ],
        });
      }
      if (path.endsWith('/posts') && request.method == 'POST') {
        return reply({
          'post': {
            'id': 'p2',
            'kind': 'community',
            'author': 'Alice',
            'title': 'Server post',
            'body': 'Body',
            'tag': null,
            'likes': 0,
            'commentCount': 0,
            'createdAt': 1800000001000,
          },
        }, 201);
      }
      if (path.endsWith('/like')) return reply({'liked': true, 'likes': 5});
      if (path.endsWith('/orders')) {
        return reply({
          'order': {'id': 'ord1', 'total': 899, 'demoCheckout': true},
          'note': 'Demo checkout only',
        }, 201);
      }
      return reply({'error': {'code': 'NOT_FOUND', 'message': 'missing', 'requestId': 'r', 'details': null}}, 404);
    });

    final store = SocialStore(
      api: V1Api(client: client, baseUrl: 'https://api.example.test'),
      forceRemote: true,
      tokenOverride: 'tok_1',
    );

    final posts = await store.posts(kind: 'looking');
    expect(posts.single.id, 'p1');
    expect(posts.single.kind, PostKind.looking);
    expect(posts.single.likes, 4);
    expect(posts.single.commentCount, 2);

    await store.add(const SocialPost(id: 'local', kind: PostKind.community, author: 'A', title: 'T', body: 'B'));
    expect(calls.last.method, 'POST');
    expect(jsonDecode(calls.last.body)['title'], 'T');
    final created = await store.createOnServer(
      const SocialPost(id: 'x', kind: PostKind.community, author: 'A', title: 'Server post', body: 'Body'),
    );
    expect(created?.id, 'p2');

    await store.like('p1');
    expect(calls.last.url.path, endsWith('/posts/p1/like'));

    final order = await store.checkoutDemo({'bat1': 1});
    expect(order?['total'], 899);
    expect(order?['demoCheckout'], true);

    // Offline: cached server posts are returned instead of throwing.
    fail = true;
    final cached = await store.posts();
    expect(cached.single.id, 'p1');
    // A post that did not get through is not lost silently.
    await expectLater(
      store.add(const SocialPost(id: 'l2', kind: PostKind.community, author: 'A', title: 'T', body: 'B')),
      throwsA(anything),
    );
    // Offline like falls back to local storage without throwing.
    await store.like('p1');
  });

  test('flutter test mode keeps local seed posts without network calls', () async {
    final client = MockClient((request) async => http.Response('{}', 500));
    final store = SocialStore(
      api: V1Api(client: client, baseUrl: 'https://api.example.test'),
    );
    final posts = await store.posts();
    expect(posts.length, 4);
    expect(posts.first.id, startsWith('seed'));
    await store.like(posts.first.id);
    final after = await store.posts();
    expect(after.first.likes, posts.first.likes + 1);
  });
}
