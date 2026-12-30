import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/api_client.dart';
import 'obs_shared.dart';
import 'theme.dart';
import 'video_link_screen.dart';
import 'widgets.dart';

/// One OBS link per match, like other scoring apps: the score bar, ticker and
/// FOUR / SIX / OUT animations follow the scorer on their own, so this screen
/// only hands out the link. Manual graphics stay in the admin overlay desk.
class ObsOverlayScreen extends StatefulWidget {
  const ObsOverlayScreen({
    super.key,
    required this.match,
    required this.packages,
    required this.tickers,
  });

  final RemoteMatchOption match;
  final List<RemoteOverlayPackage> packages;
  final List<RemoteTicker> tickers;

  @override
  State<ObsOverlayScreen> createState() => _ObsOverlayScreenState();
}

class _ObsOverlayScreenState extends State<ObsOverlayScreen> {
  String get _baseUrl => kApiBaseUrl.endsWith('/')
      ? kApiBaseUrl.substring(0, kApiBaseUrl.length - 1)
      : kApiBaseUrl;

  RemoteOverlayPackage? get _selectedPackage {
    final slug = widget.match.overlaySlug.trim();
    if (slug.isEmpty || slug == 'builtin') return null;
    return widget.packages.where((package) => package.slug == slug).firstOrNull;
  }

  _OverlayLink get _link {
    final builtIn = _OverlayLink(
      group: 'SCORE + TICKER',
      label: 'ActiScore scorebar & ticker',
      url: '$_baseUrl/live/${Uri.encodeComponent(widget.match.matchId)}',
    );

    final pkg = _selectedPackage;
    if (pkg == null || pkg.graphics.isEmpty) return builtIn;

    return _OverlayLink(
      group: 'THEME · ${pkg.name.toUpperCase()}',
      label: '${pkg.name} scorebar & ticker',
      url:
          '$_baseUrl/${Uri.encodeComponent(pkg.slug)}'
          '/${Uri.encodeComponent(widget.match.matchId)}',
    );
  }

  bool get _themeMissing =>
      widget.match.overlaySlug.trim().isNotEmpty &&
      widget.match.overlaySlug.trim() != 'builtin' &&
      widget.packages.every(
        (pkg) => pkg.slug != widget.match.overlaySlug.trim(),
      );

  Future<void> _copy() => _copyValue(_link.url, 'OBS link copied');

  Future<void> _copyValue(String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final link = _link;
    final groupColor = link.group.startsWith('THEME')
        ? AppColors.amber
        : scheme.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('OBS overlay')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _matchHeader(),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => VideoLinkScreen(
                  matchId: widget.match.matchId,
                  title:
                      '${widget.match.teamAName} vs ${widget.match.teamBName}',
                ),
              ),
            ),
            icon: const Icon(Icons.smart_display_rounded, size: 20),
            label: const Text('Link YouTube live'),
          ),
          if (_themeMissing) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppColors.red.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'The scorer selected ${widget.match.overlayName.trim().isEmpty ? 'a custom theme' : widget.match.overlayName.trim()}, '
                'but it is not published. The built-in scorebar and ticker link is shown instead.',
                style: const TextStyle(
                  fontSize: 10.5,
                  height: 1.4,
                  color: AppColors.red,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          ObsSectionTitle(
            'Single OBS link',
            trailing: const Pill(text: 'ONE LINK', color: AppColors.red),
          ),
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: groupColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        link.group,
                        style: TextStyle(
                          fontSize: 7.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.5,
                          color: groupColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        link.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _TinyIconButton(
                      tooltip: 'Copy OBS link',
                      icon: Icons.copy_rounded,
                      color: AppColors.teal,
                      onPressed: _copy,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  link.url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: AppFonts.mono,
                    fontSize: 9.5,
                    height: 1.35,
                    color: AppColors.grey4,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Icon(
                      Icons.tag_rounded,
                      size: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Text(
                        'Match ID ${widget.match.matchId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'In OBS: Sources → + → Browser, paste this link, '
                  '1920 × 1080.',
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const ObsSectionTitle('Shows on its own'),
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: const Column(
              children: [
                _AutoRow(
                  icon: Icons.scoreboard_outlined,
                  title: 'Score bar and ticker',
                  detail: 'Updates with every ball the scorer enters.',
                ),
                _AutoRow(
                  icon: Icons.bolt_rounded,
                  title: 'FOUR, SIX and OUT',
                  detail: 'Animation plays a few seconds after the ball.',
                  last: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _matchHeader() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Row(
            children: [
              ObsStatusPill(status: widget.match.status),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [
                    if (widget.match.venue.trim().isNotEmpty)
                      widget.match.venue.trim(),
                    '${widget.match.overs} overs',
                    obsDateTime(widget.match.createdAt),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _TeamBlock(
                  name: widget.match.teamAName,
                  short: widget.match.teamAShort,
                  color: AppColors.teal,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  'vs',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: _TeamBlock(
                  name: widget.match.teamBName,
                  short: widget.match.teamBShort,
                  color: const Color(0xFF7B61FF),
                  alignEnd: true,
                ),
              ),
            ],
          ),
          if (!widget.match.isLive) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Text(
                'This match is not live yet. The link will work once scoring starts.',
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.35,
                  color: AppColors.amber,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OverlayLink {
  const _OverlayLink({
    required this.group,
    required this.label,
    required this.url,
  });

  final String group;
  final String label;
  final String url;
}

class _TinyIconButton extends StatelessWidget {
  const _TinyIconButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 32,
      height: 32,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        icon: Icon(icon, size: 16, color: color),
      ),
    );
  }
}

class _AutoRow extends StatelessWidget {
  const _AutoRow({
    required this.icon,
    required this.title,
    required this.detail,
    this.last = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: scheme.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.3,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TeamBlock extends StatelessWidget {
  const _TeamBlock({
    required this.name,
    required this.short,
    required this.color,
    this.alignEnd = false,
  });

  final String name;
  final String short;
  final Color color;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        (short.isEmpty ? name : short).toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    final label = Expanded(
      child: Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: alignEnd ? TextAlign.end : TextAlign.start,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
    );
    return Row(
      mainAxisAlignment: alignEnd
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: alignEnd
          ? [label, const SizedBox(width: 8), badge]
          : [badge, const SizedBox(width: 8), label],
    );
  }
}
