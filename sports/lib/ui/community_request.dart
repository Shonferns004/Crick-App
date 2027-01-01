import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/community_api.dart';
import '../data/friendly_error.dart';
import '../data/looking_api.dart';
import '../data/message_api.dart';
import '../data/player_api.dart';
import 'dispose_on_close.dart';
import 'theme.dart';

/// Asks [person] for a match. Answers the new chat, or null when nothing was
/// sent.
Future<Conversation?> askPersonFor(
  BuildContext context,
  CommunityPerson person, {
  CommunityRole? role,
  CommunityApi api = const CommunityApi(),
}) => _show(
  context,
  title: 'Request ${person.name}',
  roles: person.roles,
  role: role,
  suggestions: const [
    'Are you free that day?',
    'What do you charge per match?',
  ],
  send: (role, text, clientId) =>
      api.askPerson(person.id, role!, text, clientId),
);

/// Writes to whoever runs [place].
Future<Conversation?> askPlace(
  BuildContext context,
  CommunityPlace place, {
  CommunityApi api = const CommunityApi(),
}) => _show(
  context,
  title: 'Message ${place.name}',
  suggestions: place.kind == PlaceKind.academy
      ? const ['What are the timings?', 'What are the fees?']
      : const ['Is a slot free this weekend?', 'What is the price per hour?'],
  send: (_, text, clientId) => api.askPlace(place.id, text, clientId),
);

/// Writes to the player called [name]; [send] is given the text and its id.
Future<Conversation?> askPlayer(
  BuildContext context,
  String name,
  Future<Conversation> Function(String text, String clientId) send,
) => _show(
  context,
  title: 'Message $name',
  suggestions: const [
    'Do you want to play with our team?',
    'Can our teams play a match?',
  ],
  send: (_, text, clientId) => send(text, clientId),
);

/// What somebody who answers a "Looking for" post starts with.
String lookingHello(LookingPost post) => post.kind == LookingKind.teams
    ? 'Hey! I saw on ActiScore that you look for teams for your tournament.'
    : 'Hey! I saw your post on ActiScore: '
          '${post.kind.title.toLowerCase()}.';

/// Writes to the author of [post].
Future<Conversation?> askAuthor(
  BuildContext context,
  LookingPost post, {
  LookingApi api = const LookingApi(),
}) => _show(
  context,
  title: 'Message ${post.author}',
  start: lookingHello(post),
  suggestions: const [],
  send: (_, text, clientId) => api.message(post.id, text, clientId),
);

/// After a "no" and the waiting time: the same person or place once more.
Future<Conversation?> askInCommunityAgain(
  BuildContext context,
  Conversation chat, {
  CommunityApi api = const CommunityApi(),
}) async {
  const postKey = 'post:';
  if (chat.about!.startsWith(postKey)) {
    final found = await const LookingApi().post(
      chat.about!.substring(postKey.length),
    );
    return context.mounted ? askAuthor(context, found.post) : null;
  }
  const placeKey = 'place:';
  if (chat.about!.startsWith(placeKey)) {
    final found = await api.place(chat.about!.substring(placeKey.length));
    return context.mounted ? askPlace(context, found.place, api: api) : null;
  }
  if (chat.about == 'player' || chat.about == 'story') {
    return askPlayer(
      context,
      chat.otherName,
      (text, clientId) =>
          const PlayerApi().messageAccount(chat.otherId, text, clientId),
    );
  }
  final found = await api.person(chat.otherId);
  return context.mounted ? askPersonFor(context, found.person, api: api) : null;
}

typedef _Send =
    Future<Conversation> Function(
      CommunityRole? role,
      String text,
      String clientId,
    );

Future<Conversation?> _show(
  BuildContext context, {
  required String title,
  required List<String> suggestions,
  required _Send send,
  List<CommunityRole> roles = const [],
  CommunityRole? role,
  String start = '',
}) {
  final text = TextEditingController(text: start);
  final ground = TextEditingController();
  return showModalBottomSheet<Conversation>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => DisposeOnClose(
      notifiers: [text, ground],
      child: _RequestSheet(
        title: title,
        text: text,
        ground: ground,
        roles: roles,
        role: roles.contains(role) ? role : roles.firstOrNull,
        suggestions: suggestions,
        send: send,
      ),
    ),
  );
}

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({
    required this.title,
    required this.text,
    required this.ground,
    required this.roles,
    required this.role,
    required this.suggestions,
    required this.send,
  });

  final String title;
  final TextEditingController text;
  final TextEditingController ground;

  /// What the person can be asked for; empty for a place.
  final List<CommunityRole> roles;
  final CommunityRole? role;
  final List<String> suggestions;
  final _Send send;

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  /// One for the whole sheet: a second try after a lost answer is the same
  /// request, not another one.
  final String _clientId = MessageApi.newClientId();
  late CommunityRole? _role = widget.role;
  DateTime? _date;
  bool _sending = false;
  String? _error;

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _send() async {
    final note = widget.text.text.trim();
    final ground = widget.ground.text.trim();
    if (note.isEmpty && _date == null) {
      setState(
        () => _error = widget.roles.isEmpty
            ? 'Write your message first.'
            : 'Choose a date or write a message first.',
      );
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final chat = await widget.send(
        _role,
        [
          if (_date case final date?)
            'Date: ${DateFormat('EEE, d MMM y').format(date)}',
          if (ground.isNotEmpty) 'Ground: $ground',
          if (note.isNotEmpty) note,
        ].join('\n'),
        _clientId,
      );
      if (mounted) Navigator.pop(context, chat);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = friendlyError(error, 'Could not send. Please try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            if (widget.roles.length > 1) ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final role in widget.roles)
                    ChoiceChip(
                      backgroundColor: AppColors.iosCardElevated,
                      label: Text(role.label),
                      selected: _role == role,
                      onSelected: (_) => setState(() => _role = role),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (widget.roles.isNotEmpty) ...[
              OutlinedButton.icon(
                onPressed: _pickDate,
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.iosCardElevated,
                  alignment: Alignment.centerLeft,
                ),
                icon: const Icon(Icons.event_rounded, size: 20),
                label: Text(
                  _date == null
                      ? 'Match date'
                      : DateFormat('EEE, d MMM y').format(_date!),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: widget.ground,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Ground (optional)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: widget.text,
              minLines: 2,
              maxLines: 6,
              maxLength: 800,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: widget.roles.isEmpty
                    ? 'Your message'
                    : 'Message: overs, timing, fees…',
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final suggestion in widget.suggestions)
                  ActionChip(
                    backgroundColor: AppColors.iosCardElevated,
                    label: Text(
                      suggestion,
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => widget.text.text = suggestion,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'You can chat once they accept. They see your name, '
              'not your phone number.',
              style: TextStyle(fontSize: 12, height: 1.4, color: muted),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _sending ? null : _send,
              child: Text(_sending ? 'Sending…' : 'Send request'),
            ),
          ],
        ),
      ),
    );
  }
}
