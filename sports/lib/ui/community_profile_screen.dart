import 'package:flutter/material.dart';

import '../data/community_api.dart';
import '../data/friendly_error.dart';
import '../data/message_api.dart';
import '../data/v1_api.dart';
import '../state/app_state.dart';
import 'chat_screen.dart';
import 'community_forms.dart';
import 'community_request.dart';
import 'contact_players_screen.dart' show openOutside;
import 'report_dialog.dart';
import 'theme.dart';
import 'widgets.dart';

/// True for somebody with an account; everybody else is told to log in.
bool mayWrite(BuildContext context, String what) {
  if (AppScope.of(context).isLoggedIn) return true;
  _say(context, 'Log in to $what.');
  return false;
}

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// "12 matches in ActiScore", or what they say about themselves.
String workLine(CommunityPerson person, CommunityRole role) {
  final matches = person.matches[role] ?? 0;
  if (matches > 0) {
    return '${_count(matches, 'match', 'matches')} in ActiScore';
  }
  final years = person.experienceYears ?? 0;
  return years > 0
      ? '${_count(years, 'year', 'years')} of experience (self-declared)'
      : 'New in ActiScore';
}

/// Opens [place] in Google Maps, or says that it did not work.
Future<void> openMap(
  BuildContext context,
  String place, {
  Future<bool> Function(Uri link) open = openOutside,
}) async {
  final opened = await open(
    Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': place}),
  ).catchError((_) => false);
  if (!opened && context.mounted) _say(context, 'The map could not open.');
}

/// An admin has checked this person.
class VerifiedTick extends StatelessWidget {
  const VerifiedTick({super.key});

  @override
  Widget build(BuildContext context) => const Tooltip(
    message: 'Verified',
    child: Icon(Icons.verified_rounded, size: 17, color: AppColors.teal),
  );
}

/// Opens the chat [id], or asks for the first message with [ask] and opens the
/// chat that starts.
Future<void> _openOrAsk(
  BuildContext context,
  String? id,
  Future<Conversation?> Function() ask,
) async {
  final chat = id == null ? await ask() : null;
  final open = id ?? chat?.id;
  if (open == null || !context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ChatScreen(conversationId: open, initial: chat),
    ),
  );
}

/// The Message button of a list: [find] tells the chat there already is.
Future<void> _message(
  BuildContext context,
  Future<String?> Function() find,
  Future<Conversation?> Function() ask,
) async {
  if (!mayWrite(context, 'send a message')) return;
  final String? id;
  try {
    id = await find();
  } catch (error) {
    if (context.mounted) {
      _say(context, friendlyError(error, 'Could not open the chat.'));
    }
    return;
  }
  if (context.mounted) await _openOrAsk(context, id, ask);
}

Future<void> messagePerson(
  BuildContext context,
  CommunityPerson person, {
  required CommunityRole role,
  required CommunityApi api,
}) => _message(
  context,
  () async => (await api.person(person.id)).chatId,
  () => askPersonFor(context, person, role: role, api: api),
);

Future<void> messagePlace(
  BuildContext context,
  CommunityPlace place, {
  required CommunityApi api,
}) => _message(
  context,
  () async => (await api.place(place.id)).chatId,
  () => askPlace(context, place, api: api),
);

Future<void> _report(BuildContext context, String userId, String name) async {
  if (!mayWrite(context, 'report')) return;
  final answer = await askReportReason(
    context,
    title: 'Report $name',
    reasons: const [
      'Not a real person or place',
      'Wrong information',
      'Asked for money and did not come',
      'Rude or abusive',
      'Something else',
    ],
  );
  if (answer == null || !context.mounted) return;
  try {
    await V1Api().reportContent(
      accessToken: AppScope.of(context).session?.token ?? '',
      entityType: 'user',
      entityId: userId,
      reason: 'Community, $name: ${answer.reason}',
    );
    if (context.mounted) _say(context, 'Thank you. We will look at it.');
  } catch (error) {
    if (context.mounted) {
      _say(context, friendlyError(error, 'Could not send the report.'));
    }
  }
}

/// A scorer, umpire, commentator or streamer.
class PersonListingScreen extends StatefulWidget {
  const PersonListingScreen({
    super.key,
    required this.person,
    this.role,
    this.api = const CommunityApi(),
  });

  /// What the list already knows, shown until the page is loaded.
  final CommunityPerson person;

  /// The list they were opened from.
  final CommunityRole? role;
  final CommunityApi api;

  @override
  State<PersonListingScreen> createState() => _PersonListingScreenState();
}

class _PersonListingScreenState extends State<PersonListingScreen> {
  late CommunityPerson _person = widget.person;
  String? _chatId;
  String? _gone;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (:person, :chatId) = await widget.api.person(_person.id);
      if (!mounted) return;
      setState(() {
        _person = person;
        _chatId = chatId;
        _gone = null;
      });
    } catch (error) {
      // Without a connection the page stays as it is.
      if (mounted && communityMissing(error)) {
        setState(() => _gone = friendlyError(error));
      }
    }
  }

  Future<void> _message() async {
    if (!mayWrite(context, 'send a request')) return;
    await _openOrAsk(
      context,
      _chatId,
      () => askPersonFor(context, _person, role: widget.role, api: widget.api),
    );
    if (mounted) await _load();
  }

  Future<void> _edit() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PersonForm(api: widget.api)),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final own = _person.id == AppScope.of(context).userId;
    return Scaffold(
      appBar: AppBar(
        title: Text((widget.role ?? _person.roles.firstOrNull)?.label ?? ''),
        actions: [
          if (!own)
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: () => _report(context, _person.id, _person.name),
                  child: const Text('Report'),
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: _gone != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  onPressed: own ? _edit : _message,
                  child: Text(
                    own
                        ? 'Edit your listing'
                        : _chatId == null
                        ? 'Send request'
                        : 'Open chat',
                  ),
                ),
              ),
            ),
      body: _gone != null
          ? EmptyState(
              icon: Icons.person_off_outlined,
              title: 'Not listed any more',
              body: _gone!,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _top(),
                const SizedBox(height: 16),
                _Section(
                  title: 'Experience',
                  children: [
                    for (final role in _person.roles)
                      _Line(
                        icon: Icons.sports_cricket_rounded,
                        text:
                            '${role.label}: ${switch (_person.matches[role]) {
                              final n? => _count(n, 'match', 'matches'),
                              null => 'no matches',
                            }} in ActiScore',
                      ),
                    if (_person.experienceYears case final years? when years > 0)
                      _Line(
                        icon: Icons.history_rounded,
                        text:
                            '${_count(years, 'year', 'years')} in all (self-declared)',
                      ),
                  ],
                ),
                if (_person.fee.isNotEmpty)
                  _Section(
                    title: 'Fee',
                    children: [
                      _Line(icon: Icons.payments_outlined, text: _person.fee),
                    ],
                  ),
                _Section(
                  title: 'Free on',
                  children: [
                    _Line(
                      icon: Icons.event_available_rounded,
                      text: _person.days.length == 7 || _person.days.isEmpty
                          ? (_person.days.isEmpty ? 'Ask for the day' : 'Every day')
                          : [
                              for (final day in _person.days) weekDays[day - 1],
                            ].join(', '),
                    ),
                    if (_person.times.isNotEmpty)
                      _Line(
                        icon: Icons.schedule_rounded,
                        text: [
                          for (final time in _person.times) time.label,
                        ].join(', '),
                      ),
                  ],
                ),
                if (_person.about.isNotEmpty)
                  _Section(title: 'About', children: [_Prose(_person.about)]),
              ],
            ),
    );
  }

  Widget _top() => Row(
    children: [
      PersonAvatar(name: _person.name, url: _person.avatarUrl, radius: 34),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    _person.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.headlineMd,
                  ),
                ),
                if (_person.verified) ...[
                  const SizedBox(width: 6),
                  const VerifiedTick(),
                ],
              ],
            ),
            if (_person.city.isNotEmpty)
              Text(
                _person.city,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textMuted,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final role in _person.roles)
                  Pill(text: role.label, color: AppColors.teal),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

/// An academy, or a place for box cricket and nets.
class PlaceListingScreen extends StatefulWidget {
  const PlaceListingScreen({
    super.key,
    required this.place,
    this.api = const CommunityApi(),
    this.openLink = openOutside,
  });

  final CommunityPlace place;
  final CommunityApi api;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<PlaceListingScreen> createState() => _PlaceListingScreenState();
}

class _PlaceListingScreenState extends State<PlaceListingScreen> {
  late CommunityPlace _place = widget.place;
  String? _chatId;
  String? _gone;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (:place, :chatId) = await widget.api.place(_place.id);
      if (!mounted) return;
      setState(() {
        _place = place;
        _chatId = chatId;
        _gone = null;
      });
    } catch (error) {
      if (mounted && communityMissing(error)) {
        setState(() => _gone = friendlyError(error));
      }
    }
  }

  Future<void> _message() async {
    if (!mayWrite(context, 'send a message')) return;
    await _openOrAsk(
      context,
      _chatId,
      () => askPlace(context, _place, api: widget.api),
    );
    if (mounted) await _load();
  }

  Future<void> _call() async {
    final opened = await widget
        .openLink(Uri(scheme: 'tel', path: _place.phone))
        .catchError((_) => false);
    if (!opened && mounted) _say(context, 'The phone app could not open.');
  }

  @override
  Widget build(BuildContext context) {
    final own = _place.ownerId == AppScope.of(context).userId;
    return Scaffold(
      appBar: AppBar(
        title: Text(_place.kind.label),
        actions: [
          if (!own)
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: () => _report(context, _place.ownerId, _place.name),
                  child: const Text('Report'),
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: _gone != null || own
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  onPressed: _message,
                  child: Text(_chatId == null ? 'Send a message' : 'Open chat'),
                ),
              ),
            ),
      body: _gone != null
          ? EmptyState(
              icon: Icons.location_off_outlined,
              title: 'Not listed any more',
              body: _gone!,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Text(_place.name, style: AppText.headlineLg),
                const SizedBox(height: 16),
                _Section(
                  title: 'Where',
                  children: [
                    _Line(
                      icon: Icons.place_outlined,
                      text: _place.where,
                      action: 'Open in Maps',
                      onTap: () => openMap(
                        context,
                        '${_place.name}, ${_place.where}',
                        open: widget.openLink,
                      ),
                    ),
                    if (_place.phone.isNotEmpty)
                      _Line(
                        icon: Icons.call_outlined,
                        text: _place.phone,
                        action: 'Call',
                        onTap: _call,
                      ),
                  ],
                ),
                if (_place.fee.isNotEmpty)
                  _Section(
                    title: 'Fee',
                    children: [
                      _Line(icon: Icons.payments_outlined, text: _place.fee),
                    ],
                  ),
                if (_place.about.isNotEmpty)
                  _Section(title: 'About', children: [_Prose(_place.about)]),
                if (_place.ownerName.isNotEmpty)
                  Text(
                    'Added by ${_place.ownerName}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
    decoration: BoxDecoration(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppText.titleMd),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );
}

class _Prose extends StatelessWidget {
  const _Prose(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: const TextStyle(fontSize: 14, height: 1.45)),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.text,
    this.action = '',
    this.onTap,
  });

  final IconData icon;
  final String text;

  /// What a tap does.
  final String action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: EdgeInsets.symmetric(vertical: onTap == null ? 5 : 9),
      child: Row(
        children: [
          Icon(icon, size: 19, color: AppColors.textMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 14, height: 1.3)),
          ),
          if (action.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text(
              action,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.teal,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
