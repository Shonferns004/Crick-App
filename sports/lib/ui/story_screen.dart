import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/stories_api.dart';
import '../state/app_state.dart';
import 'flow_glass.dart';
import 'person_avatar.dart';
import 'report_dialog.dart';
import 'share_sheet.dart';
import 'story_cards.dart';
import 'theme.dart';

/// How long a page stays when nobody touches it.
const storyPageTime = Duration(seconds: 6);

/// Opens the stories of [people] at [start]. The page grows out of the round
/// photo that [circleOf] finds for a person, and goes back into it.
Future<void> openStories(
  BuildContext context, {
  required List<StoryPerson> people,
  int start = 0,
  Rect? Function(String personId)? circleOf,
  StoriesApi api = const StoriesApi(),
}) {
  final shown = ValueNotifier(people[start].id);
  return Navigator.of(context, rootNavigator: true).push<void>(
    _StoryRoute(
      circle: () => circleOf?.call(shown.value),
      page: StoryScreen(people: people, start: start, shown: shown, api: api),
    ),
  );
}

/// Shows somebody their own [story] before it is shared. True when it was.
Future<bool> previewStory(
  BuildContext context, {
  required StoryPerson person,
  required Future<void> Function() onShare,
}) async =>
    await Navigator.of(context, rootNavigator: true).push<bool>(
      _StoryRoute(
        circle: () => null,
        page: StoryScreen(people: [person], onShare: onShare),
      ),
    ) ??
    false;

class _StoryRoute<T> extends PageRouteBuilder<T> {
  _StoryRoute({required Rect? Function() circle, required Widget page})
    : super(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 340),
        reverseTransitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (context, animation, _, child) {
          final size = MediaQuery.sizeOf(context);
          return AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, child) {
              final open = MediaQuery.disableAnimationsOf(context)
                  ? 1.0
                  : Curves.easeInOutCubic.transform(animation.value);
              final from =
                  circle() ??
                  Rect.fromCenter(
                    center: size.center(Offset.zero),
                    width: size.width * 0.7,
                    height: size.height * 0.7,
                  );
              final now = Rect.lerp(from, Offset.zero & size, open)!;
              return Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.6 * open),
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: now,
                    child: Opacity(
                      opacity: math.min(1, open * 4),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          (1 - open) * from.shortestSide / 2,
                        ),
                        child: FittedBox(
                          fit: BoxFit.cover,
                          child: SizedBox.fromSize(size: size, child: child),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
}

/// Stories one after the other, with a bar for every page on top. A tap on the
/// right goes on and on the left back, a finger that rests holds the page, and
/// a pull down closes it.
class StoryScreen extends StatefulWidget {
  const StoryScreen({
    super.key,
    required this.people,
    this.start = 0,
    this.shown,
    this.onShare,
    this.api = const StoriesApi(),
  });

  final List<StoryPerson> people;
  final int start;

  /// Is told whose story is open.
  final ValueNotifier<String>? shown;

  /// For somebody's own story that is not shared yet.
  final Future<void> Function()? onShare;
  final StoriesApi api;

  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _time = AnimationController(vsync: this, duration: storyPageTime)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _next(byItself: true);
    });
  late final _pages = PageController(initialPage: widget.start);
  final _picture = GlobalKey();
  final _answer = TextEditingController();
  final _field = FocusNode();

  late final List<StoryPerson> _people = [...widget.people];
  late int _person = widget.start;

  /// Person id to the page that is open, counted over all their stories.
  final Map<String, int> _at = {};

  /// Photos that have arrived, and those that did not.
  final Set<String> _loaded = {};
  final Set<String> _failed = {};

  /// Why the page is held: a finger, the keyboard, a question.
  final Set<String> _held = {};
  double _pull = 0;
  bool _busy = false;
  bool _closed = false;
  bool _started = false;

  bool get _preview => widget.onShare != null;
  StoryPerson get _who => _people[_person];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _field.addListener(
      () => _field.hasFocus ? _hold('keyboard') : _release('keyboard'),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _begin();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _time.dispose();
    _pages.dispose();
    _answer.dispose();
    _field.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      state == AppLifecycleState.resumed ? _release('away') : _hold('away');

  /* ---------------------------------------------------------- the pages */

  int _pageOf(StoryPerson person) => _at.putIfAbsent(person.id, () {
    // From the first story that was not seen yet.
    if (person.me || person.allSeen) return 0;
    var page = 0;
    for (final story in person.stories) {
      if (!story.seen) break;
      page += story.pages;
    }
    return page;
  });

  static int _count(StoryPerson person) =>
      person.stories.fold(0, (sum, story) => sum + story.pages);

  static (Story, int) _find(StoryPerson person, int page) {
    for (final story in person.stories) {
      if (page < story.pages) return (story, page);
      page -= story.pages;
    }
    return (person.stories.last, person.stories.last.pages - 1);
  }

  (Story, int) get _open => _find(_who, _pageOf(_who));

  NetworkImage _photo(Story story) => NetworkImage(story.pictureUrl);

  /// The time of the open page starts again, once there is something to see.
  void _begin() {
    final (story, _) = _open;
    _time
      ..stop()
      ..value = 0;
    if (!_preview && !_who.me && !story.seen) {
      story.seen = true;
      unawaited(widget.api.markSeen(story.id).catchError((_) {}));
    }
    if (story.isPhoto) _fetch(story);
    final next = _pageOf(_who) + 1;
    if (next < _count(_who)) {
      final (after, _) = _find(_who, next);
      if (after.isPhoto) _fetch(after);
    }
    _run();
  }

  void _fetch(Story story) {
    if (_loaded.contains(story.id)) return;
    _failed.remove(story.id);
    precacheImage(
      _photo(story),
      context,
      onError: (_, _) => _failed.add(story.id),
    ).then((_) {
      if (!mounted) return;
      if (!_failed.contains(story.id)) _loaded.add(story.id);
      setState(() {});
      _run();
    });
  }

  void _run() {
    // After the last story was deleted there is no open one.
    if (_closed) return _time.stop();
    final (story, _) = _open;
    final ready = !story.isPhoto || _loaded.contains(story.id);
    // With a screen reader the person goes on by themselves.
    final alone = !MediaQuery.accessibleNavigationOf(context);
    if (ready && alone && _held.isEmpty) {
      if (!_time.isAnimating && !_time.isCompleted) _time.forward();
    } else {
      _time.stop();
    }
  }

  void _hold(String why) {
    _held.add(why);
    _time.stop();
  }

  void _release(String why) {
    if (_held.remove(why) && mounted) _run();
  }

  /// Holds the page while [work] runs.
  Future<T> _during<T>(Future<T> Function() work) async {
    _hold('question');
    try {
      return await work();
    } finally {
      _release('question');
    }
  }

  void _next({bool byItself = false}) {
    final page = _pageOf(_who) + 1;
    if (page < _count(_who)) {
      setState(() => _at[_who.id] = page);
      _begin();
    } else if (_preview) {
      // The last card stays until the person has decided.
      if (!byItself) _time.value = 1;
    } else if (_person + 1 < _people.length) {
      _pages.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } else {
      _close();
    }
  }

  void _back() {
    final page = _pageOf(_who) - 1;
    if (page >= 0) {
      setState(() => _at[_who.id] = page);
      _begin();
    } else if (_person > 0) {
      _pages.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } else {
      _begin();
    }
  }

  void _close([bool? shared]) {
    if (_closed || !mounted) return;
    _closed = true;
    _time.stop();
    Navigator.of(context).pop(shared);
  }

  /* ----------------------------------------------------- what can be done */

  Future<void> _share() async {
    final (story, page) = _open;
    if (_busy) return;
    setState(() => _busy = true);
    final done = await _during(() async {
      if (story.isPhoto) {
        return sharePhotoFrom(
          story.pictureUrl,
          story.caption.isEmpty ? 'ActiScore' : '${story.caption} · ActiScore',
        );
      }
      try {
        final card =
            _picture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await card.toImage(pixelRatio: 3);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final whose = _who.me ? 'My' : '${_who.name}:';
        return data != null &&
            await shareWithPhone(
              '$whose ${story.year} in cricket · ActiScore',
              image: data.buffer.asUint8List(),
              imageName: 'cricket-${story.year}-$page.png',
            );
      } catch (_) {
        return false;
      }
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!done) flowWarn(context, 'It could not be shared. Please try again.');
  }

  Future<void> _like() async {
    final (story, _) = _open;
    final liked = !story.liked;
    HapticFeedback.lightImpact();
    setState(() => story.liked = liked);
    try {
      await widget.api.like(story.id, liked: liked);
    } catch (error) {
      if (!mounted) return;
      setState(() => story.liked = !liked);
      flowWarn(context, friendlyError(error, 'Your like was not saved.'));
    }
  }

  Future<void> _send() async {
    final text = _answer.text.trim();
    if (text.isEmpty || _busy) return;
    final (story, _) = _open;
    final name = _who.firstName;
    setState(() => _busy = true);
    try {
      final asked = await widget.api.answer(story.id, text);
      if (!mounted) return;
      _answer.clear();
      _field.unfocus();
      flowToast(
        context,
        asked
            ? 'Sent. You can chat when $name accepts your request.'
            : 'Sent to $name',
      );
    } catch (error) {
      if (!mounted) return;
      flowWarn(context, friendlyError(error, 'The message was not sent.'));
    }
    setState(() => _busy = false);
  }

  Future<void> _menu() => _during(() async {
    final person = _who;
    final (story, _) = _open;
    final choice = await showFlowMenu<String>(context, [
      (
        value: 'unfollow',
        icon: const Icon(Icons.person_remove_outlined),
        label: 'Unfollow',
      ),
      (
        value: 'report',
        icon: const Icon(Icons.flag_outlined),
        label: 'Report',
      ),
    ]);
    if (!mounted || choice == null) return;
    if (choice == 'report') {
      final said = await askReportReason(
        context,
        title: 'Report this story',
        reasons: const [
          'It is not about cricket',
          'Insulting or hateful',
          'Nudity or violence',
          'Somebody else’s photo',
        ],
      );
      if (said == null || !mounted) return;
      try {
        await widget.api.report(story.id, said.reason);
        if (mounted) flowToast(context, 'Thank you. We will look at it.');
      } catch (error) {
        if (!mounted) return;
        flowWarn(context, friendlyError(error, 'The report was not sent.'));
      }
      return;
    }
    final sure = await showFlowAnswers(
      context,
      title: '',
      text:
          'Unfollow **${person.name}**? You will not see their stories any more.',
      answers: const [('Cancel', false), ('Unfollow', true)],
    );
    if (sure != true || !mounted) return;
    final token = AppScope.of(context).session?.token ?? '';
    try {
      await DiscoveryApi().unfollow(token, person.id);
    } catch (error) {
      if (mounted) {
        flowWarn(context, friendlyError(error, 'This did not work.'));
      }
      return;
    }
    if (!mounted) return;
    flowToast(context, 'You do not follow ${person.name} any more.');
    _close();
  });

  Future<void> _delete() => _during(() async {
    final (story, _) = _open;
    final sure = await showFlowAnswers(
      context,
      title: '',
      text: 'Delete this from your story? Nobody can see it after that.',
      answers: const [('Cancel', false), ('Delete', true)],
    );
    if (sure != true || !mounted) return;
    try {
      await widget.api.delete(story.id);
    } catch (error) {
      if (mounted) {
        flowWarn(context, friendlyError(error, 'It could not be deleted.'));
      }
      return;
    }
    if (!mounted) return;
    flowToast(context, 'Deleted');
    _who.stories.remove(story);
    if (_who.stories.isEmpty) return _close();
    setState(() => _at[_who.id] = 0);
    _begin();
  });

  Future<void> _publish() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onShare!();
      _close(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      flowWarn(context, friendlyError(error, 'It could not be shared.'));
    }
  }

  /* ------------------------------------------------------------ the page */

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Transform.translate(
      offset: Offset(0, _pull),
      child: Transform.scale(
        scale: 1 - 0.14 * (_pull / height).clamp(0, 1),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_pull > 0 ? 26 : 0),
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: NotificationListener<ScrollNotification>(
              onNotification: (news) {
                if (news.depth != 0) return false;
                if (news is ScrollStartNotification) _hold('swipe');
                if (news is ScrollEndNotification) _release('swipe');
                return false;
              },
              child: PageView.builder(
                controller: _pages,
                itemCount: _people.length,
                onPageChanged: (index) {
                  _field.unfocus();
                  setState(() => _person = index);
                  widget.shown?.value = _who.id;
                  _begin();
                },
                itemBuilder: (_, index) => _view(index),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _view(int index) {
    final person = _people[index];
    final page = _pageOf(person);
    final (story, card) = _find(person, page);
    final here = index == _person;
    // Photos lie on black in every look.
    final dark = story.isPhoto || Appearance.palette.isDark;
    final ink = dark ? Colors.white : flowTextOnLight;
    final tint = story.isPhoto || card == 0
        ? AppColors.neon
        : yearTint(card - 1);
    final media = MediaQuery.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (story.isPhoto)
            _PhotoBackdrop(image: _photo(story))
          else
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(AppColors.iosBg, tint, dark ? 0.26 : 0.42)!,
                    AppColors.iosBg,
                  ],
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(
              top: media.padding.top + 8,
              bottom: media.padding.bottom + 10,
            ),
            child: Column(
              children: [
                _bars(person, page, here, ink),
                _top(person, story, ink),
                Expanded(
                  child: _touch(
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                      child: story.isPhoto
                          ? _photoPage(story)
                          : YearPage(
                              person: person,
                              story: story,
                              page: card,
                              picture: here ? _picture : null,
                            ),
                    ),
                  ),
                ),
                // The field comes up with the keyboard; the story stays.
                Transform.translate(
                  offset: Offset(
                    0,
                    here
                        ? -math.max<double>(
                            0,
                            media.viewInsets.bottom - media.padding.bottom,
                          )
                        : 0,
                  ),
                  child: _bottom(person, story, dark, ink),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bars(StoryPerson person, int page, bool here, Color ink) {
    final count = _count(person);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: AnimatedBuilder(
        animation: _time,
        builder: (_, _) => Row(
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) SizedBox(width: count > 14 ? 2 : 4),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 3,
                    child: LinearProgressIndicator(
                      value: i < page
                          ? 1
                          : i == page && here
                          ? _time.value
                          : 0,
                      color: ink,
                      backgroundColor: ink.withValues(alpha: 0.28),
                      semanticsLabel: i == page
                          ? 'Page ${i + 1} of $count'
                          : null,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _top(StoryPerson person, Story story, Color ink) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 12, 8),
    child: Row(
      children: [
        PersonAvatar(name: person.name, url: person.avatarUrl, radius: 19),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                person.me ? 'Your story' : person.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              Text(
                _preview
                    ? 'Only you can see this now'
                    : storyAge(story.createdAt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: ink.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
        ),
        if (!person.me) ...[
          _RoundButton(
            icon: Icons.more_horiz_rounded,
            label: 'More',
            ink: ink,
            onTap: _menu,
          ),
          const SizedBox(width: 8),
        ],
        _RoundButton(
          icon: Icons.close_rounded,
          label: 'Close',
          ink: ink,
          onTap: _close,
        ),
      ],
    ),
  );

  /// Everything a finger can do on the picture.
  Widget _touch(Widget child) => LayoutBuilder(
    builder: (_, box) => Semantics(
      button: true,
      onTapHint: 'see the next page',
      onTap: _next,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: (_) => _hold('finger'),
        onTapCancel: () => _release('finger'),
        onTapUp: (tap) {
          _release('finger');
          if (_field.hasFocus) return _field.unfocus();
          tap.localPosition.dx < box.maxWidth * 0.33 ? _back() : _next();
        },
        onLongPressStart: (_) => _hold('press'),
        onLongPressEnd: (_) => _release('press'),
        onLongPressCancel: () => _release('press'),
        onVerticalDragStart: (_) => _hold('pull'),
        onVerticalDragUpdate: (drag) =>
            setState(() => _pull = math.max(0, _pull + drag.delta.dy)),
        onVerticalDragCancel: () => _release('pull'),
        onVerticalDragEnd: (drag) {
          if (_pull > 110 || (drag.primaryVelocity ?? 0) > 700) {
            _close();
          } else {
            setState(() => _pull = 0);
            _release('pull');
          }
        },
        child: child,
      ),
    ),
  );

  Widget _photoPage(Story story) {
    const white = TextStyle(color: Colors.white, fontSize: 15, height: 1.35);
    if (_failed.contains(story.id)) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.image_not_supported_outlined,
              color: Colors.white,
              size: 40,
            ),
            const SizedBox(height: 10),
            const Text('The photo could not be loaded.', style: white),
            TextButton(
              onPressed: () {
                setState(() => _failed.remove(story.id));
                _fetch(story);
              },
              child: const Text(
                'Try again',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      );
    }
    if (!_loaded.contains(story.id)) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
      );
    }
    return Column(
      children: [
        Expanded(
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image(
                image: _photo(story),
                semanticLabel: 'Photo',
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
        if (story.caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              story.caption,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: white,
            ),
          ),
      ],
    );
  }

  Widget _bottom(StoryPerson person, Story story, bool dark, Color ink) {
    const edges = EdgeInsets.symmetric(horizontal: 14);
    if (_preview) {
      return Padding(
        padding: edges,
        child: Column(
          children: [
            Text(
              'The people who follow you see it for 24 hours.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: ink.withValues(alpha: 0.8)),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : _publish,
                    child: const Text('Share to my story'),
                  ),
                ),
                const SizedBox(width: 10),
                _RoundButton(
                  icon: Icons.ios_share_rounded,
                  label: 'Share this card',
                  ink: ink,
                  onTap: _busy ? null : _share,
                  size: 48,
                ),
              ],
            ),
          ],
        ),
      );
    }
    final share = _RoundButton(
      icon: Icons.ios_share_rounded,
      label: 'Share',
      ink: ink,
      onTap: _busy ? null : _share,
      size: 46,
    );
    if (person.me) {
      return Padding(
        padding: edges,
        child: Row(
          children: [
            Icon(Icons.visibility_outlined, size: 20, color: ink),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Seen by ${story.views} · '
                '${story.likes} ${story.likes == 1 ? 'like' : 'likes'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _RoundButton(
              icon: Icons.delete_outline_rounded,
              label: 'Delete',
              ink: ink,
              onTap: _delete,
              size: 46,
            ),
            const SizedBox(width: 9),
            share,
          ],
        ),
      );
    }
    return Padding(
      padding: edges,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: person == _who ? _answer : null,
              focusNode: person == _who ? _field : null,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => _send(),
              onTapOutside: (_) {},
              cursorColor: ink,
              maxLength: 300,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                  null,
              style: TextStyle(fontSize: 15, color: ink),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Send message',
                hintStyle: TextStyle(color: ink.withValues(alpha: 0.7)),
                filled: true,
                fillColor: dark
                    ? const Color(0xB3202428)
                    : const Color(0xD9FFFFFF),
                contentPadding: const EdgeInsets.fromLTRB(18, 13, 6, 13),
                border: _edge(ink, 0.3),
                enabledBorder: _edge(ink, 0.3),
                focusedBorder: _edge(ink, 0.7),
              ),
            ),
          ),
          const SizedBox(width: 9),
          ListenableBuilder(
            listenable: Listenable.merge([_field, _answer]),
            builder: (_, _) => Row(
              children: [
                if (_field.hasFocus || _answer.text.isNotEmpty)
                  _RoundButton(
                    icon: Icons.send_rounded,
                    label: 'Send',
                    ink: AppColors.onNeon,
                    fill: AppColors.neon,
                    onTap: _busy ? null : _send,
                    size: 46,
                  )
                else ...[
                  _RoundButton(
                    icon: story.liked
                        ? Icons.thumb_up_alt_rounded
                        : Icons.thumb_up_alt_outlined,
                    label: story.liked ? 'Liked' : 'Like',
                    ink: story.liked ? AppColors.onNeon : ink,
                    fill: story.liked ? AppColors.neon : null,
                    onTap: _like,
                    size: 46,
                  ),
                  // A photo is for the people it was shared with.
                  if (!story.isPhoto) ...[const SizedBox(width: 9), share],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static OutlineInputBorder _edge(Color ink, double strength) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(40),
        borderSide: BorderSide(color: ink.withValues(alpha: strength)),
      );
}

/// Dark words on the light pages of a story.
const flowTextOnLight = Color(0xFF15181C);

/// "Just now", "5 min", "3 h": a story is never older than a day.
String storyAge(DateTime at) {
  final minutes = DateTime.now().difference(at).inMinutes;
  if (minutes < 1) return 'Just now';
  return minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h';
}

/// The photo itself, large and out of focus, behind the photo.
class _PhotoBackdrop extends StatelessWidget {
  const _PhotoBackdrop({required this.image});

  final ImageProvider image;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF0B0D10),
    child: Opacity(
      opacity: 0.42,
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: 24,
          sigmaY: 24,
          tileMode: TileMode.clamp,
        ),
        child: Image(
          // Small is enough for something that is out of focus.
          image: ResizeImage(image, width: 90),
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const SizedBox(),
        ),
      ),
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.ink,
    required this.onTap,
    this.fill,
    this.size = 40,
  });

  final IconData icon;
  final String label;
  final Color ink;
  final Color? fill;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Material(
      color: fill ?? ink.withValues(alpha: 0.13),
      shape: CircleBorder(
        side: BorderSide(color: ink.withValues(alpha: fill == null ? 0.22 : 0)),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: size,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, show) => ScaleTransition(
              scale: CurvedAnimation(parent: show, curve: Curves.easeOutBack),
              child: child,
            ),
            child: Icon(
              icon,
              key: ValueKey(icon),
              size: size * 0.5,
              color: ink.withValues(alpha: onTap == null ? 0.5 : 1),
            ),
          ),
        ),
      ),
    ),
  );
}
