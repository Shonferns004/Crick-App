import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/team_access.dart';
import '../data/tournament_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';
import 'widgets.dart';

const tournamentInviteRoles = [
  'co_organizer',
  'scorer',
  'captain',
  'manager',
  'player',
  'viewer',
];

const tournamentPermissionKeys = [
  'manage_members',
  'manage_registrations',
  'manage_teams',
  'manage_fixtures',
  'manage_rules',
  'manage_announcements',
  'approve_announcements',
  'score_matches',
  'manage_gallery',
];

const announcementCategories = [
  'general',
  'match_update',
  'schedule_change',
  'registration',
  'ground_venue_update',
  'important_notice',
  'result_winner',
];

String roleLabel(String role) => switch (role) {
  'owner' => 'Owner',
  'co_organizer' => 'Co-organizer',
  'scorer' => 'Scorer',
  'captain' => 'Captain',
  'manager' => 'Team Manager',
  'player' => 'Player',
  'viewer' => 'Viewer',
  _ => role,
};

String permissionLabel(String key) => switch (key) {
  'manage_members' => 'Invite / manage members',
  'manage_registrations' => 'Review registrations',
  'manage_teams' => 'Manage teams & players',
  'manage_fixtures' => 'Manage fixtures',
  'manage_rules' => 'Manage points rules',
  'manage_announcements' => 'Create & publish announcements',
  'approve_announcements' => 'Approve announcements',
  'score_matches' => 'Score matches',
  'manage_gallery' => 'Add & delete photos',
  'manage_tournament' => 'Owner settings',
  _ => key.replaceAll('_', ' '),
};

String announcementCategoryLabel(String key) => switch (key) {
  'general' => 'General',
  'match_update' => 'Match Update',
  'schedule_change' => 'Schedule Change',
  'registration' => 'Registration',
  'ground_venue_update' => 'Ground / Venue Update',
  'important_notice' => 'Important Notice',
  'result_winner' => 'Result / Winner',
  _ => key,
};

String announcementStatusLabel(String status) => switch (status) {
  'draft' => 'Draft',
  'pending_approval' => 'Pending approval',
  'approved' => 'Approved',
  'published' => 'Published',
  'rejected' => 'Rejected',
  'archived' => 'Archived',
  _ => status,
};

String _dateLabel(Object? millis) {
  final value = (millis as num?)?.toInt();
  if (value == null || value <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(value).toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${months[d.month - 1]} ${d.year}, $hh:$mm';
}

Color _colorForStatus(String status) => switch (status) {
  'approved' || 'published' || 'active' || 'accepted' => AppColors.green,
  'pending_approval' || 'pending' || 'waitlisted' || 'submitted' => AppColors.teal,
  'rejected' || 'removed' || 'revoked' || 'cancelled' => AppColors.red,
  _ => AppColors.grey,
};

/* ------------------------------------------------------------------ members */

class TournamentMembersScreen extends StatefulWidget {
  const TournamentMembersScreen({
    super.key,
    required this.tournamentId,
    required this.tournamentName,
    this.api,
    this.token,
  });

  final String tournamentId;
  final String tournamentName;
  final TournamentApi? api;
  final String? token;

  @override
  State<TournamentMembersScreen> createState() => _TournamentMembersScreenState();
}

class _TournamentMembersScreenState extends State<TournamentMembersScreen> {
  late final TournamentApi _api = widget.api ?? TournamentApi();
  String? get _token => widget.token ?? AppScope.of(context).session?.token;

  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _invitations = [];
  List<String> _permissionKeys = tournamentPermissionKeys;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _members.isEmpty) _load();
  }

  Future<void> _load() async {
    final app = AppScope.of(context);
    if (app.session == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in to manage members.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final membersResult = await withV1AuthRetry(
        app,
        (token) => _api.members(token, widget.tournamentId),
      );
      final invitations = await withV1AuthRetry(
        app,
        (token) => _api.invitations(token, widget.tournamentId),
      );
      if (!mounted) return;
      setState(() {
        _members = membersResult.items;
        _permissionKeys = membersResult.permissionKeys.isEmpty
            ? tournamentPermissionKeys
            : membersResult.permissionKeys;
        _invitations = invitations;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is TournamentApiException
            ? error.message
            : 'Could not load members.';
      });
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _invite() async {
    final app = AppScope.of(context);
    if (app.session == null) return;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        top: false,
        child: _InviteSheet(permissionKeys: _permissionKeys),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final invitation = await withV1AuthRetry(
        app,
        (token) => _api.invite(token, widget.tournamentId, result),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await _showInviteLink(invitation);
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(error is TournamentApiException ? error.message : 'Could not send the invitation.');
    }
  }

  Future<void> _showInviteLink(Map<String, dynamic> invitation) async {
    final link = invitation['inviteUrl']?.toString() ?? '';
    if (link.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Invitation created'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Share this single-use link with the invited ${roleLabel(invitation['role']?.toString() ?? '')}. It is shown only once.',
              style: const TextStyle(fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 10),
            SelectableText(link, style: const TextStyle(fontSize: 11.5, color: AppColors.teal)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              Navigator.pop(dialogContext);
              _snack('Invitation link copied');
            },
            child: const Text('Copy link'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _editMember(Map<String, dynamic> member) async {
    final app = AppScope.of(context);
    if (app.session == null) return;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        top: false,
        child: _EditMemberSheet(
          member: member,
          permissionKeys: _permissionKeys,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await withV1AuthRetry(
        app,
        (token) => _api.updateMember(
          token,
          widget.tournamentId,
          member['id'].toString(),
          result,
        ),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Member updated');
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(error is TournamentApiException ? error.message : 'Could not update member.');
    }
  }

  Future<void> _removeMember(Map<String, dynamic> member) async {
    final app = AppScope.of(context);
    if (app.session == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove member?'),
        content: Text(
          '${member['name'] ?? member['username'] ?? 'This member'} will lose access to ${widget.tournamentName}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await withV1AuthRetry(
        app,
        (token) => _api.removeMember(
          token,
          widget.tournamentId,
          member['id'].toString(),
        ),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Member removed');
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(error is TournamentApiException ? error.message : 'Could not remove member.');
    }
  }

  Future<void> _revoke(Map<String, dynamic> invitation) async {
    final app = AppScope.of(context);
    if (app.session == null) return;
    setState(() => _busy = true);
    try {
      await withV1AuthRetry(
        app,
        (token) => _api.revokeInvitation(
          token,
          widget.tournamentId,
          invitation['id'].toString(),
        ),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Invitation revoked');
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(error is TournamentApiException ? error.message : 'Could not revoke invitation.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Members & officials'),
        actions: [
          IconButton(
            tooltip: 'Invite member',
            onPressed: _busy || _loading ? null : _invite,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: EmptyState(
                  icon: Icons.lock_outline_rounded,
                  title: 'Could not open members',
                  body: _error!,
                  action: FilledButton(onPressed: _load, child: const Text('Retry')),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.tournamentName,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Invite co-organisers, scorers, captains and viewers. Co-organisers only get the permissions you grant.',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.4,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 44,
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.red,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _busy ? null : _invite,
                            icon: const Icon(Icons.person_add_alt_1_rounded),
                            label: const Text('Invite member'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SectionHeader(title: 'Active members'),
                  if (_members.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No members yet.', textAlign: TextAlign.center),
                    )
                  else
                    for (final member in _members) _memberCard(scheme, member),
                  const SizedBox(height: 16),
                  SectionHeader(title: 'Invitations'),
                  if (_invitations.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'No invitations sent yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    )
                  else
                    for (final invitation in _invitations)
                      _invitationCard(scheme, invitation),
                ],
              ),
            ),
    );
  }

  Widget _memberCard(ColorScheme scheme, Map<String, dynamic> member) {
    final role = member['role']?.toString() ?? 'viewer';
    final name = (member['name']?.toString().isNotEmpty ?? false)
        ? member['name'].toString()
        : (member['username']?.toString().isNotEmpty ?? false)
        ? '@${member['username']}'
        : 'Member';
    final permissions = (member['permissions'] as List?)?.map((e) => '$e').toList() ?? const [];
    final isOwner = role == 'owner';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: AppColors.teal.withValues(alpha: 0.18),
            child: Text(
              name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(
                      text: roleLabel(role).toUpperCase(),
                      color: _colorForStatus(role == 'owner' ? 'active' : role),
                    ),
                    if (member['teamName']?.toString().isNotEmpty ?? false)
                      Pill(text: member['teamName'].toString(), color: AppColors.teal),
                    for (final p in permissions) Pill(text: permissionLabel(p), color: AppColors.grey),
                  ],
                ),
              ],
            ),
          ),
          if (!isOwner)
            PopupMenuButton<String>(
              enabled: !_busy,
              onSelected: (action) {
                if (action == 'edit') _editMember(member);
                if (action == 'remove') _removeMember(member);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Change role / permissions')),
                PopupMenuItem(value: 'remove', child: Text('Remove member')),
              ],
            ),
        ],
      ),
    );
  }

  Widget _invitationCard(ColorScheme scheme, Map<String, dynamic> invitation) {
    final status = invitation['status']?.toString() ?? 'pending';
    final who = (invitation['invitedUserName']?.toString().isNotEmpty ?? false)
        ? invitation['invitedUserName'].toString()
        : (invitation['phoneMasked']?.toString() ?? 'Invited user');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(who, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(
                  '${roleLabel(invitation['role']?.toString() ?? '')} · expires ${_dateLabel(invitation['expiresAt'])}',
                  style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Pill(text: status.toUpperCase(), color: _colorForStatus(status)),
          if (status == 'pending')
            IconButton(
              tooltip: 'Revoke invitation',
              onPressed: _busy ? null : () => _revoke(invitation),
              icon: const Icon(Icons.block_rounded, size: 18),
            ),
        ],
      ),
    );
  }
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.permissionKeys});

  final List<String> permissionKeys;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _identifier = TextEditingController();
  String _role = 'co_organizer';
  final Set<String> _permissions = {};

  @override
  void dispose() {
    _identifier.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _identifier.text.trim();
    if (value.isEmpty) return;
    final payload = <String, dynamic>{
      'role': _role,
      if (_role == 'co_organizer' || _role == 'scorer')
        'permissions': _permissions.toList(),
    };
    if (value.startsWith('+') || RegExp(r'^\d{6,15}$').hasMatch(value)) {
      payload['phone'] = value;
    } else if (value.contains('@')) {
      payload['email'] = value;
    } else {
      payload['username'] = value.toLowerCase();
    }
    Navigator.pop(context, payload);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showPermissions = _role == 'co_organizer' || _role == 'scorer';
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 4, 18, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Invite member', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              'Enter a registered phone number, username or email. The invitation link is single-use and expires in 7 days.',
              style: TextStyle(fontSize: 11.5, height: 1.4, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _identifier,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Phone / username / email',
                hintText: '9876543210 or @username',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'Role'),
              items: [
                for (final role in tournamentInviteRoles)
                  DropdownMenuItem(value: role, child: Text(roleLabel(role))),
              ],
              onChanged: (value) => setState(() => _role = value ?? 'co_organizer'),
            ),
            if (showPermissions) ...[
              const SizedBox(height: 10),
              Text(
                'Permissions',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 2),
              for (final key in widget.permissionKeys)
                if (key != 'manage_tournament')
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    value: _permissions.contains(key),
                    title: Text(permissionLabel(key), style: const TextStyle(fontSize: 12.5)),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _permissions.add(key);
                      } else {
                        _permissions.remove(key);
                      }
                    }),
                  ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.red,
                  foregroundColor: Colors.white,
                ),
                onPressed: _submit,
                child: const Text('Create invitation'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditMemberSheet extends StatefulWidget {
  const _EditMemberSheet({required this.member, required this.permissionKeys});

  final Map<String, dynamic> member;
  final List<String> permissionKeys;

  @override
  State<_EditMemberSheet> createState() => _EditMemberSheetState();
}

class _EditMemberSheetState extends State<_EditMemberSheet> {
  late String _role = widget.member['role']?.toString() ?? 'viewer';
  late final Set<String> _permissions = {
    ...?((widget.member['permissions'] as List?)?.map((e) => '$e')),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showPermissions = _role == 'co_organizer' || _role == 'scorer';
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 4, 18, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Edit ${widget.member['name'] ?? 'member'}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: tournamentInviteRoles.contains(_role) ? _role : 'viewer',
              decoration: const InputDecoration(labelText: 'Role'),
              items: [
                for (final role in tournamentInviteRoles)
                  DropdownMenuItem(value: role, child: Text(roleLabel(role))),
              ],
              onChanged: (value) => setState(() => _role = value ?? 'viewer'),
            ),
            if (showPermissions) ...[
              const SizedBox(height: 10),
              Text(
                'Granular permissions',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
              ),
              for (final key in widget.permissionKeys)
                if (key != 'manage_tournament')
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    value: _permissions.contains(key),
                    title: Text(permissionLabel(key), style: const TextStyle(fontSize: 12.5)),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _permissions.add(key);
                      } else {
                        _permissions.remove(key);
                      }
                    }),
                  ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.red,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(context, {
                  'role': _role,
                  if (showPermissions) 'permissions': _permissions.toList(),
                }),
                child: const Text('Save changes'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------- announcements */

Future<bool> showAnnouncementComposer(
  BuildContext context, {
  required TournamentApi api,
  required String token,
  required String tournamentId,
  required Map<String, dynamic> access,
  Map<String, dynamic>? existing,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SafeArea(
      top: false,
      child: _AnnouncementComposerSheet(
        api: api,
        token: token,
        tournamentId: tournamentId,
        access: access,
        existing: existing,
      ),
    ),
  );
  return result == true;
}

class _AnnouncementComposerSheet extends StatefulWidget {
  const _AnnouncementComposerSheet({
    required this.api,
    required this.token,
    required this.tournamentId,
    required this.access,
    this.existing,
  });

  final TournamentApi api;
  final String token;
  final String tournamentId;
  final Map<String, dynamic> access;
  final Map<String, dynamic>? existing;

  @override
  State<_AnnouncementComposerSheet> createState() => _AnnouncementComposerSheetState();
}

class _AnnouncementComposerSheetState extends State<_AnnouncementComposerSheet> {
  late final TextEditingController _title;
  late final TextEditingController _message;
  late final TextEditingController _imageUrl;
  late final TextEditingController _attachmentUrl;
  late String _category;
  late bool _pinned;
  late bool _publishNow;
  DateTime? _scheduledAt;
  bool _saving = false;
  String? _error;

  bool get _canManage => widget.access['canManageAnnouncements'] == true;
  bool get _editing => widget.existing != null;
  String get _existingStatus => widget.existing?['status']?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _title = TextEditingController(text: existing?['title']?.toString() ?? '');
    _message = TextEditingController(text: existing?['message']?.toString() ?? '');
    _imageUrl = TextEditingController(text: existing?['imageUrl']?.toString() ?? '');
    _attachmentUrl = TextEditingController(text: existing?['attachmentUrl']?.toString() ?? '');
    final category = existing?['category']?.toString() ?? 'general';
    _category = announcementCategories.contains(category) ? category : 'general';
    _pinned = existing?['pinned'] == true;
    _publishNow = existing == null || _existingStatus == 'published';
    final scheduled = (existing?['scheduledAt'] as num?)?.toInt();
    _scheduledAt = scheduled != null && scheduled > 0
        ? DateTime.fromMillisecondsSinceEpoch(scheduled)
        : null;
  }

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    _imageUrl.dispose();
    _attachmentUrl.dispose();
    super.dispose();
  }

  Future<void> _pickSchedule() async {
    final now = DateTime.now();
    final base = _scheduledAt ?? now.add(const Duration(hours: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: base.isBefore(now) ? now : base,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null || !mounted) return;
    final chosen = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (chosen.isBefore(DateTime.now())) {
      setState(() => _error = 'Scheduled time must be in the future.');
      return;
    }
    setState(() {
      _scheduledAt = chosen;
      _error = null;
    });
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final message = _message.text.trim();
    if (title.length < 3) {
      setState(() => _error = 'Title must be at least 3 characters.');
      return;
    }
    if (message.isEmpty) {
      setState(() => _error = 'Message is required.');
      return;
    }
    final payload = <String, dynamic>{
      'title': title,
      'message': message,
      'category': _category,
      'imageUrl': _imageUrl.text.trim(),
      'attachmentUrl': _attachmentUrl.text.trim(),
      if (_canManage) 'pinned': _pinned,
      if (_scheduledAt != null) 'scheduledAt': _scheduledAt!.millisecondsSinceEpoch,
    };
    if (_canManage && (!_editing || !['published', 'archived'].contains(_existingStatus))) {
      payload['status'] = _publishNow ? 'published' : 'draft';
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final app = AppScope.of(context);
      if (_editing) {
        await withV1AuthRetry(
          app,
          (token) => widget.api.updateAnnouncement(
            token,
            widget.tournamentId,
            widget.existing!['id'].toString(),
            payload,
          ),
        );
      } else {
        await withV1AuthRetry(
          app,
          (token) => widget.api.createAnnouncement(
            token,
            widget.tournamentId,
            payload,
          ),
        );
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is TournamentApiException
            ? error.message
            : 'Could not save the announcement.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 4, 18, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _editing ? 'Edit announcement' : 'New announcement',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            Text(
              _canManage
                  ? 'Publish now, schedule for later or keep it as a draft.'
                  : 'Your announcement is submitted to the tournament organiser for approval before it is published.',
              style: TextStyle(fontSize: 11.5, height: 1.4, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _message,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Message'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final category in announcementCategories)
                  DropdownMenuItem(
                    value: category,
                    child: Text(announcementCategoryLabel(category)),
                  ),
              ],
              onChanged: (value) => setState(() => _category = value ?? 'general'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _imageUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Image URL (optional)',
                hintText: 'https://…',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _attachmentUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Attachment URL (optional)',
                hintText: 'https://…',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _scheduledAt == null
                        ? 'Publish immediately (or when approved)'
                        : 'Scheduled: ${_dateLabel(_scheduledAt!.millisecondsSinceEpoch)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (_scheduledAt != null)
                  IconButton(
                    tooltip: 'Clear schedule',
                    onPressed: () => setState(() => _scheduledAt = null),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: _saving ? null : _pickSchedule,
                  child: const Text('Schedule'),
                ),
              ],
            ),
            if (_canManage) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _pinned,
                title: const Text('Pin to top', style: TextStyle(fontSize: 12.5)),
                onChanged: (value) => setState(() => _pinned = value),
              ),
              if (!_editing || !['published', 'archived'].contains(_existingStatus))
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _publishNow,
                  title: const Text('Publish immediately', style: TextStyle(fontSize: 12.5)),
                  onChanged: (value) => setState(() => _publishNow = value),
                ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(fontSize: 12, color: AppColors.red)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.red,
                  foregroundColor: Colors.white,
                ),
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving
                      ? 'Saving…'
                      : _canManage
                      ? (_editing ? 'Save changes' : _publishNow ? 'Publish announcement' : 'Save draft')
                      : 'Submit for approval',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* --------------------------------------------------------- invitation accept */

class TournamentInvitationAcceptScreen extends StatefulWidget {
  const TournamentInvitationAcceptScreen({
    super.key,
    required this.inviteToken,
    this.api,
    this.inviteType = 'legacy',
  });

  final String inviteToken;
  final TournamentApi? api;

  /// `team`, `tournament` or `legacy` (`/invite/<token>` fallback).
  final String inviteType;

  @override
  State<TournamentInvitationAcceptScreen> createState() => _TournamentInvitationAcceptScreenState();
}

class _TournamentInvitationAcceptScreenState extends State<TournamentInvitationAcceptScreen> {
  late final TournamentApi _api = widget.api ?? TournamentApi();
  bool _started = false;
  bool _loading = true;
  String? _error;

  /// Used, expired and withdrawn links never work again, so no retry there.
  bool _canRetry = true;
  Map<String, dynamic>? _result;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _accept();
    }
  }

  Future<void> _accept() async {
    final token = AppScope.of(context).session?.token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in to accept this invitation.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final app = AppScope.of(context);
      final result = await withV1AuthRetry(
        app,
        (token) => switch (widget.inviteType) {
          'team' => _api.acceptTeamInvitation(token, widget.inviteToken),
          'tournament' => _api.acceptInvitation(token, widget.inviteToken),
          _ => _api.acceptInvitationLink(token, widget.inviteToken),
        },
      );
      if (result['team'] is Map) {
        // The new team and player show up on the other screens.
        unawaited(TeamAccess.refresh(app.repository.client));
        unawaited(app.repository.refresh());
      }
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _canRetry = !(error is TournamentApiException &&
            const {
              'INVITE_EXPIRED',
              'INVITE_ALREADY_USED',
              'INVITE_INVALID',
              'PLAYER_ALREADY_LINKED',
              'ACCOUNT_ALREADY_LINKED',
              'PLAYER_IN_OTHER_TEAM',
            }.contains(error.code));
        if (error is TournamentApiException) {
          _error = switch (error.code) {
            'INVITE_EXPIRED' => 'This invitation has expired. Ask the organiser for a new one.',
            'INVITE_ALREADY_USED' => 'This invitation has already been accepted.',
            'INVITE_INVALID' => 'This invitation is no longer valid.',
            _ => error.message,
          };
        } else {
          _error = 'Could not accept this invitation.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isTeamInvite =
        widget.inviteType == 'team' || _result?['inviteType'] == 'team';
    final tournament = _result?['tournament'] is Map
        ? Map<String, dynamic>.from(_result!['tournament'] as Map)
        : null;
    final team = _result?['team'] is Map
        ? Map<String, dynamic>.from(_result!['team'] as Map)
        : null;
    final inviteName = isTeamInvite
        ? (team?['name']?.toString() ?? 'the team')
        : (tournament?['name']?.toString() ?? 'the tournament');
    final membershipRole = _result?['membership']?['role']?.toString() ?? 'viewer';
    final player = _result?['player'] is Map
        ? (_result!['player'] as Map)['name']?.toString() ?? ''
        : '';
    return Scaffold(
      appBar: AppBar(
        title: Text(isTeamInvite ? 'Team invitation' : 'Tournament invitation'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _loading
              ? const CircularProgressIndicator()
              : _error != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline_rounded, size: 44, color: scheme.error),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    if (_canRetry)
                      FilledButton(onPressed: _accept, child: const Text('Retry'))
                    else
                      FilledButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: const Text('Close'),
                      ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_rounded, size: 52, color: AppColors.green),
                    const SizedBox(height: 12),
                    Text(
                      player.isEmpty ? 'Invitation accepted' : 'You are registered',
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      player.isNotEmpty
                          ? 'Your account is now linked to $player in $inviteName${tournament == null ? '' : ' for ${tournament['name']}'}.'
                          : '${_result?['alreadyMember'] == true ? 'You are already a member of' : 'You joined'} $inviteName as ${roleLabel(membershipRole)}.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 18),
                    if (tournament != null)
                      FilledButton(
                        onPressed: () {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => TournamentDetailScreen(
                                tournament: Tournament.fromJson(tournament),
                              ),
                            ),
                          );
                        },
                        child: const Text('Open tournament'),
                      )
                    else
                      FilledButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: const Text('Done'),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
