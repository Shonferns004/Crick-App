import 'package:flutter/material.dart';

import '../data/api_client.dart';
import 'obs_overlay_screen.dart';
import 'obs_shared.dart';
import 'theme.dart';

class ObsTournamentScreen extends StatelessWidget {
  const ObsTournamentScreen({
    super.key,
    required this.tournament,
    required this.matches,
    required this.packages,
    required this.tickers,
  });

  final String tournament;
  final List<RemoteMatchOption> matches;
  final List<RemoteOverlayPackage> packages;
  final List<RemoteTicker> tickers;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final live = matches.where((match) => match.isLive).length;

    return Scaffold(
      appBar: AppBar(title: Text(tournament)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Appearance.palette.isDark ? Colors.black : AppColors.iosCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.emoji_events_rounded,
                    color: AppColors.amber,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tournament,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${matches.length} ${matches.length == 1 ? 'match' : 'matches'}'
                        '${live > 0 ? ' · $live live now' : ''}',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: live > 0
                              ? AppColors.red
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const ObsSectionTitle('Matches'),
          const SizedBox(height: 9),
          if (matches.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(
                    Icons.sports_cricket_outlined,
                    size: 34,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No matches in this tournament yet.',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else
            ...matches.map(
              (match) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _MatchCard(
                  match: match,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ObsOverlayScreen(
                          match: match,
                          packages: packages,
                          tickers: tickers,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.ondemand_video_rounded,
                  size: 19,
                  color: scheme.primary,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Open a match to copy its OBS browser-source link. '
                    'Choose the built-in scorebar/ticker or an imported overlay graphic.',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
                    ),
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

class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.match, required this.onTap});

  final RemoteMatchOption match;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ObsStatusPill(status: match.status),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [
                        if (match.venue.trim().isNotEmpty) match.venue.trim(),
                        '${match.overs} ov',
                        if (match.overlayName.trim().isNotEmpty)
                          match.overlayName.trim(),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Text(
                    obsDateTime(match.createdAt),
                    style: TextStyle(
                      fontSize: 9.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _TeamRow(
                      name: match.teamAName,
                      short: match.teamAShort,
                      color: AppColors.neon,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      'vs',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _TeamRow(
                      name: match.teamBName,
                      short: match.teamBShort,
                      color: const Color(0xFF7B61FF),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Divider(height: 1, color: scheme.outlineVariant),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.link_rounded, size: 15, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    match.isLive
                        ? 'Open OBS overlay link'
                        : 'Prepare OBS overlay',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeamRow extends StatelessWidget {
  const _TeamRow({
    required this.name,
    required this.short,
    required this.color,
  });

  final String name;
  final String short;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            (short.isEmpty ? name : short).toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              color: AppColors.textOn(color),
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}
