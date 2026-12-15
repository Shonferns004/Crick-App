import 'dart:convert';

import 'package:actiscore/data/v1_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('V1Api community/store/watch client parses payloads and error envelopes', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      Map<String, dynamic> json(Object body, [int status = 200]) => {
        'status': status,
        'body': body,
      };
      http.Response reply(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );
      if (path.endsWith('/posts') && request.method == 'GET') {
        return reply({
          'items': [
            {'id': 'p1', 'kind': 'community', 'author': 'Alice', 'title': 'T', 'body': 'B', 'likes': 2, 'commentCount': 1, 'createdAt': 10},
          ],
        });
      }
      if (path.endsWith('/posts') && request.method == 'POST') {
        return reply({
          'post': {'id': 'p2', 'kind': 'looking', 'author': 'Alice', 'title': 'Need umpire', 'body': 'Sunday', 'tag': 'umpire', 'likes': 0, 'commentCount': 0, 'createdAt': 20},
        }, 201);
      }
      if (path.endsWith('/posts/p1')) {
        return reply({
          'post': {'id': 'p1', 'kind': 'community', 'author': 'Alice', 'title': 'T', 'body': 'B', 'likes': 2, 'commentCount': 1, 'createdAt': 10},
          'comments': [
            {'id': 'c1', 'postId': 'p1', 'authorName': 'Bob', 'body': 'Nice', 'createdAt': 11},
          ],
        });
      }
      if (path.endsWith('/posts/p1/like')) {
        return reply({'liked': true, 'likes': 3});
      }
      if (path.endsWith('/posts/p1/comments') && request.method == 'POST') {
        return reply({'comment': {'id': 'c2', 'postId': 'p1', 'authorName': 'Me', 'body': 'Hi', 'createdAt': 12}}, 201);
      }
      if (path.endsWith('/reports')) {
        return reply({
          'error': {'code': 'ALREADY_REPORTED', 'message': 'You already reported this content', 'requestId': 'r1', 'details': null},
        }, 409);
      }
      if (path.endsWith('/products')) {
        return reply({'items': [
          {'id': 'pr1', 'name': 'Bat', 'category': 'Bats', 'price': 1000, 'icon': 'bat'},
        ]});
      }
      if (path.endsWith('/orders') && request.method == 'POST') {
        return reply({
          'order': {
            'id': 'ord1', 'total': 2000, 'status': 'placed', 'paymentMode': 'demo', 'demoCheckout': true, 'createdAt': 30,
            'items': [
              {'productId': 'pr1', 'name': 'Bat', 'unitPrice': 1000, 'quantity': 2, 'lineTotal': 2000},
            ],
          },
          'note': 'Demo checkout only — no payment was taken and no paid entitlement was granted.',
        }, 201);
      }
      if (path.endsWith('/me/orders')) {
        return reply({'items': [{'id': 'ord1', 'total': 2000, 'status': 'placed', 'items': []}]});
      }
      if (path.endsWith('/me/entitlements')) {
        return reply({'items': [{'key': 'pro_pass', 'source': 'admin', 'status': 'active', 'grantedAt': 40}]});
      }
      if (path.endsWith('/streams')) {
        return reply({'items': [{'id': 's1', 'title': 'Final', 'playbackUrl': 'https://cdn.example/live.m3u8', 'status': 'live', 'provider': 'hls', 'posterUrl': '', 'updatedAt': 50}]});
      }
      if (path.endsWith('/posts/p2') && request.method == 'DELETE') {
        return reply({'ok': true});
      }
      if (path.endsWith('/comments/c1') && request.method == 'DELETE') {
        return reply({'ok': true});
      }
      return reply({'error': {'code': 'NOT_FOUND', 'message': 'missing', 'requestId': 'r', 'details': null}}, 404);
    });
    final api = V1Api(client: client, baseUrl: 'https://api.example.test');

    final posts = await api.fetchPosts(kind: 'community');
    expect(posts.single['id'], 'p1');
    expect(requests.last.url.query, contains('kind=community'));

    final created = await api.createPost(accessToken: 'tok', kind: 'looking', title: 'Need umpire', body: 'Sunday', tag: 'umpire');
    expect(created['id'], 'p2');
    expect(requests.last.headers['authorization'], 'Bearer tok');
    expect(jsonDecode(requests.last.body)['tag'], 'umpire');

    final detail = await api.fetchPost('p1');
    expect((detail['comments'] as List).length, 1);

    final like = await api.togglePostLike(accessToken: 'tok', postId: 'p1');
    expect(like, {'liked': true, 'likes': 3});

    final comment = await api.addComment(accessToken: 'tok', postId: 'p1', body: 'Hi');
    expect(comment['id'], 'c2');

    await api.deletePost(accessToken: 'tok', postId: 'p2');
    await api.deleteComment(accessToken: 'tok', commentId: 'c1');

    await expectLater(
      () => api.reportContent(accessToken: 'tok', entityType: 'post', entityId: 'p1', reason: 'Spam'),
      throwsA(isA<V1ApiException>().having((e) => e.code, 'code', 'ALREADY_REPORTED').having((e) => e.status, 'status', 409)),
    );

    final products = await api.fetchProducts();
    expect(products.single['price'], 1000);

    final order = await api.createOrder(accessToken: 'tok', items: [
      {'productId': 'pr1', 'quantity': 2},
    ]);
    expect(order['total'], 2000);
    expect(order['demoCheckout'], true);
    expect(order['note'], contains('Demo checkout'));
    expect(jsonDecode(requests.last.body)['items'], [
      {'productId': 'pr1', 'quantity': 2},
    ]);

    final orders = await api.fetchMyOrders('tok');
    expect(orders.single['id'], 'ord1');
    final entitlements = await api.fetchMyEntitlements('tok');
    expect(entitlements.single['key'], 'pro_pass');
    final streams = await api.fetchLiveStreams();
    expect(streams.single['status'], 'live');
    expect(streams.single['playbackUrl'], 'https://cdn.example/live.m3u8');
  });
}
