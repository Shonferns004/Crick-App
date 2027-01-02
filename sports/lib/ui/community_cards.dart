import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/community_api.dart';
import '../state/app_state.dart';
import 'community_profile_screen.dart';
import 'contact_players_screen.dart' show openOutside;
import 'organiser_profile_screen.dart';
import 'person_avatar.dart';
import 'theme.dart';
import 'widgets.dart';

/// The tiles of the Community page.
enum CommunityCategory {
  scorers('Scorers', Icons.scoreboard_outlined, role: CommunityRole.scorer),
  umpires('Umpires', Icons.sports_outlined, role: CommunityRole.umpire),
  commentators(
    'Commentators',
    Icons.mic_none_rounded,
    role: CommunityRole.commentator,
  ),
  streamers('Streamers', Icons.live_tv_rounded, role: CommunityRole.streamer),
  organisers('Organisers', Icons.emoji_events_outlined),
  academies('Academies', Icons.school_outlined, kind: PlaceKind.academy),
  grounds('Grounds', Icons.stadium_outlined),
  boxCricket(
    'Box Cricket & Nets',
    Icons.sports_cricket_outlined,
    kind: PlaceKind.boxCricket,
  ),
  clubs('Clubs', Icons.shield_outlined, kind: PlaceKind.club),
  associations(
    'Associations',
    Icons.account_balance_outlined,
    kind: PlaceKind.association,
  );

  const CommunityCategory(this.title, this.icon, {this.role, this.kind});

  final String title;
  final IconData icon;

  /// For the lists of people.
  final CommunityRole? role;

  /// For the lists people add their place to.
  final PlaceKind? kind;

  /// The orders this list can have; it opens with the first one.
  List<CommunitySort> get sorts => [
    if (kind == null) CommunitySort.most,
    if (this == organisers) CommunitySort.rating,
    CommunitySort.name,
    CommunitySort.nameDown,
  ];

  String sortLabel(CommunitySort sort) => switch (sort) {
    CommunitySort.most =>
      this == organisers ? 'Most tournaments' : 'Most matches',
    CommunitySort.rating => 'Ratings: high to low',
    CommunitySort.name => 'Name: A to Z',
    CommunitySort.nameDown => 'Name: Z to A',
  };
}

/// One person, place, ground or organiser in a list of the Community and in
/// the search. [item] is what [CommunityApi] answers for [category].
class CommunityCard extends StatefulWidget {
  const CommunityCard({
    super.key,
    required this.item,
    required this.category,
    this.place,
    this.api = const CommunityApi(),
    this.openLink = openOutside,
  });

  final Object item;
  final CommunityCategory category;

  /// Counts from 1, where the order is by matches.
  final int? place;
  final CommunityApi api;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<CommunityCard> createState() => _CommunityCardState();
}

class _CommunityCardState extends State<CommunityCard> {
  /// A chat is being looked up: one at a time, however often it is tapped.
  bool _opening = false;

  Future<void> _message(Future<void> Function() open) async {
    if (_opening) return;
    _opening = true;
    try {
      await open();
    } finally {
      _opening = false;
    }
  }

  void _open(Widget page) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final me = AppScope.of(context).userId;
    switch (widget.item) {
      case final CommunityPerson item:
        final role = widget.category.role!;
        final matches = item.matches[role] ?? 0;
        return _ListingCard(
          leading: PersonAvatar(
            name: item.name,
            url: item.avatarUrl,
            radius: 28,
          ),
          title: item.name,
          verified: item.verified,
          rank: matches > 0 ? widget.place : null,
          lines: [Text(item.city)],
          foot: matches > 0
              ? _Count('Matches ${role.did}', matches)
              : Text(workLine(item, role)),
          button: item.id == me ? null : 'Message',
          onButton: () => _message(
            () => messagePerson(context, item, role: role, api: widget.api),
          ),
          onTap: () => _open(
            PersonListingScreen(person: item, role: role, api: widget.api),
          ),
        );
      case final CommunityOrganiser item:
        return _ListingCard(
          leading: PersonAvatar(
            name: item.name,
            url: item.avatarUrl,
            radius: 28,
          ),
          title: item.name,
          lines: [
            if (item.city.isNotEmpty) Text(item.city),
            _Count('Tournaments organised', item.tournaments),
            if (item.reviewCount > 0)
              RatingLine(rating: item.rating, count: item.reviewCount),
          ],
          onTap: () => _open(OrganiserProfileScreen(userId: item.id)),
        );
      case final CommunityPlace item:
        return _ListingCard(
          photo: item.photoUrl,
          // A hall with nets looks the same everywhere: a small photo will do.
          wide: item.kind != PlaceKind.boxCricket,
          leading: _PlaceIcon(widget.category.icon),
          title: item.name,
          lines: [_Where(item.where)],
          button: item.ownerId == me ? null : 'Message',
          onButton: () =>
              _message(() => messagePlace(context, item, api: widget.api)),
          onTap: () => _open(PlaceListingScreen(place: item, api: widget.api)),
        );
      case final CommunityGround item:
        void map() => openMap(
          context,
          '${item.name}, ${item.city}',
          open: widget.openLink,
        );
        return _ListingCard(
          photo: item.photoUrl,
          leading: _PlaceIcon(widget.category.icon),
          title: item.name,
          rank: item.matches > 0 ? widget.place : null,
          lines: [
            _Where(
              [item.city, item.pitch].where((t) => t.isNotEmpty).join(' · '),
            ),
          ],
          foot: item.matches > 0
              ? _Count('Matches played', item.matches)
              : null,
          button: 'Open in Maps',
          buttonIcon: Icons.directions_outlined,
          onButton: map,
          onTap: map,
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

/// "Matches scored: 128".
class _Count extends StatelessWidget {
  const _Count(this.what, this.count);

  final String what;
  final int count;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: '$what: ',
      children: [
        TextSpan(
          text: NumberFormat.decimalPattern('en_IN').format(count),
          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.teal),
        ),
      ],
    ),
  );
}

/// A pin and the address.
class _Where extends StatelessWidget {
  const _Where(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1, right: 4),
        child: Icon(Icons.place_outlined, size: 15, color: AppColors.grey),
      ),
      Expanded(
        child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}

class _PlaceIcon extends StatelessWidget {
  const _PlaceIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 60,
    height: 60,
    decoration: BoxDecoration(
      color: AppColors.tealSoft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, size: 28, color: AppColors.teal),
  );
}

/// The small rounded button on a card: a message, the members, the way there.
class CardPill extends StatelessWidget {
  const CardPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      backgroundColor: AppColors.iosCardElevated,
      foregroundColor: AppColors.textPrimary,
      shape: StadiumBorder(side: BorderSide(color: AppColors.iosHairline)),
      textStyle: const TextStyle(
        fontFamily: AppFonts.body,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
    ),
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (icon != null) Icon(icon, size: 16),
        Flexible(child: Text(label)),
      ],
    ),
  );
}

class _ListingCard extends StatelessWidget {
  const _ListingCard({
    required this.leading,
    required this.title,
    required this.lines,
    required this.onTap,
    this.photo = '',
    this.wide = true,
    this.verified = false,
    this.rank,
    this.foot,
    this.button,
    this.buttonIcon = Icons.chat_outlined,
    this.onButton,
  });

  final Widget leading;

  /// A photo instead of [leading]: across the card, or beside the text.
  final String photo;
  final bool wide;
  final String title;
  final List<Widget> lines;
  final VoidCallback onTap;
  final bool verified;
  final int? rank;

  /// At the bottom, beside [button] when there is room.
  final Widget? foot;
  final String? button;
  final IconData buttonIcon;
  final VoidCallback? onButton;

  @override
  Widget build(BuildContext context) {
    final across = wide && photo.isNotEmpty;
    final Widget body = Padding(
      padding: const EdgeInsets.all(14),
      child: across
          ? _words()
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo.isEmpty)
                  leading
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox.square(
                      dimension: 88,
                      child: PlacePhoto(url: photo, width: 88),
                    ),
                  ),
                const SizedBox(width: 14),
                Expanded(child: _words()),
              ],
            ),
    );
    return Material(
      color: AppColors.iosCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.iosHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (across)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 7,
                    child: PlacePhoto(url: photo),
                  ),
                  body,
                ],
              )
            else
              body,
            if (rank case final rank?)
              Positioned(top: 0, right: 0, child: _Rank(rank)),
          ],
        ),
      ),
    );
  }

  Widget _words() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        // The corner with the rank stays free.
        padding: EdgeInsets.only(right: rank == null ? 0 : 40),
        child: Row(
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (verified) ...[const SizedBox(width: 5), const VerifiedTick()],
          ],
        ),
      ),
      for (final line in lines)
        Padding(padding: const EdgeInsets.only(top: 4), child: _small(line)),
      if (foot != null || button != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: OverflowBar(
            alignment: foot == null
                ? MainAxisAlignment.end
                : MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 10,
            overflowSpacing: 6,
            children: [
              if (foot case final foot?) _small(foot),
              if (button case final label?)
                CardPill(label: label, icon: buttonIcon, onPressed: onButton),
            ],
          ),
        ),
    ],
  );

  static Widget _small(Widget child) => DefaultTextStyle.merge(
    style: TextStyle(fontSize: 13, color: AppColors.textMuted),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    child: child,
  );
}

/// The place in the ranking, in the corner of the card.
class _Rank extends StatelessWidget {
  const _Rank(this.rank);

  final int rank;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 42, minHeight: 34),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: rank <= 3 ? AppColors.neon : AppColors.iosCardElevated,
      borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(20)),
    ),
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        '$rank',
        semanticsLabel: 'Number $rank',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: rank <= 3 ? AppColors.onNeon : AppColors.textPrimary,
        ),
      ),
    ),
  );
}

/// The photo of a ground, a club or an academy.
class PlacePhoto extends StatelessWidget {
  const PlacePhoto({super.key, required this.url, this.width});

  final String url;

  /// As wide as it is shown; null for the whole screen.
  final double? width;

  @override
  Widget build(BuildContext context) => Image.network(
    url,
    fit: BoxFit.cover,
    cacheWidth: width == null
        ? screenPixelWidth(context)
        : (width! * 2 * MediaQuery.devicePixelRatioOf(context)).round(),
    gaplessPlayback: true,
    frameBuilder: (_, child, frame, ready) => ready
        ? child
        : AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            child: child,
          ),
    errorBuilder: (_, _, _) => ColoredBox(
      color: AppColors.tealSoft,
      child: Icon(Icons.stadium_outlined, size: 32, color: AppColors.teal),
    ),
  );
}
