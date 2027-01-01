import 'package:flutter/material.dart';

import '../data/stories_api.dart';
import '../state/app_state.dart';
import 'add_story.dart';
import 'discover_screen.dart';
import 'person_avatar.dart';
import 'story_screen.dart';
import 'theme.dart';

/// The round photos on top of Home: the signed-in person with a plus, and the
/// people they follow who have a story. A ring in the chosen colour means
/// there is something new. Not shown to guests.
class StoriesRow extends StatefulWidget {
  const StoriesRow({super.key, this.api = const StoriesApi()});

  final StoriesApi api;

  @override
  State<StoriesRow> createState() => StoriesRowState();
}

class StoriesRowState extends State<StoriesRow> {
  List<StoryPerson> _people = const [];

  /// The server has answered, so an empty row is really empty.
  bool _known = false;
  bool _asked = false;
  final Map<String, GlobalKey> _circles = {};

  /// Looked at on this phone; the server may hear of it a moment later.
  final Set<String> _seen = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    refresh();
  }

  /// Without an answer the row stays as it is: it is not worth an error.
  Future<void> refresh() async {
    if (!AppScope.of(context).isLoggedIn) return;
    try {
      final found = await widget.api.list();
      if (!mounted) return;
      for (final person in found.people) {
        for (final story in person.stories) {
          if (_seen.contains(story.id)) story.seen = true;
        }
      }
      setState(() {
        _people = found.people;
        _known = true;
      });
    } catch (_) {}
  }

  StoryPerson? get _mine {
    for (final person in _people) {
      if (person.me) return person;
    }
    return null;
  }

  Rect? _circleOf(String id) {
    final box = _circles[id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _open(StoryPerson person) async {
    // One's own story ends with itself; the others follow each other.
    final people = person.me
        ? [person]
        : [
            for (final other in _people)
              if (!other.me) other,
          ];
    await openStories(
      context,
      people: people,
      start: people.indexOf(person),
      circleOf: _circleOf,
      api: widget.api,
    );
    if (!mounted) return;
    setState(
      () => _seen.addAll([
        for (final person in people)
          for (final story in person.stories)
            if (story.seen) story.id,
      ]),
    );
  }

  /// Home loads again when the person is back on it, and this row with it.
  Future<void> _add() => addToStory(context, api: widget.api);

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.isLoggedIn) return const SizedBox();
    final mine = _mine;
    final others = [
      for (final person in _people)
        if (!person.me) person,
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppLayout.pageMargin - 4,
        0,
        AppLayout.pageMargin,
        18,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Circle(
            key: const Key('story-me'),
            circle: _circles.putIfAbsent(mine?.id ?? 'me', GlobalKey.new),
            name: 'You',
            personName: state.userName,
            url: state.avatarUrl,
            ring: mine != null,
            seen: true,
            hint: mine == null ? 'Add to your story' : 'Your story',
            onTap: mine == null ? _add : () => _open(mine),
            onAdd: _add,
          ),
          for (final person in others)
            _Circle(
              key: Key('story-${person.id}'),
              circle: _circles.putIfAbsent(person.id, GlobalKey.new),
              name: person.name,
              personName: person.name,
              url: person.avatarUrl,
              ring: true,
              seen: person.allSeen,
              hint: person.allSeen
                  ? 'Story of ${person.name}'
                  : 'New story of ${person.name}',
              onTap: () => _open(person),
            ),
          if (_known && others.isEmpty) _invite(context),
        ],
      ),
    );
  }

  /// Nobody they follow has a story.
  Widget _invite(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 10, top: 9),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: (MediaQuery.sizeOf(context).width - 130).clamp(150, 330),
      ),
      child: Material(
        color: AppColors.iosCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          side: BorderSide(color: AppColors.iosHairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DiscoverScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Follow cricketers to see their stories here',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodySm.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Circle extends StatelessWidget {
  const _Circle({
    super.key,
    required this.circle,
    required this.name,
    required this.personName,
    required this.url,
    required this.ring,
    required this.seen,
    required this.hint,
    required this.onTap,
    this.onAdd,
  });

  /// Where the story opens from.
  final GlobalKey circle;
  final String name;
  final String personName;
  final String url;
  final bool ring;
  final bool seen;
  final String hint;
  final VoidCallback onTap;

  /// Draws a plus that can be tapped by itself.
  final VoidCallback? onAdd;

  static const _size = 66.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 78,
    child: Stack(
      alignment: Alignment.topCenter,
      children: [
        Semantics(
          button: true,
          label: hint,
          excludeSemantics: true,
          onTap: onTap,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: Column(
                children: [
                  Container(
                    key: circle,
                    width: _size,
                    height: _size,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: !ring
                          ? null
                          : Border.all(
                              color: seen && onAdd == null
                                  ? AppColors.grey4.withValues(alpha: 0.6)
                                  : AppColors.limeVolt,
                              width: seen && onAdd == null ? 1.5 : 2.5,
                            ),
                    ),
                    child: PersonAvatar(
                      name: personName,
                      url: url,
                      radius: ring ? 28 : 31,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: seen ? FontWeight.w500 : FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (onAdd != null)
          // A finger needs more room than the plus itself.
          Positioned(
            top: 40,
            right: 2,
            child: Semantics(
              button: true,
              label: 'Add to your story',
              excludeSemantics: true,
              onTap: onAdd,
              child: GestureDetector(
                key: const Key('story-add'),
                behavior: HitTestBehavior.opaque,
                onTap: onAdd,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(3, 3, 6, 8),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.neon,
                      border: Border.all(color: AppColors.iosBg, width: 2),
                    ),
                    child: Icon(
                      Icons.add_rounded,
                      size: 17,
                      color: AppColors.onNeon,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
