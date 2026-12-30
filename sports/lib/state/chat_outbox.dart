import 'dart:async';

import '../data/message_api.dart';
import '../data/repository.dart';
import 'retry_queue.dart';

/// A message that the server does not have yet.
class OutgoingMessage extends QueuedWork {
  OutgoingMessage({
    required super.account,
    required this.conversationId,
    required this.clientId,
    required this.text,
    super.error,
  });

  final String conversationId;

  /// The same each time it is sent, so that it never arrives twice.
  final String clientId;
  final String text;

  @override
  Map<String, Object?> toJson() => {
    'account': account,
    'conversation': conversationId,
    'clientId': clientId,
    'text': text,
    'error': ?error,
  };
}

/// Messages on their way, sent one after the other.
class ChatOutbox extends RetryQueue<OutgoingMessage> {
  ChatOutbox._() : super('chat_outbox');

  static final ChatOutbox instance = ChatOutbox._();

  final _sent = StreamController<(String, ChatMessage)>.broadcast(sync: true);

  /// The conversation and the message as the server saved it.
  Stream<(String, ChatMessage)> get sent => _sent.stream;

  List<OutgoingMessage> of(String conversationId) => [
    for (final item in mine)
      if (item.conversationId == conversationId) item,
  ];

  Future<void> send(String conversationId, String text) => put([
    OutgoingMessage(
      account: CricketRepository.account(),
      conversationId: conversationId,
      clientId: MessageApi.newClientId(),
      text: text,
    ),
  ]);

  @override
  OutgoingMessage read(Map<String, dynamic> json) => OutgoingMessage(
    account: json['account'] as String,
    conversationId: json['conversation'] as String,
    clientId: json['clientId'] as String,
    text: json['text'] as String,
    error: json['error'] as String?,
  );

  @override
  Future<void> deliver(OutgoingMessage item) async {
    final message = await const MessageApi().send(
      item.conversationId,
      item.text,
      item.clientId,
    );
    _sent.add((item.conversationId, message));
  }
}
