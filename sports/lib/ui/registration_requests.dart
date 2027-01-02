import 'dart:math';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/tournament_api.dart';
import 'community_cards.dart' show CardPill;
import 'looking_card.dart' show lookingAge;
import 'person_avatar.dart';
import 'player_card.dart';
import 'registration_status_screen.dart';
import 'team_detail_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Where a request stands, in the order the organiser has to look at them.
enum _Stage {
  fresh('New', 'NEW'),
  waiting('Waiting', 'WAITING LIST'),
  approved('Approved', 'APPROVED'),
  closed('Rejected', 'REJECTED');

  const _Stage(this.label, this.pill);

  final String label;
  final String pill;

  Color get color => switch (this) {
    fresh => AppColors.teal,
    waiting => AppColors.amber,
    approved => AppColors.green,
    closed => AppColors.red,
  };
}

/// One team that wants to play, as the server sends it.
class _Request {
  _Request(this.json)
    : roster = registrationRoster(json),
      pending = pendingPlayers(json).length;

  final Map<String, dynamic> json;
  final List<Map<String, dynamic>> roster;

  /// Players who have to register before the team can be approved.
  final int pending;

  Map<String, dynamic> get _team =>
      json['team'] is Map ? Map<String, dynamic>.from(json['team'] as Map) : {};
  String _text(String key) => _team[key]?.toString().trim() ?? '';

  String get id => json['id'].toString();
  String get name {
    final name = _text('name');
    if (name.isNotEmpty) return name;
    return json['team_name']?.toString() ?? 'Team';
  }

  late final Team team = Team(
    id: _text('id').isEmpty ? json['teamId']?.toString() ?? '' : _text('id'),
    name: name,
    shortName: _text('shortName'),
    city: _text('city'),
    logoUrl: _text('logoUrl'),
    // 0: a server that does not send the colour yet.
    colorValue: switch ((_team['color'] as num?)?.toInt() ?? 0) {
      0 => 0xFF1B5E20,
      final color => color,
    },
    captainId: _team['captainPlayerId']?.toString(),
  );

  String get note => json['note']?.toString().trim() ?? '';
  String get status => json['status']?.toString() ?? 'submitted';
  String get reason => json['waitReason']?.toString() ?? '';
  DateTime? get sentAt => switch ((json['createdAt'] as num?)?.toInt()) {
    final at? when at > 0 => DateTime.fromMillisecondsSinceEpoch(at),
    _ => null,
  };

  String get captain =>
      roster
          .where((p) => p['playerId'] == team.captainId)
          .firstOrNull?['name']
          ?.toString() ??
      '';

  _Stage get stage => switch (status) {
    'approved' => _Stage.approved,
    'rejected' || 'withdrawn' => _Stage.closed,
    'waitlisted' => _Stage.waiting,
    _ => _Stage.fresh,
  };

  bool get needsPlayers => stage == _Stage.waiting && pending > 0;

  /// A team is reviewed only after every player has registered.
  bool get canApprove =>
      (stage == _Stage.fresh || stage == _Stage.waiting) && pending == 0;

  String get pill => needsPlayers
      ? 'WAITING FOR PLAYERS'
      : status == 'withdrawn'
      ? 'WITHDRAWN'
      : stage.pill;

  /// Why it waits, or why it was closed.
  String get why => switch (stage) {
    _Stage.waiting when reason == 'players' && pending > 0 =>
      'It comes to you for approval when everybody has registered.',
    _Stage.waiting when reason == 'full' =>
      'All players have registered. Waiting for a free slot.',
    _Stage.closed when reason == 'deadline' =>
      'Closed on the last date because some players had not registered.',
    _ => '',
  };
}

/// The Registrations tab of a tournament, for its organisers: how full it is,
/// and every team that wants to play.
class RegistrationRequests extends StatefulWidget {
  const RegistrationRequests({
    super.key,
    required this.tournament,
    required this.registrations,
    required this.loaded,
    required this.reviewing,
    required this.busy,
    required this.onRefresh,
    required this.onPublish,
    required this.onOpen,
    required this.onShare,
    required this.onApprove,
    required this.onWaitlist,
    required this.onReject,
    required this.onRemove,
  });

  final Tournament tournament;
  final List<Map<String, dynamic>> registrations;

  /// False until the server has answered once.
  final bool loaded;

  /// The ids that are being saved.
  final Set<String> reviewing;

  /// The tournament itself is being saved.
  final bool busy;
  final Future<void> Function() onRefresh;
  final VoidCallback onPublish;

  /// Opens or closes the registration.
  final ValueChanged<bool> onOpen;
  final VoidCallback onShare;
  final ValueChanged<Map<String, dynamic>> onApprove;
  final ValueChanged<Map<String, dynamic>> onWaitlist;
  final ValueChanged<Map<String, dynamic>> onReject;
  final void Function(Map<String, dynamic> reg, String teamName) onRemove;

  @override
  State<RegistrationRequests> createState() => _RegistrationRequestsState();
}

class _RegistrationRequestsState extends State<RegistrationRequests> {
  /// Null shows all of them.
  _Stage? _only;

  @override
  Widget build(BuildContext context) {
    final requests = [for (final reg in widget.registrations) _Request(reg)];
    final counts = {
      for (final stage in _Stage.values)
        stage: requests.where((r) => r.stage == stage).length,
    };
    // The last one of a kind was reviewed: show all again.
    final only = (counts[_only] ?? 0) == 0 ? null : _only;
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          _Summary(widget),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Text('Registration requests', style: AppText.headlineMd),
              ),
              if (requests.isNotEmpty)
                Text(
                  '${requests.length} team${requests.length == 1 ? '' : 's'}',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (requests.isEmpty && !widget.loaded)
            const Padding(
              padding: EdgeInsets.only(top: 30),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (requests.isEmpty)
            _Nobody(onShare: widget.onShare)
          else ...[
            if (counts.values.where((n) => n > 0).length > 1)
              _filters(requests.length, counts, only),
            for (final stage in _Stage.values)
              if (only == null || only == stage)
                for (final request in requests)
                  if (request.stage == stage)
                    Padding(
                      key: ValueKey(request.id),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _RequestCard(
                        request,
                        widget,
                        onTap: () => _details(request.id),
                      ),
                    ),
          ],
        ],
      ),
    );
  }

  Widget _filters(int all, Map<_Stage, int> counts, _Stage? only) {
    Widget chip(String label, int count, _Stage? stage) {
      final on = only == stage;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: on ? AppColors.neon : AppColors.iosCard,
            shape: StadiumBorder(
              side: BorderSide(
                color: on ? AppColors.neon : AppColors.iosHairline,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() => _only = stage),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Text(
                  '$label  $count',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: on ? AppColors.onNeon : AppColors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          chip('All', all, null),
          for (final stage in _Stage.values)
            if (counts[stage]! > 0) chip(stage.label, counts[stage]!, stage),
        ],
      ),
    );
  }

  /// The whole squad of a team, with the same buttons.
  Future<void> _details(String id) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final reg = widget.registrations
          .where((reg) => reg['id'].toString() == id)
          .firstOrNull;
      return reg == null
          ? const SizedBox.shrink()
          : _SquadSheet(_Request(reg), widget);
    },
  );
}

/// How full the tournament is, and whether teams can still come.
class _Summary extends StatelessWidget {
  const _Summary(this.page);

  final RegistrationRequests page;

  @override
  Widget build(BuildContext context) {
    final cup = page.tournament;
    final open = cup.registrationOpen;
    final mayOpen = (cup.isPublished || cup.isInProgress) && !open;
    final free = cup.capacity - cup.approvedCount;
    final closes = cup.registrationClosesAt;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(AppColors.iosCard, AppColors.neon, 0.12)!,
            AppColors.iosCard,
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.iosHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Ring(done: cup.approvedCount, all: cup.capacity),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: open ? AppColors.green : AppColors.grey,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            cup.isDraft
                                ? 'Not published yet'
                                : open
                                ? 'Registration is open'
                                : 'Registration is closed',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      cup.capacity == 0
                          ? 'No limit of teams'
                          : free > 0
                          ? '$free of ${cup.capacity} places are free'
                          : 'All ${cup.capacity} places are taken',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                    if (closes != null)
                      Text(
                        'Last date: ${formatLastDate(closes)}',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (cup.isDraft)
            FilledButton(
              onPressed: page.busy ? null : page.onPublish,
              child: const Text('Publish tournament'),
            )
          else
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              overflowSpacing: 8,
              children: [
                CardPill(
                  label: 'Share link',
                  icon: Icons.ios_share_rounded,
                  onPressed: page.onShare,
                ),
                if (open || mayOpen)
                  MergeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Flexible(
                          child: Text(
                            'Take new teams',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch(
                          value: open,
                          onChanged: page.busy ? null : page.onOpen,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// "5 / 8" in a ring that fills up once.
class _Ring extends StatelessWidget {
  const _Ring({required this.done, required this.all});

  final int done;

  /// 0: there is no limit.
  final int all;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder(
      tween: Tween<double>(
        begin: 0,
        end: all == 0 ? (done == 0 ? 0 : 1) : min(1, done / all),
      ),
      duration: still ? Duration.zero : const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (_, part, child) => CustomPaint(
        painter: _RingPainter(part, AppColors.neon, AppColors.iosHairline),
        child: child,
      ),
      child: SizedBox.square(
        dimension: 76,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              children: [
                Text(
                  all == 0 ? '$done' : '$done/$all',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'teams',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.part, this.color, this.track);

  final double part;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final box = (Offset.zero & size).deflate(4);
    canvas.drawOval(box, paint..color = track);
    if (part > 0) {
      canvas.drawArc(box, -pi / 2, 2 * pi * part, false, paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.part != part || old.color != color || old.track != track;
}

class _Nobody extends StatelessWidget {
  const _Nobody({required this.onShare});

  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.groups_outlined,
    title: 'No team yet',
    body: 'Share the link of the tournament, so that captains can register.',
    action: FilledButton(
      onPressed: onShare,
      child: const Text('Share the link'),
    ),
  );
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(this.request, this.page, {required this.onTap});

  final _Request request;
  final RegistrationRequests page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final busy = page.reviewing.contains(request.id);
    return Material(
      color: AppColors.iosCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          // What waits for an answer stands out.
          color: request.stage == _Stage.fresh
              ? AppColors.teal.withValues(alpha: 0.45)
              : AppColors.iosHairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Head(request, page),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Faces(request.roster),
                    _Facts(request),
                    if (request.canApprove || request.needsPlayers) ...[
                      const SizedBox(height: 14),
                      _Answers(request, page, busy: busy),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The logo, the name, where it stands, and the rest of what can be done.
class _Head extends StatelessWidget {
  const _Head(this.request, this.page);

  final _Request request;
  final RegistrationRequests page;

  @override
  Widget build(BuildContext context) {
    final captain = request.captain;
    final where = [
      if (request.team.city.isNotEmpty) request.team.city,
      if (request.sentAt case final at?) lookingAge(at),
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TeamBadge(team: request.team, size: 50),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Text(
                request.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (captain.isNotEmpty)
                Text(
                  'Captain - $captain',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
              if (where.isNotEmpty)
                Text(
                  where,
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Pill(text: request.pill, color: request.stage.color),
                ),
              ),
            ],
          ),
        ),
        _More(request, page),
      ],
    );
  }
}

class _More extends StatelessWidget {
  const _More(this.request, this.page);

  final _Request request;
  final RegistrationRequests page;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'More for ${request.name}',
    enabled: !page.reviewing.contains(request.id),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => TeamDetailScreen(team: request.team),
          ),
        ),
        child: const Text('Open team page'),
      ),
      if (request.stage == _Stage.fresh)
        PopupMenuItem(
          value: () => page.onWaitlist(request.json),
          child: const Text('Move to waiting list'),
        ),
      if (request.stage == _Stage.approved)
        PopupMenuItem(
          value: () => page.onRemove(request.json, request.name),
          child: Text('Remove team', style: TextStyle(color: AppColors.red)),
        ),
    ],
    icon: Icon(Icons.more_vert_rounded, color: AppColors.grey),
  );
}

/// The first faces of the squad, one over the other, and how many they are.
class _Faces extends StatelessWidget {
  const _Faces(this.roster);

  final List<Map<String, dynamic>> roster;

  static const _step = 22.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Fewer faces on a small phone or with large letters.
    builder: (context, box) => _row(
      box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 290 ? 3 : 5,
    ),
  );

  Widget _row(int shown) {
    // Photos first: letters say less.
    final faces = [
      ...roster.where((p) => '${p['avatarUrl'] ?? ''}'.isNotEmpty),
      ...roster.where((p) => '${p['avatarUrl'] ?? ''}'.isEmpty),
    ].take(shown).toList();
    return Row(
      children: [
        if (faces.isNotEmpty) ...[
          SizedBox(
            width: 34 + _step * (faces.length - 1),
            height: 34,
            child: Stack(
              children: [
                for (final (i, player) in faces.indexed)
                  Positioned(
                    left: _step * i,
                    child: CircleAvatar(
                      radius: 17,
                      backgroundColor: AppColors.iosCard,
                      child: PersonAvatar(
                        name: player['name']?.toString() ?? '',
                        url: player['avatarUrl']?.toString() ?? '',
                        radius: 15,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            '${roster.length} player${roster.length == 1 ? '' : 's'}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          'See squad',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppColors.teal,
          ),
        ),
        Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.teal),
      ],
    );
  }
}

/// How many have registered, why it waits, and what was written.
class _Facts extends StatelessWidget {
  const _Facts(this.request);

  final _Request request;

  @override
  Widget build(BuildContext context) {
    final all = request.roster.length;
    final registered = all - request.pending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (request.needsPlayers && all > 0) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: registered / all,
              minHeight: 6,
              color: AppColors.amber,
              backgroundColor: AppColors.iosHairline,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$registered of $all players registered',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ],
        if (request.why.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              request.why,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.textMuted,
              ),
            ),
          ),
        if (request.note.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: AppColors.iosCardElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Note: ${request.note}',
              style: const TextStyle(fontSize: 12.5, height: 1.35),
            ),
          ),
      ],
    );
  }
}

/// Reject and Approve, as wide as each other.
class _Answers extends StatelessWidget {
  const _Answers(this.request, this.page, {required this.busy, this.before});

  final _Request request;
  final RegistrationRequests page;
  final bool busy;

  /// Closes the sheet the buttons are in.
  final VoidCallback? before;

  @override
  Widget build(BuildContext context) {
    void answer(ValueChanged<Map<String, dynamic>> what) {
      before?.call();
      what(request.json);
    }

    return Row(
      spacing: 10,
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              foregroundColor: AppColors.red,
              side: BorderSide(color: AppColors.red.withValues(alpha: 0.45)),
            ),
            onPressed: busy ? null : () => answer(page.onReject),
            child: const Text('Reject'),
          ),
        ),
        if (request.canApprove)
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: busy ? null : () => answer(page.onApprove),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 7,
                children: [
                  if (busy)
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const Icon(Icons.check_rounded, size: 18),
                  const Flexible(child: Text('Approve')),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SquadSheet extends StatelessWidget {
  const _SquadSheet(this.request, this.page);

  final _Request request;
  final RegistrationRequests page;

  @override
  Widget build(BuildContext context) {
    final required = request.json['playersRequired'] == true;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(18, 0, 6, 16),
              children: [
                _Head(request, page),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: _Facts(request),
                ),
                const SizedBox(height: 18),
                Text(
                  'Squad · ${request.roster.length}',
                  style: AppText.titleMd,
                ),
                const SizedBox(height: 4),
                for (final player in request.roster)
                  _player(context, player, required),
              ],
            ),
          ),
          if (request.canApprove || request.needsPlayers)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                child: _Answers(
                  request,
                  page,
                  busy: page.reviewing.contains(request.id),
                  before: () => Navigator.pop(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _player(
    BuildContext context,
    Map<String, dynamic> player,
    bool required,
  ) {
    final id = player['playerId']?.toString() ?? '';
    final name = player['name']?.toString() ?? 'Player';
    final role = PlayerRole.values.asNameMap()[player['role']]?.label ?? '';
    final registered = player['registered'] == true;
    return ListTile(
      contentPadding: const EdgeInsets.only(right: 12),
      leading: PersonAvatar(
        name: name,
        url: player['avatarUrl']?.toString() ?? '',
        radius: 20,
      ),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: role.isEmpty ? null : Text(role),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (id.isNotEmpty && id == request.team.captainId)
            Pill(text: 'CAPTAIN', color: AppColors.teal),
          if (required)
            Icon(
              registered ? Icons.check_circle_rounded : Icons.schedule_rounded,
              size: 20,
              semanticLabel: registered ? 'Registered' : 'Not registered yet',
              color: registered ? AppColors.green : AppColors.amber,
            ),
        ],
      ),
      onTap: id.isEmpty
          ? null
          : () => showPlayerCard(context, playerId: id, name: name),
    );
  }
}
