import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/looking_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'community_profile_screen.dart';
import 'contact_players_screen.dart' show openOutside;
import 'discover_screen.dart';
import 'flow_widgets.dart';
import 'looking_card.dart';
import 'public_tournament_screen.dart';
import 'report_dialog.dart';
import 'share_sheet.dart';
import 'start_match_shared.dart';

enum LookingAction { answer, delete }

/// Everything that is known about [post], with the ways to answer it.
Future<LookingAction?> showLookingSheet(
  BuildContext context,
  LookingPost post, {
  bool mine = false,
  Future<bool> Function(Uri link) openLink = openOutside,
}) => showFlowSheet<LookingAction>(
  context,
  builder: (_) => _LookingSheet(post: post, mine: mine, openLink: openLink),
);

/// A name and what stands under it; with a tap it is a link.
typedef _Line = ({String label, String value, VoidCallback? onTap});

class _LookingSheet extends StatefulWidget {
  const _LookingSheet({
    required this.post,
    required this.mine,
    required this.openLink,
  });

  final LookingPost post;
  final bool mine;
  final Future<bool> Function(Uri link) openLink;

  @override
  State<_LookingSheet> createState() => _LookingSheetState();
}

class _LookingSheetState extends State<_LookingSheet> {
  bool _busy = false;

  LookingPost get _post => widget.post;

  Future<void> _profile() async {
    if (_busy || !mayWrite(context, 'open profiles')) return;
    setState(() => _busy = true);
    try {
      final app = AppScope.of(context);
      final user = await withV1AuthRetry(
        app,
        (token) => DiscoveryApi().profile(token, _post.authorId),
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DiscoveryProfileScreen(
            initial: user,
            token: app.session?.token ?? app.accessToken,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        flowWarn(context, friendlyError(error, 'Could not open this profile.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _tournament() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PublicTournamentScreen(
        tournamentId: _post.details!.tournamentId,
      ),
    ),
  );

  Future<void> _report() async {
    if (!mayWrite(context, 'report')) return;
    final answer = await askReportReason(
      context,
      title: 'Report this post',
      reasons: const [
        'Not true, or a fake account',
        'Asks for money',
        'Rude or abusive',
        'Nothing to do with cricket',
        'Something else',
      ],
    );
    if (answer == null || !mounted) return;
    try {
      await const LookingApi().report(
        AppScope.of(context).session?.token ?? '',
        _post,
        answer.reason,
      );
      if (mounted) flowToast(context, 'Thank you. We will look at it.');
    } catch (error) {
      if (mounted) {
        flowWarn(context, friendlyError(error, 'Could not send the report.'));
      }
    }
  }

  void _share() => shareWithPhone(
    [
      _post.sentence.replaceAll('**', ''),
      for (final fact in _post.facts) '• $fact',
      if (_post.city.isNotEmpty) '• ${_post.city}',
      if (_post.note.isNotEmpty) _post.note,
      '',
      'Posted in ActiScore under "Looking for".',
    ].join('\n'),
  );

  List<_Line> get _lines {
    final it = _post.details;
    _Line line(String label, String? value, [VoidCallback? onTap]) =>
        (label: label, value: value ?? '', onTap: onTap);
    final own = _post.kind == LookingKind.teams;
    return [
      if (it != null)
        line(
          'Tournament name',
          it.tournamentName,
          it.tournamentId.isEmpty ? null : _tournament,
        ),
      line(
        own ? 'Organiser' : 'Who',
        _post.author,
        _post.authorId.isEmpty || widget.mine ? null : _profile,
      ),
      if (it != null) ...[
        line(own ? 'Starts on' : 'When', it.when),
        line('For', lookingPurposes[it.purpose]),
        line('Team', it.team),
        line('Playing role', lookingRoles[it.role]),
        line('Style', it.style),
        line('Ball', lookingBalls[it.ball]),
        line('Overs', it.overs?.toString()),
        line(
          'Ground name',
          it.groundName,
          () => openMap(
            context,
            [it.groundName, _post.city].where((s) => s.isNotEmpty).join(', '),
            open: widget.openLink,
          ),
        ),
        line('Ground type', lookingGrounds[it.ground]),
      ],
      line('City', _post.city),
      if (it != null) ...[
        line('Winning prize', it.prize),
        line('Total number of teams', it.totalTeams?.toString()),
        line('Teams needed', it.neededTeams?.toString()),
        line('Tournament format', lookingFormats[it.format]),
        line('Match timings', lookingTimings[it.timings]),
        line('Matches on', lookingDays[it.days]),
      ] else
        line('Post', _post.title),
      line('More information', _post.note),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final lines = [
      for (final line in _lines)
        if (line.value.isNotEmpty) line,
    ];
    final tournament = _post.details?.tournamentId.isNotEmpty ?? false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: flowMuted.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Row(
            children: [
              FlowCircleButton(
                icon: Icons.close_rounded,
                tooltip: 'Close',
                onTap: () => Navigator.pop(context),
              ),
              Expanded(
                child: Text(
                  _post.kind.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FlowCircleButton(
                icon: Icons.ios_share_rounded,
                tooltip: 'Share',
                onTap: _share,
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  right: 0,
                  child: Icon(
                    lookingIcon(_post.kind),
                    size: 96,
                    color: flowText.withValues(alpha: 0.05),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final line in lines) _LineView(line),
                    if (!widget.mine && _post.authorId.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _report,
                          style: TextButton.styleFrom(
                            foregroundColor: flowMuted,
                            padding: EdgeInsets.zero,
                          ),
                          icon: const Icon(Icons.flag_outlined, size: 17),
                          label: const Text('Report this post'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: widget.mine
              ? SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton(
                    onPressed: () =>
                        Navigator.pop(context, LookingAction.delete),
                    child: const Text('Delete this post'),
                  ),
                )
              : Row(
                  spacing: 10,
                  children: [
                    if (tournament || _post.authorId.isNotEmpty)
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: OutlinedButton(
                            onPressed: tournament
                                ? _tournament
                                : _busy
                                ? null
                                : _profile,
                            child: FittedBox(
                              child: Text(
                                tournament ? 'Tournament' : 'Profile',
                              ),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: FilledButton(
                          onPressed: () =>
                              Navigator.pop(context, LookingAction.answer),
                          child: FittedBox(
                            child: Text(
                              _post.byWhatsApp ? 'Contact' : 'Message',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _LineView extends StatelessWidget {
  const _LineView(this.line);

  final _Line line;

  @override
  Widget build(BuildContext context) => Semantics(
    button: line.onTap != null,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: line.onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              line.label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            Text(
              line.value,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: line.onTap == null ? flowText : flowTeal,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
