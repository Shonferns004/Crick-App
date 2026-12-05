import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/api_client.dart';
import 'obs_shared.dart';
import 'theme.dart';
import 'widgets.dart';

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
  String? _introBusy;

  String get _baseUrl => kApiBaseUrl.endsWith('/')
      ? kApiBaseUrl.substring(0, kApiBaseUrl.length - 1)
      : kApiBaseUrl;

  _OverlayLink get _link {
    final matchId = Uri.encodeQueryComponent(widget.match.matchId);
    final slug = widget.match.overlaySlug.trim();
    final builtIn = _OverlayLink(
      group: 'SCORE + TICKER',
      label: 'CrikApp scorebar & ticker',
      detail: 'Scorebar and scrolling score ticker on one OBS browser source.',
      url: '$_baseUrl/overlay/?match=$matchId',
    );

    if (slug.isEmpty || slug == 'builtin') return builtIn;

    final pkg = widget.packages
        .where((package) => package.slug == slug)
        .firstOrNull;
    if (pkg == null || pkg.graphics.isEmpty) return builtIn;

    // The single OBS link uses the theme's ticker graphic when it has one;
    // otherwise it uses the theme's first published graphic.
    final graphic =
        pkg.graphics
            .where((item) => item.key.toLowerCase().contains('ticker'))
            .firstOrNull ??
        pkg.graphics.first;

    final isTicker = graphic.key.toLowerCase().contains('ticker');
    return _OverlayLink(
      group: 'SELECTED THEME',
      label: pkg.name,
      detail: isTicker
          ? 'Score ticker · single OBS browser source'
          : '${graphic.name} · single OBS browser source',
      url:
          '$_baseUrl/output/package/${Uri.encodeComponent(pkg.slug)}/'
          '${Uri.encodeComponent(graphic.key)}?match=$matchId',
    );
  }

  bool get _themeMissing =>
      widget.match.overlaySlug.trim().isNotEmpty &&
      widget.match.overlaySlug.trim() != 'builtin' &&
      widget.packages.every(
        (pkg) => pkg.slug != widget.match.overlaySlug.trim(),
      );

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _link.url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text('OBS link copied'),
          duration: Duration(milliseconds: 1300),
        ),
      );
  }

  Future<void> _showIntro(String side) async {
    if (_introBusy != null) return;
    setState(() => _introBusy = side);
    final ok = await ApiClient().triggerTeamIntro(
      matchId: widget.match.matchId,
      side: side,
    );
    if (!mounted) return;
    setState(() => _introBusy = null);
    final teamName = side == 'B'
        ? widget.match.teamBName
        : widget.match.teamAName;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '$teamName intro sent to OBS'
                : 'Could not reach the overlay. Try again.',
          ),
          duration: const Duration(milliseconds: 1800),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final link = _link;
    final groupColor = link.group == 'SELECTED THEME'
        ? AppColors.amber
        : scheme.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('OBS overlay')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _matchHeader(),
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
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: groupColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        link.group,
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: groupColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        link.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  link.detail,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 11),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: SelectableText(
                    link.url,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      height: 1.45,
                      color: AppColors.grey4,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy OBS link'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ObsSectionTitle(
            'Team intro',
            trailing: Text(
              'LIVE TRIGGER',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Show a full-screen team intro on the OBS link above. '
                  'It hides automatically after a few seconds.',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _IntroButton(
                        label: widget.match.teamAName,
                        color: AppColors.teal,
                        busy: _introBusy == 'A',
                        onTap: () => _showIntro('A'),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: _IntroButton(
                        label: widget.match.teamBName,
                        color: const Color(0xFF7B61FF),
                        busy: _introBusy == 'B',
                        onTap: () => _showIntro('B'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ObsSectionTitle(
            'Active ticker lines',
            trailing: Text(
              '${widget.tickers.length}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 9),
          _tickerCard(),
          const SizedBox(height: 18),
          _obsHelpCard(),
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
          if (widget.match.overlayName.trim().isNotEmpty) ...[
            const SizedBox(height: 9),
            Row(
              children: [
                Icon(Icons.palette_outlined, size: 15, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'OBS theme: ${widget.match.overlayName.trim()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ],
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

  Widget _tickerCard() {
    final scheme = Theme.of(context).colorScheme;
    if (widget.tickers.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Text(
          'No ticker lines are active. The overlay will show a waiting message until the scorer or admin adds one.',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.4,
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: widget.tickers.asMap().entries.map((entry) {
          final ticker = entry.value;
          final last = entry.key == widget.tickers.length - 1;
          return Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              border: last
                  ? null
                  : Border(bottom: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Pill(
                  text: ticker.kind.toUpperCase(),
                  color: ticker.kind == 'score'
                      ? AppColors.red
                      : ticker.kind == 'promo'
                      ? AppColors.amber
                      : AppColors.teal,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ticker.text,
                    style: const TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _obsHelpCard() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.ondemand_video_rounded,
                size: 18,
                color: scheme.primary,
              ),
              const SizedBox(width: 8),
              const Text(
                'Add to OBS',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            'Sources → + → Browser. Paste this one link, set 1920 × 1080 and '
            'keep the background transparent. Use the team intro buttons above '
            'to show a team on the same browser source.',
            style: TextStyle(
              fontSize: 11,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayLink {
  const _OverlayLink({
    required this.group,
    required this.label,
    required this.detail,
    required this.url,
  });

  final String group;
  final String label;
  final String detail;
  final String url;
}

class _IntroButton extends StatelessWidget {
  const _IntroButton({
    required this.label,
    required this.color,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: FilledButton(
        onPressed: busy ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: color.withValues(alpha: 0.45),
          disabledForegroundColor: Colors.white70,
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: const StadiumBorder(),
        ),
        child: busy
            ? const SizedBox(
                width: 17,
                height: 17,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.play_arrow_rounded, size: 18),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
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
