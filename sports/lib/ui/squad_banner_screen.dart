import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../data/models.dart';
import '../data/picture_api.dart';
import '../data/player_api.dart';
import 'person_avatar.dart';
import 'share_sheet.dart';
import 'start_match_shared.dart';
import 'widgets.dart';

/// How a squad banner looks: a photo of ours below a colour, or plain colours.
class BannerLook {
  const BannerLook(
    this.name,
    this.colors, {
    this.photo,
    this.text = Colors.white,
    this.accent = const Color(0xFFFFC94D),
  });

  final String name;

  /// From the top to the bottom. See-through over a [photo].
  final List<Color> colors;

  /// Id of a ready-made banner on the server.
  final String? photo;
  final Color text;
  final Color accent;
}

const bannerLooks = [
  BannerLook('Floodlight Night', [
    Color(0xF20A1433),
    Color(0xB30B1E52),
  ], photo: 'floodlights'),
  BannerLook(
    'Tricolour',
    [
      Color(0xFFFF9F45),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFF3FA65A),
    ],
    text: Color(0xFF17233F),
    accent: Color(0xFF1B3C8C),
  ),
  BannerLook('Red Ball', [
    Color(0xF2520812),
    Color(0xBF8E1020),
  ], photo: 'red-ball'),
  BannerLook('Evening Stadium', [
    Color(0xF22A1050),
    Color(0xB3581E7A),
  ], photo: 'evening-stadium'),
  BannerLook('Sunset Ground', [
    Color(0xF2431703),
    Color(0xB3A64A0C),
  ], photo: 'sunset-ground'),
  BannerLook('Green Hills', [
    Color(0xF2072B19),
    Color(0xB30F6137),
  ], photo: 'mountain-ground'),
  BannerLook(
    'Classic White',
    [Color(0xFFFFFFFF), Color(0xFFE9EEF4)],
    text: Color(0xFF1B2430),
    accent: Color(0xFFC62031),
  ),
  BannerLook('Middle Stump', [
    Color(0xF2101214),
    Color(0xB3262B31),
  ], photo: 'stumps'),
  BannerLook('Match Day', [
    Color(0xF2062D3A),
    Color(0xB30B6B7C),
  ], photo: 'pitch'),
  BannerLook('Big Hitter', [
    Color(0xF2101B4A),
    Color(0xB32A47B8),
  ], photo: 'batter'),
];

/// "Select design": the squad in every look.
class SquadBannerScreen extends StatefulWidget {
  const SquadBannerScreen({
    super.key,
    required this.team,
    required this.players,
    this.api = const PictureApi(),
  });

  final Team team;
  final List<SquadPlayer> players;
  final PictureApi api;

  @override
  State<SquadBannerScreen> createState() => _SquadBannerScreenState();
}

class _SquadBannerScreenState extends State<SquadBannerScreen> {
  /// Banner id to web address; the colours alone are used until it is known.
  late final Future<Map<String, String>> _photos = widget.api
      .designs(PictureKind.banner)
      .then((found) => {for (final photo in found) photo.id: photo.url})
      .catchError((_) => <String, String>{});

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: AppBar(title: const Text('Select design')),
      body: FutureBuilder(
        future: _photos,
        builder: (context, answer) {
          if (answer.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final photos = answer.data ?? const <String, String>{};
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              childAspectRatio: 0.83,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: bannerLooks.length,
            itemBuilder: (context, i) {
              final look = bannerLooks[i];
              final banner = SquadBanner(
                look: look,
                photo: photos[look.photo],
                team: widget.team,
                players: widget.players,
              );
              return Semantics(
                button: true,
                label: look.name,
                excludeSemantics: true,
                child: Material(
                  color: flowSurface,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _BannerPreview(
                          name: look.name,
                          team: widget.team,
                          banner: banner,
                        ),
                      ),
                    ),
                    child: Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: FittedBox(child: banner),
                        ),
                        Expanded(
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                look.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

class _BannerPreview extends StatefulWidget {
  const _BannerPreview({
    required this.name,
    required this.team,
    required this.banner,
  });

  final String name;
  final Team team;
  final Widget banner;

  @override
  State<_BannerPreview> createState() => _BannerPreviewState();
}

class _BannerPreviewState extends State<_BannerPreview> {
  final _picture = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    var shared = false;
    try {
      final banner =
          _picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await banner.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      shared =
          data != null &&
          await shareWithPhone(
            '${widget.team.name} squad · ActiScore',
            image: data.buffer.asUint8List(),
            imageName: 'squad-banner.png',
          );
    } catch (_) {
      // Said below.
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!shared) {
      messenger.showSnackBar(
        const SnackBar(content: Text('The banner could not be shared.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => FlowTheme(
    child: Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 1,
                child: FittedBox(
                  child: RepaintBoundary(key: _picture, child: widget.banner),
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: FlowBottomCta(
        label: 'Share banner',
        loading: _busy,
        leading: const Icon(Icons.share_rounded, size: 18),
        onPressed: _share,
      ),
    ),
  );
}

/// The square picture itself, always drawn at the same size and then scaled.
class SquadBanner extends StatelessWidget {
  const SquadBanner({
    super.key,
    required this.look,
    required this.photo,
    required this.team,
    required this.players,
  });

  static const side = 360.0;
  static const _most = 24;

  final BannerLook look;
  final String? photo;
  final Team team;
  final List<SquadPlayer> players;

  @override
  Widget build(BuildContext context) {
    final colors = photo == null
        ? [for (final color in look.colors) color.withValues(alpha: 1)]
        : look.colors;
    final shown = players.take(_most).toList();
    final more = players.length - shown.length;
    return MediaQuery.withNoTextScaling(
      child: SizedBox.square(
        dimension: side,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photo != null)
              Image.network(
                photo!,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: look.colors.last.withValues(alpha: 1)),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: colors,
                  stops: colors.length == 4 ? const [0, 0.16, 0.86, 1] : null,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 9),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TeamBadge(team: team, size: 38),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          team.name.toUpperCase(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 19,
                            height: 1.1,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.4,
                            color: look.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    [
                      'OUR SQUAD',
                      if (team.city.isNotEmpty) team.city.toUpperCase(),
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: look.accent,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, space) => _squad(space, shown),
                    ),
                  ),
                  Text(
                    more > 0 ? '+ $more more  ·  ActiScore' : 'ActiScore',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: look.text.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _squad(BoxConstraints space, List<SquadPlayer> shown) {
    if (shown.isEmpty) return const SizedBox.shrink();
    final columns = switch (shown.length) {
      <= 3 => shown.length,
      <= 8 => 4,
      <= 15 => 5,
      _ => 6,
    };
    final rows = (shown.length / columns).ceil();
    final height = math.min(space.maxHeight / rows, 104.0);
    final width = math.min(space.maxWidth / columns, 110.0);
    final photo = math.min(height - 27, width * 0.8).clamp(12.0, 70.0);
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final player in shown)
            SizedBox(
              width: width,
              height: height,
              child: Column(
                children: [
                  _face(player, photo),
                  const SizedBox(height: 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(
                      player.captain ? '${player.name} (C)' : player.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: columns > 5 ? 7.5 : 8.5,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: look.text,
                      ),
                    ),
                  ),
                  Text(
                    player.role.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 6.5,
                      height: 1.2,
                      color: look.text.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _face(SquadPlayer player, double size) {
    final letter = ColoredBox(
      color: look.accent.withValues(alpha: 0.22),
      child: Center(
        child: Text(
          player.name.trim().isEmpty
              ? '?'
              : player.name.trim().characters.first.toUpperCase(),
          style: TextStyle(
            fontSize: size * 0.42,
            fontWeight: FontWeight.w800,
            color: look.text,
          ),
        ),
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: look.accent, width: 1.4),
      ),
      clipBehavior: Clip.antiAlias,
      child: PersonPicture(
        url: player.avatarUrl,
        cacheWidth: 220,
        fallback: letter,
      ),
    );
  }
}
