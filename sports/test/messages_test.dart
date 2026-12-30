import 'dart:convert';

import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/state/chat_outbox.dart';
import 'package:actiscore/state/unread.dart';
import 'package:actiscore/ui/chat_screen.dart';
import 'package:actiscore/ui/message_organiser.dart';
import 'package:actiscore/ui/messages_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_server.dart';

const _api = '/api/v1';
const _chat = '$_api/conversations/c1';

/// A small copy of the server's side of one chat.
class _ChatServer extends FakeServer {
  _ChatServer({
    this.status = 'accepted',
    this.role = 'requester',
    List<(String, bool)> messages = const [],
  }) : super({}) {
    for (final (text, fromMe) in messages) {
      add(text, fromMe: fromMe);
    }
    routes.addAll({
      '/api/health': {'ok': true},
      '/api/state': <String, Object?>{},
      '$_api/me/unread': {'messages': 0, 'requests': 0, 'notifications': 0},
      '$_api/conversations': (http.Request request) => {
        'items': [if (status != 'none') conversation],
      },
      _chat: (http.Request request) {
        final after = int.tryParse(request.url.queryParameters['after'] ?? '');
        return {
          'conversation': conversation,
          'messages': [
            for (final m in saved)
              if (after == null || (m['seq']! as int) > after) m,
          ],
          'hasOlder': false,
        };
      },
      'POST $_chat/messages': (http.Request request) {
        final body = jsonDecode(request.body) as Map;
        final known = saved
            .where((m) => m['clientId'] == body['clientId'])
            .firstOrNull;
        final message =
            known ??
            add(body['text'], fromMe: true, clientId: body['clientId']);
        if (loseAnswer) {
          loseAnswer = false;
          throw http.ClientException('answer lost');
        }
        return refusal ?? {'message': message};
      },
      'POST $_chat/read': {'ok': true},
      'POST $_api/tournaments/cup1/messages': (http.Request request) {
        final body = jsonDecode(request.body) as Map;
        asked.add('${body['clientId']}');
        if (loseAnswer) {
          loseAnswer = false;
          throw http.ClientException('answer lost');
        }
        status = 'pending';
        if (saved.isEmpty) {
          add(body['text'], fromMe: true, clientId: body['clientId']);
        }
        return {'conversation': conversation};
      },
      for (final (path, change) in <(String, void Function(http.Request))>[
        ('POST $_chat/accept', (_) => status = 'accepted'),
        ('POST $_chat/reject', (_) => status = 'rejected'),
        ('POST $_chat/block', (_) => blocked = true),
        ('DELETE $_chat/block', (_) => blocked = false),
        (
          'POST $_chat/report',
          (r) => blocked = (jsonDecode(r.body) as Map)['block'] == true,
        ),
        (
          'PUT $_chat/whatsapp',
          (r) => shared = (jsonDecode(r.body) as Map)['share'] == true,
        ),
      ])
        path: (http.Request request) {
          change(request);
          return {'conversation': conversation};
        },
    });
  }

  String status;
  final String role;
  bool blocked = false;
  bool shared = false;

  /// The next message arrives, but the phone never hears about it.
  bool loseAnswer = false;
  http.Response? refusal;
  String? otherNumber;
  final List<Map<String, Object?>> saved = [];
  final List<String> asked = [];

  Map<String, Object?> add(Object? text, {bool fromMe = false, Object? clientId}) {
    final message = {
      'id': 'msg${saved.length + 1}',
      'seq': saved.length + 1,
      'clientId': clientId ?? 'client-${saved.length + 1}',
      'kind': 'text',
      'text': text,
      'fromMe': fromMe,
      'createdAt': DateTime(2026, 12, 30, 10, saved.length).millisecondsSinceEpoch,
    };
    saved.add(message);
    return message;
  }

  Map<String, Object?> get conversation => {
    'id': 'c1',
    'status': status,
    'role': role,
    'tournament': {'id': 'cup1', 'name': 'Monsoon Cup'},
    'other': {'id': 'u2', 'name': 'Ravi Kumar', 'avatarUrl': ''},
    'blockedByMe': blocked,
    'canSend': status == 'accepted' && !blocked,
    'unread': 0,
    'lastSeq': saved.length,
    'lastMessage': saved.lastOrNull?['text'] ?? '',
    'lastFromMe': saved.lastOrNull?['fromMe'] ?? false,
    'lastMessageAt': 1798600000000,
    'askAgainAt': null,
    'whatsapp': {'sharedByMe': shared, 'otherNumber': otherNumber},
  };
}

Future<void> _show(WidgetTester tester, AppState state, Widget page) async {
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.build(), home: page),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.byTooltip('Send'));
  await _settle(tester);
}

void main() {
  setUp(() {
    ChatOutbox.instance.reset();
    unread.value = (messages: 0, requests: 0, notifications: 0);
    CricketRepository.account = () => 'u1';
  });
  tearDown(() {
    ChatOutbox.instance.reset();
    CricketRepository.account = () => '';
  });

  testWidgets('a chat shows new messages by itself while it is on screen', (
    tester,
  ) async {
    final server = _ChatServer(messages: [('Hello', true), ('Hi there', false)]);
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(tester, state, const ChatScreen(conversationId: 'c1'));
      expect(find.text('Hi there'), findsOneWidget);
      expect(server.requests, contains('POST $_chat/read'));
      expect(server.bodies.last, {'seq': 2});

      server.add('Slot is open');
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);
      expect(find.text('Slot is open'), findsOneWidget);

      // In the background nothing is asked.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      final before = server.count(_chat);
      await tester.pump(const Duration(seconds: 30));
      expect(server.count(_chat), before);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);
      expect(server.count(_chat), before + 1);
    });
  });

  testWidgets('messages written without a connection arrive once, in order', (
    tester,
  ) async {
    final server = _ChatServer();
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(tester, state, const ChatScreen(conversationId: 'c1'));

      server.offline = true;
      await _type(tester, 'First');
      await _type(tester, 'Second');
      expect(find.text('Sending…'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
      expect(find.textContaining('No connection'), findsOneWidget);
      expect(server.saved, isEmpty);

      server.offline = false;
      // The first answer is lost on the way back.
      server.loseAnswer = true;
      await tester.pump(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 20));
      await _settle(tester);
      expect(server.saved.map((m) => m['text']), ['First', 'Second']);
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('Sending…'), findsNothing);
      expect(find.textContaining('No connection'), findsNothing);
    });
  });

  testWidgets('a waiting message survives closing the app, for its writer only', (
    tester,
  ) async {
    final server = _ChatServer();
    await server.run(() async {
      await startApp(signedIn: true);
      server.offline = true;
      await ChatOutbox.instance.send('c1', 'Still there?');
      final saved = (await SharedPreferences.getInstance()).getString(
        'chat_outbox',
      );
      expect(saved, contains('Still there?'));

      // The app starts again; somebody else is signed in at first.
      ChatOutbox.instance.reset();
      server.offline = false;
      CricketRepository.account = () => 'u9';
      await ChatOutbox.instance.wake();
      expect(server.saved, isEmpty);
      expect(ChatOutbox.instance.of('c1'), isEmpty);
      CricketRepository.account = () => 'u1';
      await ChatOutbox.instance.wake();
      expect(server.saved.single['text'], 'Still there?');
      expect(ChatOutbox.instance.of('c1'), isEmpty);
    });
  });

  testWidgets('a message of the other person is not skipped by an own one', (
    tester,
  ) async {
    final server = _ChatServer(messages: [('Hello', true)]);
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(tester, state, const ChatScreen(conversationId: 'c1'));
      // Their message is on the server, but not on this phone, when the own
      // one gets its number.
      server.add('Written at the same time');
      await _type(tester, 'My answer');
      expect(find.text('My answer'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);
      expect(find.text('Written at the same time'), findsOneWidget);
      expect(find.text('My answer'), findsOneWidget);
    });
  });

  testWidgets('what the server refuses is said, and can be deleted', (
    tester,
  ) async {
    final server = _ChatServer();
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(tester, state, const ChatScreen(conversationId: 'c1'));
      server.refusal = FakeServer.error(
        403,
        'FORBIDDEN',
        'You cannot send messages in this chat.',
      );
      await _type(tester, 'Hello?');
      expect(find.text('Not sent · Tap to fix'), findsOneWidget);
      await tester.tap(find.text('Hello?'));
      await _settle(tester);
      expect(find.text('You cannot send messages in this chat.'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await _settle(tester);
      expect(ChatOutbox.instance.of('c1'), isEmpty);
    });
  });

  testWidgets('the organiser answers a request before anybody can chat', (
    tester,
  ) async {
    final server = _ChatServer(
      status: 'pending',
      role: 'organiser',
      messages: [('Is a slot open?', false)],
    );
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(tester, state, const ChatScreen(conversationId: 'c1'));
      expect(find.text('Is a slot open?'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      // Looking at it is not answering it.
      expect(server.requests, isNot(contains('POST $_chat/read')));
      await tester.tap(find.text('Accept'));
      await _settle(tester);
      expect(server.status, 'accepted');
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('reject, block and report', (tester) async {
    final server = _ChatServer(
      status: 'pending',
      role: 'organiser',
      messages: [('Buy followers', false)],
    );
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(tester, state, const ChatScreen(conversationId: 'c1'));
      await tester.tap(find.text('Reject'));
      await _settle(tester);
      expect(find.text('You turned this request down.'), findsOneWidget);

      await tester.tap(find.byTooltip('More'));
      await _settle(tester);
      await tester.tap(find.text('Report').last);
      await _settle(tester);
      await tester.tap(find.text('Rude or abusive messages'));
      await _settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Report'));
      await _settle(tester);
      expect(
        server.bodies,
        contains(equals({'reason': 'Rude or abusive messages', 'block': true})),
      );
      expect(find.text('You have blocked Ravi Kumar.'), findsOneWidget);
      // The thank-you line at the bottom goes away first.
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
      await tester.tap(find.text('Unblock'));
      await _settle(tester);
      expect(server.blocked, isFalse);
    });
  });

  testWidgets('a number is shared only after it was agreed to', (tester) async {
    final server = _ChatServer(messages: [('Hello', true)]);
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(tester, state, const ChatScreen(conversationId: 'c1'));
      Future<void> choose(String item) async {
        await tester.tap(find.byTooltip('More'));
        await _settle(tester);
        await tester.tap(find.text(item));
        await _settle(tester);
      }

      await choose('Share my WhatsApp number');
      expect(find.text('Share your WhatsApp number?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(server.requests, isNot(contains('PUT $_chat/whatsapp')));

      await choose('Share my WhatsApp number');
      await tester.tap(find.text('Share my number'));
      await _settle(tester);
      expect(server.shared, isTrue);
      await choose('Hide my WhatsApp number');
      expect(server.shared, isFalse);

      // The other person's number appears once they share it.
      expect(find.byTooltip('Open WhatsApp'), findsNothing);
      server.otherNumber = '+919800000001';
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);
      expect(find.byTooltip('Open WhatsApp'), findsOneWidget);
    });
  });

  testWidgets('trying a request again after a lost answer is one request', (
    tester,
  ) async {
    final server = _ChatServer(status: 'none');
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await _show(
        tester,
        state,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => messageOrganiser(
                context,
                tournamentId: 'cup1',
                tournamentName: 'Monsoon Cup',
              ),
              child: const Text('Message'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Message'));
      await _settle(tester);
      await tester.tap(find.text('Send request'));
      await _settle(tester);
      expect(find.text('Write your question first.'), findsOneWidget);
      await tester.tap(find.text('Is a team slot still open?'));
      server.loseAnswer = true;
      await tester.tap(find.text('Send request'));
      await _settle(tester);
      expect(find.textContaining('No connection'), findsOneWidget);
      await tester.tap(find.text('Send request'));
      await _settle(tester);
      await _settle(tester);
      expect(server.asked, hasLength(2));
      expect(server.asked.toSet(), hasLength(1));
      expect(find.textContaining('Your message is with the organiser'), findsOneWidget);

      // Next time the button opens the same chat.
      await tester.pageBack();
      await _settle(tester);
      await _settle(tester);
      await tester.tap(find.text('Message'));
      await _settle(tester);
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(server.asked, hasLength(2));
    });
  });

  testWidgets('the lists show counts and open a chat', (tester) async {
    final server = _ChatServer(
      status: 'pending',
      role: 'organiser',
      messages: [('Is a slot open?', false)],
    );
    server.routes['$_api/me/unread'] = {
      'messages': 0,
      'requests': 1,
      'notifications': 3,
    };
    await server.run(() async {
      final state = await startApp(signedIn: true);
      await refreshUnread();
      await _show(tester, state, const MessagesScreen(startWithRequests: true));
      expect(find.text('Requests (1)'), findsOneWidget);
      expect(find.text('Is a slot open?'), findsOneWidget);
      await tester.tap(find.text('Ravi Kumar'));
      await _settle(tester);
      await _settle(tester);
      expect(find.text('Accept'), findsOneWidget);
    });
  });
}
