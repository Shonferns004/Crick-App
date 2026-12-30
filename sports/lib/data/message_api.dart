import 'package:uuid/uuid.dart';

import 'api_client.dart';

DateTime _time(Object? ms) =>
    DateTime.fromMillisecondsSinceEpoch((ms as num?)?.toInt() ?? 0);

enum ConversationStatus { pending, accepted, rejected }

/// A chat between somebody who wrote first and the person they wrote to: a
/// tournament's organiser, or somebody listed in the Community. As the
/// signed-in person sees it.
class Conversation {
  const Conversation({
    required this.id,
    this.status = ConversationStatus.pending,
    this.isOrganiser = false,
    this.tournamentId,
    this.tournamentName = '',
    this.about,
    this.otherId = '',
    this.otherName = '',
    this.otherAvatar = '',
    this.blockedByMe = false,
    this.canSend = false,
    this.unread = 0,
    this.lastSeq = 0,
    this.lastMessage = '',
    this.lastFromMe = false,
    required this.lastMessageAt,
    this.askAgainAt,
    this.numberShared = false,
    this.otherNumber,
  });

  factory Conversation.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> part(String key) => json[key] is Map
        ? Map<String, dynamic>.from(json[key] as Map)
        : const {};
    final other = part('other');
    final whatsapp = part('whatsapp');
    final name = other['name']?.toString().trim() ?? '';
    return Conversation(
      id: json['id']?.toString() ?? '',
      status:
          ConversationStatus.values.asNameMap()[json['status']] ??
          ConversationStatus.pending,
      isOrganiser: json['role'] == 'organiser',
      tournamentId: part('tournament')['id']?.toString(),
      tournamentName: part('tournament')['name']?.toString() ?? '',
      about: json['about']?.toString(),
      otherId: other['id']?.toString() ?? '',
      otherName: name.isEmpty ? 'Player' : name,
      otherAvatar: other['avatarUrl']?.toString() ?? '',
      blockedByMe: json['blockedByMe'] == true,
      canSend: json['canSend'] == true,
      unread: (json['unread'] as num?)?.toInt() ?? 0,
      lastSeq: (json['lastSeq'] as num?)?.toInt() ?? 0,
      lastMessage: json['lastMessage']?.toString() ?? '',
      lastFromMe: json['lastFromMe'] == true,
      lastMessageAt: _time(json['lastMessageAt']),
      askAgainAt: json['askAgainAt'] == null ? null : _time(json['askAgainAt']),
      numberShared: whatsapp['sharedByMe'] == true,
      otherNumber: whatsapp['otherNumber']?.toString(),
    );
  }

  final String id;
  final ConversationStatus status;

  /// The other person wrote first, so this one accepts or rejects.
  final bool isOrganiser;
  final String? tournamentId;

  /// What the chat is about: the tournament's name, or e.g. "Umpire request".
  final String tournamentName;

  /// `person` or `place:<id>` for a chat from the Community; null for one
  /// about a tournament.
  final String? about;
  final String otherId;
  final String otherName;
  final String otherAvatar;
  final bool blockedByMe;
  final bool canSend;
  final int unread;

  /// Number of the newest message.
  final int lastSeq;
  final String lastMessage;
  final bool lastFromMe;
  final DateTime lastMessageAt;

  /// After a "no": when the organiser can be asked again.
  final DateTime? askAgainAt;

  /// This person's WhatsApp number is visible to the other one.
  final bool numberShared;

  /// The other person's WhatsApp number, once they have shared it.
  final String? otherNumber;

  /// Waiting for this person's answer.
  bool get needsAnswer => isOrganiser && status == ConversationStatus.pending;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.seq,
    required this.clientId,
    required this.text,
    required this.fromMe,
    required this.createdAt,
    this.isNumber = false,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id']?.toString() ?? '',
    seq: (json['seq'] as num?)?.toInt() ?? 0,
    clientId: json['clientId']?.toString() ?? '',
    text: json['text']?.toString() ?? '',
    fromMe: json['fromMe'] == true,
    createdAt: _time(json['createdAt']),
    isNumber: json['kind'] == 'whatsapp',
  );

  final String id;
  final int seq;
  final String clientId;
  final String text;
  final bool fromMe;
  final DateTime createdAt;

  /// Not text: somebody shared their WhatsApp number.
  final bool isNumber;
}

typedef ConversationPage = ({List<Conversation> items, String? nextCursor});
typedef ChatPage = ({
  Conversation conversation,
  List<ChatMessage> messages,
  bool hasOlder,
});

/// The numbers on the badges.
typedef Unread = ({int messages, int requests, int notifications});

class MessageApi {
  const MessageApi();

  /// Sent along with a message, so that the server knows it when it is sent
  /// again after a lost answer.
  static String newClientId() => const Uuid().v4();

  static String _chat(String id) => '/conversations/${Uri.encodeComponent(id)}';

  static List<Map<String, dynamic>> _maps(Object? raw) => [
    if (raw is List)
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
  ];

  static Conversation _conversation(Map<String, dynamic> json) =>
      Conversation.fromJson(
        Map<String, dynamic>.from(json['conversation'] as Map),
      );

  Future<Unread> unread() async {
    final json = await ApiClient().v1('GET', '/me/unread');
    int count(String key) => (json[key] as num?)?.toInt() ?? 0;
    return (
      messages: count('messages'),
      requests: count('requests'),
      notifications: count('notifications'),
    );
  }

  /// [requests]: people waiting for this organiser's answer. Otherwise the
  /// chats, with this person's own requests among them.
  Future<ConversationPage> list({
    bool requests = false,
    String? tournamentId,
    String? cursor,
  }) async {
    final query = Uri(
      queryParameters: {
        'box': requests ? 'requests' : 'chats',
        'tournament': ?tournamentId,
        'cursor': ?cursor,
      },
    ).query;
    final json = await ApiClient().v1('GET', '/conversations?$query');
    return (
      items: _maps(json['items']).map(Conversation.fromJson).toList(),
      nextCursor: json['nextCursor']?.toString(),
    );
  }

  /// The first message to a tournament's organiser.
  Future<Conversation> ask(
    String tournamentId,
    String text,
    String clientId,
  ) async => _conversation(
    await ApiClient().v1(
      'POST',
      '/tournaments/${Uri.encodeComponent(tournamentId)}/messages',
      {'text': text, 'clientId': clientId},
    ),
  );

  /// The newest messages, those [after] a number, or older ones [before] it.
  Future<ChatPage> open(String id, {int? after, int? before}) async {
    final query = after != null
        ? '?after=$after'
        : before != null
        ? '?before=$before'
        : '';
    final json = await ApiClient().v1('GET', '${_chat(id)}$query');
    return (
      conversation: _conversation(json),
      messages: _maps(json['messages']).map(ChatMessage.fromJson).toList(),
      hasOlder: json['hasOlder'] == true,
    );
  }

  Future<ChatMessage> send(String id, String text, String clientId) async {
    final json = await ApiClient().v1('POST', '${_chat(id)}/messages', {
      'text': text,
      'clientId': clientId,
    });
    return ChatMessage.fromJson(
      Map<String, dynamic>.from(json['message'] as Map),
    );
  }

  Future<void> markRead(String id, int seq) =>
      ApiClient().v1('POST', '${_chat(id)}/read', {'seq': seq});

  Future<Conversation> answer(String id, {required bool accept}) async =>
      _conversation(
        await ApiClient().v1(
          'POST',
          '${_chat(id)}/${accept ? 'accept' : 'reject'}',
        ),
      );

  Future<Conversation> block(String id, {required bool blocked}) async =>
      _conversation(
        await ApiClient().v1(blocked ? 'POST' : 'DELETE', '${_chat(id)}/block'),
      );

  Future<Conversation> report(
    String id,
    String reason, {
    required bool block,
  }) async => _conversation(
    await ApiClient().v1('POST', '${_chat(id)}/report', {
      'reason': reason,
      'block': block,
    }),
  );

  /// Shows this person's own number to the other one, or hides it again.
  Future<Conversation> shareNumber(String id, {required bool share}) async =>
      _conversation(
        await ApiClient().v1('PUT', '${_chat(id)}/whatsapp', {'share': share}),
      );
}
