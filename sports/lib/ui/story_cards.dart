import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/stories_api.dart';
import 'flow_widgets.dart';
import 'person_avatar.dart';
import 'theme.dart';

/// What one card of a year says: a large number between two lines of words,
/// boxes with more numbers, sentences, and a word of praise.
class YearWords {
  const YearWords({
    required this.heading,
    required this.icon,
    required this.lead,
    this.number = '',
    this.after = '',
    this.place = '',
    this.boxes = const [],
    this.note = '',
    this.facts = const [],
    this.praise = '',
  });

  final String heading;

  /// Large and faint behind the words: a drawing of the match by its file
  /// name, or an icon.
  final Object icon;
  final String lead;
  final String number;
  final String after;

  /// The name of a ground.
  final String place;
  final List<(String, String)> boxes;
  final String note;

  /// "Most matches with" and who.
  final List<(String, String)> facts;
  final String praise;

  static String _count(int n, String one, [String? many]) =>
      n == 1 ? one : many ?? '${one}s';

  /// [who] is the first name, and not used for the person's own year.
  factory YearWords.of(YearCard card, {required bool me, required String who}) {
    final person = me ? 'You' : who;
    int n(String key) => card.number(key);
    String wins(String did) {
      final wins = card.group('wins');
      if (wins == null || wins.number('of') == 0) return '';
      final share = (100 * wins.number('won') / wins.number('of')).round();
      return '${me ? 'Your team' : 'The team'} won $share% of the matches in '
          'which ${me ? 'you' : who} $did.';
    }

    switch (card.type) {
      case 'batting':
        final runs = n('runs');
        return YearWords(
          heading: 'Batting',
          icon: 'toss_bat',
          lead: '$person made',
          number: '$runs',
          after: '${_count(runs, 'run')} in ${n('innings')} '
              '${_count(n('innings'), 'innings', 'innings')}',
          boxes: [
            ('${n('fours')}', '4s'),
            ('${n('sixes')}', '6s'),
            ('${n('thirties')}', '30s'),
            ('${n('fifties')}', '50s'),
            ('${n('hundreds')}', '100s'),
            ('${n('highest')}${card.flag('notOut') ? '*' : ''}', 'Highest'),
          ],
          note: wins('made 30 or more'),
          praise: n('hundreds') > 0
              ? 'Century maker!'
              : n('fifties') > 2
              ? 'Run machine!'
              : n('sixes') > 4 && n('sixes') >= n('fours')
              ? 'Six hitter!'
              : n('fifties') + n('thirties') > 0
              ? 'Steady batter!'
              : 'On the way up!',
        );
      case 'bowling':
        final wickets = n('wickets');
        final balls = n('balls');
        final best = card.group('best');
        final economy = card.decimal('economy');
        return YearWords(
          heading: 'Bowling',
          icon: 'out/bowled',
          lead: wickets > 0 ? '$person took' : '$person bowled',
          number: wickets > 0
              ? '$wickets'
              : '${balls ~/ 6}${balls % 6 > 0 ? '.${balls % 6}' : ''}',
          after: wickets > 0 ? _count(wickets, 'wicket') : 'overs',
          boxes: [
            ('${n('fives')}', '5 wickets'),
            ('${n('threes')}', '3 wickets'),
            ('${n('dots')}', 'Dots'),
            ('${n('hatTricks')}', 'Hat-tricks'),
            (
              best == null
                  ? '-'
                  : '${best.number('wickets')}/${best.number('runs')}',
              'Best',
            ),
            (economy == null ? '-' : economy.toStringAsFixed(2), 'Economy'),
          ],
          note: wins('took 3 wickets or more'),
          praise: n('hatTricks') > 0
              ? 'Hat-trick hero!'
              : n('fives') > 0
              ? 'Match winner!'
              : wickets >= 20
              ? 'Leader of the attack!'
              : n('threes') > 0
              ? 'Wicket taker!'
              : economy != null && economy <= 6 && balls >= 24
              ? 'Hard to hit!'
              : 'Every ball counts!',
        );
      case 'fielding':
        final all =
            n('catches') +
            n('caughtAndBowled') +
            n('runOuts') +
            n('stumpings');
        return YearWords(
          heading: 'Fielding',
          icon: 'out/caught',
          lead: me ? 'In the field you had a hand in' : 'In the field, $who had a hand in',
          number: '$all',
          after: _count(all, 'wicket'),
          boxes: [
            ('${n('catches')}', 'Catches'),
            ('${n('runOuts')}', 'Run outs'),
            ('${n('stumpings')}', 'Stumpings'),
            ('${n('caughtAndBowled')}', 'Caught & bowled'),
          ],
          praise: n('stumpings') > n('catches')
              ? 'Quick gloves!'
              : n('runOuts') > n('catches')
              ? 'Sharp arm!'
              : 'Safe hands!',
        );
      case 'ground':
        final matches = n('matches');
        return YearWords(
          heading: 'Ground',
          icon: Icons.stadium_rounded,
          lead: '$person played',
          number: '$matches',
          after: '${_count(matches, 'match', 'matches')} at',
          place: card.text('name'),
          note: me
              ? 'Is it your favourite ground?'
              : n('grounds') > 1
              ? 'The most at one of ${n('grounds')} grounds.'
              : '',
        );
      default:
        String name(String key) => card.group(key)?.text('name') ?? '';
        final beside = n('beside');
        final facing = n('facing');
        return YearWords(
          heading: me ? 'Your cricket' : 'People',
          icon: Icons.groups_rounded,
          lead: '$person played with',
          number: '$beside',
          after:
              '${_count(beside, 'player')} and against $facing',
          facts: [
            if (name('partner').isNotEmpty)
              ('Most matches with', name('partner')),
            if (name('runsAgainst').isNotEmpty)
              ('Most runs against', name('runsAgainst')),
            if (name('wicketsOf').isNotEmpty)
              ('Most wickets of', name('wicketsOf')),
          ],
        );
    }
  }
}

/// The colour of a page: the chosen colour of the app and red, in turns.
Color yearTint(int page) => page.isEven ? AppColors.neon : AppColors.liveRed;

/// [color], darkened only as far as white words on it need it.
Color _deep(Color color) {
  for (var dark = 0.1; dark < 0.9; dark += 0.05) {
    final back = Color.lerp(color, const Color(0xFF0C0F13), dark)!;
    if (1.05 / (back.computeLuminance() + 0.05) >= 5) return back;
  }
  return const Color(0xFF0C0F13);
}

/// A page of somebody's year: the cover ([page] 0) or one of its cards. It is
/// drawn at one size and fitted to the phone, so it looks the same on every
/// phone and in the picture that is shared.
class YearPage extends StatelessWidget {
  const YearPage({
    super.key,
    required this.person,
    required this.story,
    required this.page,
    this.picture,
  });

  final StoryPerson person;
  final Story story;
  final int page;

  /// Finds the card alone, to make a picture of it.
  final GlobalKey? picture;

  static const size = Size(320, 512);

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: FittedBox(
      child: SizedBox.fromSize(
        size: size,
        child: RepaintBoundary(
          key: picture,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: DefaultTextStyle(
              style: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 15,
                height: 1.3,
                color: Colors.white,
              ),
              textAlign: TextAlign.center,
              child: page == 0 ? _cover() : _card(),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _sign(Color color) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Image.asset('assets/branding/logo.png', height: 20),
      ),
      const SizedBox(width: 7),
      Text(
        'ActiScore',
        style: TextStyle(
          fontFamily: AppFonts.display,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    ],
  );

  Widget _cover() {
    final ink = AppColors.onNeon;
    return CustomPaint(
      painter: _Ribbons([
        AppColors.neon,
        Color.lerp(AppColors.neon, Colors.white, 0.45)!,
      ], ink.withValues(alpha: 0.07)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 46, 24, 18),
        child: Column(
          children: [
            Text(
              person.me ? 'MY YEAR IN CRICKET' : 'A YEAR IN CRICKET',
              style: TextStyle(
                fontSize: 13,
                letterSpacing: 2,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            Text(
              '${story.year}',
              style: TextStyle(
                fontFamily: AppFonts.display,
                fontSize: 96,
                height: 1.15,
                letterSpacing: -3,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(shape: BoxShape.circle, color: ink),
              child: PersonAvatar(
                name: person.name,
                url: person.avatarUrl,
                radius: 54,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              person.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppFonts.display,
                fontSize: 21,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Every run and every wicket of ${story.year}',
              style: TextStyle(fontSize: 13.5, color: ink),
            ),
            const Spacer(),
            _sign(ink),
          ],
        ),
      ),
    );
  }

  Widget _card() {
    final words = YearWords.of(
      story.cards[page - 1],
      me: person.me,
      who: person.firstName,
    );
    final tint = yearTint(page - 1);
    final top = _deep(tint);
    const soft = Color(0xD9FFFFFF);
    return CustomPaint(
      painter: _Ribbons([
        top,
        Color.lerp(top, const Color(0xFF0C0F13), 0.72)!,
      ], const Color(0x0DFFFFFF)),
      child: Stack(
        children: [
          Positioned(
            right: -34,
            bottom: 30,
            child: switch (words.icon) {
              final IconData icon => Icon(
                icon,
                size: 196,
                color: const Color(0x14FFFFFF),
              ),
              final drawing => FlowMatchIcon(
                '$drawing',
                size: 196,
                color: const Color(0x14FFFFFF),
              ),
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 30, 22, 18),
            child: Column(
              children: [
                Text(
                  '${story.year}  ·  ${words.heading}'.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 9),
                Container(width: 30, height: 3, color: tint),
                const SizedBox(height: 22),
                // A long name stays on the line.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(words.lead, style: const TextStyle(fontSize: 17)),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    words.number,
                    style: const TextStyle(
                      fontFamily: AppFonts.display,
                      fontSize: 74,
                      height: 1.12,
                      letterSpacing: -2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(words.after, style: const TextStyle(fontSize: 17)),
                if (words.place.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  Icon(Icons.location_on_rounded, size: 30, color: soft),
                  const SizedBox(height: 8),
                  Text(
                    words.place,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: AppFonts.display,
                      fontSize: 24,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (words.boxes.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _boxes(words.boxes),
                ],
                if (words.facts.isNotEmpty) const SizedBox(height: 12),
                for (final (label, name) in words.facts)
                  Padding(
                    padding: const EdgeInsets.only(top: 13),
                    child: Column(
                      children: [
                        Text(
                          label,
                          style: const TextStyle(fontSize: 13.5, color: soft),
                        ),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (words.note.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    words.note,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: soft),
                  ),
                ],
                const Spacer(),
                if (words.praise.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(40),
                    ),
                    child: Text(
                      words.praise,
                      style: TextStyle(
                        fontFamily: AppFonts.display,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: top,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                _sign(Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _boxes(List<(String, String)> boxes) {
    final across = boxes.length == 4 ? 2 : 3;
    return Column(
      children: [
        for (var row = 0; row < boxes.length; row += across)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 8),
            child: Row(
              children: [
                for (final (i, (value, label))
                    in boxes.sublist(row, row + across).indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x2E000000),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              value,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xD9FFFFFF),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// A colour that runs down the card, and two broad ribbons across it.
class _Ribbons extends CustomPainter {
  const _Ribbons(this.colors, this.ribbon);

  final List<Color> colors;
  final Color ribbon;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ).createShader(all),
    );
    canvas
      ..save()
      ..translate(size.width * 0.5, size.height * 0.62)
      ..rotate(-math.pi / 7);
    final paint = Paint()..color = ribbon;
    for (final (at, height) in const [(-70.0, 92.0), (58.0, 34.0)]) {
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(0, at),
          width: size.longestSide * 2,
          height: height,
        ),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Ribbons old) =>
      old.colors.first != colors.first || old.ribbon != ribbon;
}
