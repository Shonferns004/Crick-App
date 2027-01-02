import 'dart:async';

import 'package:actiscore/data/fixture.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournament_collab_screens.dart';
import 'package:actiscore/ui/tournament_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _access({
  String role = 'owner',
  bool owner = true,
  bool manageMembers = true,
  bool manageRegistrations = true,
  bool manageAnnouncements = true,
  bool approveAnnouncements = true,
  bool submitAnnouncements = true,
}) => {
  'role': role,
  'owner': owner,
  'authenticated': true,
  'permissions': role == 'owner'
      ? [
          'manage_tournament',
          'manage_members',
          'manage_registrations',
          'manage_teams',
          'manage_fixtures',
          'manage_rules',
          'manage_announcements',
          'approve_announcements',
          'submit_announcements',
          'score_matches',
        ]
      : [
          if (submitAnnouncements) 'submit_announcements',
        ],
  'canManageMembers': manageMembers,
  'canManageRegistrations': manageRegistrations,
  'canManageAnnouncements': manageAnnouncements,
  'canApproveAnnouncements': approveAnnouncements,
  'canSubmitAnnouncements': submitAnnouncements,
  'canManageFixtures': role == 'owner',
  'canManageRules': role == 'owner',
  'canScoreMatches': role == 'scorer',
};

class FakeCollabApi extends TournamentApi {
  FakeCollabApi({
    required this.accessMap,
    List<Map<String, dynamic>>? announcements,
    List<Map<String, dynamic>>? members,
    List<Map<String, dynamic>>? invitations,
    List<Map<String, dynamic>>? registrations,
  }) : announcementsList = announcements ?? [],
       membersList = members ?? [],
       invitationsList = invitations ?? [],
       registrationsList = registrations ?? [];

  Map<String, dynamic> accessMap;
  final List<Map<String, dynamic>> announcementsList;
  final List<Map<String, dynamic>> membersList;
  final List<Map<String, dynamic>> invitationsList;
  final List<Map<String, dynamic>> registrationsList;
  final List<Map<String, dynamic>> approvedTeamsList = [];

  final List<String> approved = [];
  final List<String> published = [];
  final List<String> rejected = [];
  final List<String> revokedInvites = [];
  final List<Map<String, dynamic>> createdAnnouncements = [];
  final List<Map<String, dynamic>> updatedAnnouncements = [];
  final List<Map<String, dynamic>> invitePayloads = [];
  final List<Map<String, dynamic>> memberUpdates = [];
  final List<Map<String, dynamic>> reviewCalls = [];

  /// Holds the server's answer back, by registration id.
  final Map<String, Completer<void>> slowReviews = {};
  final List<String> deleted = [];

  @override
  Future<Tournament> get(String token, String id) async => Tournament.fromJson({
    'id': id,
    'name': 'Collab Cup',
    'city': 'Pune',
    'ground': 'Oval',
    'category': 'OPEN',
    'ballType': 'Tennis',
    'pitchType': 'Turf',
    'state': 'published',
    'registrationState': 'open',
    'registrationOpen': true,
    'capacity': 8,
    'approvedCount': 0,
    'teamTarget': 8,
  });

  @override
  Future<FixtureList> fixtures(String id) async => const FixtureList();

  @override
  Future<Map<String, dynamic>> access({String? token, required String id}) async => accessMap;

  @override
  Future<List<Map<String, dynamic>>> announcements({String? token, required String id}) async =>
      announcementsList.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Future<({List<Map<String, dynamic>> items, List<String> permissionKeys})> members(
    String token,
    String id,
  ) async => (
    items: membersList.map((e) => Map<String, dynamic>.from(e)).toList(),
    permissionKeys: tournamentPermissionKeys,
  );

  @override
  Future<List<Map<String, dynamic>>> invitations(String token, String id) async =>
      invitationsList.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Future<List<Map<String, dynamic>>> registrations(String token, String id) async =>
      registrationsList.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Future<List<Map<String, dynamic>>> approvedTeams(String id) async =>
      approvedTeamsList.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Future<List<Map<String, dynamic>>> myRegistrations(String token, String id) async => const [];

  @override
  Future<Map<String, dynamic>> approveAnnouncement(String token, String id, String announcementId) async {
    approved.add(announcementId);
    final item = announcementsList.firstWhere((a) => a['id'] == announcementId);
    item['status'] = 'approved';
    return Map<String, dynamic>.from(item);
  }

  @override
  Future<Map<String, dynamic>> rejectAnnouncement(
    String token,
    String id,
    String announcementId,
    String reason,
  ) async {
    rejected.add(announcementId);
    final item = announcementsList.firstWhere((a) => a['id'] == announcementId);
    item['status'] = 'rejected';
    item['rejectionReason'] = reason;
    return Map<String, dynamic>.from(item);
  }

  @override
  Future<Map<String, dynamic>> publishAnnouncement(String token, String id, String announcementId) async {
    published.add(announcementId);
    final item = announcementsList.firstWhere((a) => a['id'] == announcementId);
    item['status'] = 'published';
    item['publishedAt'] = DateTime.now().millisecondsSinceEpoch;
    return Map<String, dynamic>.from(item);
  }

  @override
  Future<Map<String, dynamic>> createAnnouncement(
    String token,
    String id,
    Map<String, dynamic> payload,
  ) async {
    createdAnnouncements.add(Map<String, dynamic>.from(payload));
    final item = <String, dynamic>{
      'id': 'ann_new_${announcementsList.length + 1}',
      'title': payload['title'],
      'message': payload['message'],
      'category': payload['category'] ?? 'general',
      'status': payload['status'] ?? 'pending_approval',
      'pinned': payload['pinned'] == true,
      'createdBy': 'u1',
      'createdByName': 'Asha',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    };
    announcementsList.insert(0, item);
    return item;
  }

  @override
  Future<Map<String, dynamic>> updateAnnouncement(
    String token,
    String id,
    String announcementId,
    Map<String, dynamic> payload,
  ) async {
    updatedAnnouncements.add({'id': announcementId, ...payload});
    final item = announcementsList.firstWhere((a) => a['id'] == announcementId);
    item.addAll(payload);
    if (payload['status'] == 'archived') item['status'] = 'archived';
    return Map<String, dynamic>.from(item);
  }

  @override
  Future<void> deleteAnnouncement(String token, String id, String announcementId) async {
    deleted.add(announcementId);
    announcementsList.removeWhere((a) => a['id'] == announcementId);
  }

  @override
  Future<Map<String, dynamic>> invite(String token, String id, Map<String, dynamic> payload) async {
    invitePayloads.add(Map<String, dynamic>.from(payload));
    return {
      'id': 'inv_new',
      'role': payload['role'],
      'status': 'pending',
      'inviteUrl': 'https://ticker.acticossportsandevents.com/invite/tok_1234567890123456',
    };
  }

  @override
  Future<void> revokeInvitation(String token, String id, String invitationId) async {
    revokedInvites.add(invitationId);
    invitationsList.removeWhere((i) => i['id'] == invitationId);
  }

  @override
  Future<Map<String, dynamic>> updateMember(
    String token,
    String id,
    String memberId,
    Map<String, dynamic> payload,
  ) async {
    memberUpdates.add({'id': memberId, ...payload});
    final member = membersList.firstWhere((m) => m['id'] == memberId);
    member.addAll(payload);
    return Map<String, dynamic>.from(member);
  }

  @override
  Future<void> removeMember(String token, String id, String memberId) async {
    membersList.removeWhere((m) => m['id'] == memberId);
  }

  @override
  Future<Map<String, dynamic>> reviewRegistration(
    String token,
    String id,
    String registrationId, {
    String? status,
    String? feeStatus,
    String? note,
  }) async {
    reviewCalls.add({
      'id': registrationId,
      if (status != null) 'status': status,
      if (feeStatus != null) 'feeStatus': feeStatus,
      if (note != null) 'note': note,
    });
    await slowReviews[registrationId]?.future;
    final reg = registrationsList.firstWhere((r) => r['id'] == registrationId);
    if (status != null) reg['status'] = status;
    if (feeStatus != null) reg['feeStatus'] = feeStatus;
    if (note != null) reg['note'] = note;
    if (status == 'approved' && !approvedTeamsList.any((e) => e['registrationId'] == registrationId)) {
      approvedTeamsList.add({
        'registrationId': registrationId,
        'team': Map<String, dynamic>.from(reg['team'] as Map? ?? {'id': reg['teamId'], 'name': 'Team'}),
        'roster': (reg['roster'] as List?) ?? const [],
      });
    }
    return Map<String, dynamic>.from(reg);
  }
}

Future<AppState> loggedInState({String token = 'access_1'}) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(CricketRepository());
  await state.load();
  await state.signInWithV1(
    V1Session(
      accessToken: token,
      refreshToken: 'refresh_1',
      expiresIn: 900,
      user: const V1User(
        id: 'u1',
        name: 'Asha',
        phoneE164: '+919876543210',
        onboardingCompleted: true,
      ),
    ),
  );
  return state;
}

Widget wrap(AppState state, Widget child) => AppScope(
  state: state,
  child: MaterialApp(theme: AppTheme.build(), home: child),
);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i += 1) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

final _tournament = Tournament.fromJson({
  'id': 'trn_1',
  'name': 'Collab Cup',
  'city': 'Pune',
  'ground': 'Oval',
  'category': 'OPEN',
  'ballType': 'Tennis',
  'pitchType': 'Turf',
  'state': 'published',
  'registrationState': 'open',
  'registrationOpen': true,
  'capacity': 8,
  'teamTarget': 8,
});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('approving one team leaves the other teams free', (tester) async {
    final state = await loggedInState();
    Map<String, dynamic> entry(int n, String name) => {
      'id': 'reg_$n',
      'teamId': 't$n',
      'team': {'id': 't$n', 'name': name, 'shortName': 'T$n'},
      'status': 'submitted',
      'feeStatus': 'unpaid',
      'roster': [
        {'playerId': 'p$n', 'name': 'Player $n', 'role': 'batter'},
      ],
    };
    final api = FakeCollabApi(
      accessMap: _access(),
      registrations: [entry(1, 'Tigers'), entry(2, 'Lions')],
    );
    api.slowReviews['reg_1'] = Completer<void>();
    api.slowReviews['reg_2'] = Completer<void>();
    await tester.binding.setSurfaceSize(const Size(390, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      wrap(
        state,
        TournamentDetailScreen(
          tournament: _tournament,
          api: api,
          initialTab: 'Registrations',
        ),
      ),
    );
    await settle(tester);
    final approve = find.widgetWithText(FilledButton, 'Approve');
    bool enabled(int n) =>
        tester.widget<FilledButton>(approve.at(n)).onPressed != null;

    await tester.tap(approve.at(0));
    await settle(tester);
    expect(enabled(0), isFalse);
    expect(enabled(1), isTrue);

    // The second team can be approved while the first is still being saved.
    await tester.tap(approve.at(1));
    await settle(tester);
    expect(api.reviewCalls, hasLength(2));
    api.slowReviews['reg_2']!.complete();
    await settle(tester);
    expect(find.text('APPROVED'), findsOneWidget);
    api.slowReviews['reg_1']!.complete();
    await settle(tester);
    expect(find.text('APPROVED'), findsNWidgets(2));
  });

  testWidgets('a new entry opens on Registrations and shows approval at once', (tester) async {
    final state = await loggedInState();
    final api = FakeCollabApi(
      accessMap: _access(),
      registrations: [
        {
          'id': 'reg_1',
          'teamId': 't1',
          'team': {'id': 't1', 'name': 'Alpha XI', 'shortName': 'ALP'},
          'status': 'submitted',
          'feeStatus': 'unpaid',
          'roster': [
            {'playerId': 'p1', 'name': 'Asha One', 'role': 'batter'},
          ],
        },
      ],
    );
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      wrap(
        state,
        TournamentDetailScreen(
          tournament: _tournament,
          api: api,
          initialTab: 'Registrations',
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Registration requests'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await settle(tester);
    expect(find.text('APPROVED'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
  });

  testWidgets('owner sees role-aware menu, announcements tab and can approve + publish', (tester) async {
    final state = await loggedInState();
    final api = FakeCollabApi(
      accessMap: _access(),
      announcements: [
        {
          'id': 'ann_pending',
          'title': 'Schedule update for semi-final',
          'message': 'The semi-final starts at 3 PM.',
          'category': 'schedule_change',
          'status': 'pending_approval',
          'pinned': false,
          'createdBy': 'u_captain',
          'createdByName': 'Bob Captain',
          'createdAt': 1800000000000,
        },
      ],
      members: [
        {'id': 'm1', 'userId': 'u1', 'name': 'Asha', 'role': 'owner', 'permissions': [], 'status': 'active'},
      ],
      registrations: [
        {
          'id': 'reg_1',
          'teamId': 't1',
          'team': {'id': 't1', 'name': 'Bravo XI', 'shortName': 'BRV'},
          'status': 'submitted',
          'feeStatus': 'unpaid',
          'roster': [
            {'playerId': 'p1', 'name': 'Asha One', 'role': 'batter'},
          ],
        },
      ],
    );
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      wrap(state, TournamentDetailScreen(tournament: _tournament, api: api)),
    );
    await settle(tester);

    // Role-aware owner menu.
    await tester.tap(find.byTooltip('Manage tournament'));
    await tester.pumpAndSettle();
    for (final label in [
      'Manage Tournament',
      'Manage Members',
      'Registration Requests',
      'Announcements',
      'Invite Officials',
      'Tournament Settings',
      'Share Tournament',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    Navigator.of(tester.element(find.text('Manage Tournament').last)).pop();
    await tester.pumpAndSettle();

    expect(find.text('Create schedule'), findsOneWidget);
    // Tabs for owner include Members and Registrations.
    expect(find.text('Announcements'), findsWidgets);
    expect(find.text('Members'), findsOneWidget);
    expect(find.text('Registrations'), findsOneWidget);

    // Announcements tab -> approve pending.
    await tester.ensureVisible(find.text('Announcements').first);
    await tester.tap(find.text('Announcements').first);
    await settle(tester);
    expect(find.text('Schedule update for semi-final'), findsWidgets);
    expect(find.text('PENDING APPROVAL'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Approve'));
    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await settle(tester);
    expect(api.approved, ['ann_pending']);
    expect(find.text('APPROVED'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Publish'));
    await tester.tap(find.widgetWithText(FilledButton, 'Publish'));
    await settle(tester);
    expect(api.published, ['ann_pending']);
    expect(find.text('PUBLISHED'), findsOneWidget);

    // Registrations tab -> owner approves registration.
    await tester.ensureVisible(find.text('Registrations').first);
    await tester.tap(find.text('Registrations').first);
    await settle(tester);
    expect(find.text('Bravo XI'), findsWidgets);
    expect(find.text('NEW'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Approve').first);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').first);
    await settle(tester);
    expect(api.reviewCalls.length, 1);
    expect(api.reviewCalls.first['id'], 'reg_1');
    expect(api.reviewCalls.first['status'], 'approved');
    expect(find.text('APPROVED'), findsOneWidget);
  });

  testWidgets('viewer only sees public info and share, no manager tabs/actions', (tester) async {
    final state = await loggedInState();
    final api = FakeCollabApi(
      accessMap: _access(
        role: 'viewer',
        owner: false,
        manageMembers: false,
        manageRegistrations: false,
        manageAnnouncements: false,
        approveAnnouncements: false,
        submitAnnouncements: false,
      ),
      announcements: [
        {
          'id': 'ann_pub',
          'title': 'Final match tomorrow',
          'message': 'Final starts 10 AM',
          'category': 'match_update',
          'status': 'published',
          'pinned': true,
          'createdBy': 'u1',
          'createdByName': 'Asha',
          'publishedAt': 1800000000000,
        },
      ],
    );
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      wrap(state, TournamentDetailScreen(tournament: _tournament, api: api)),
    );
    await settle(tester);

    await tester.tap(find.byTooltip('Manage tournament'));
    await tester.pumpAndSettle();
    expect(find.text('Share Tournament'), findsOneWidget);
    expect(find.text('Manage Members'), findsNothing);
    expect(find.text('Registration Requests'), findsNothing);
    expect(find.text('Manage Tournament'), findsNothing);
    Navigator.of(tester.element(find.text('Share Tournament'))).pop();
    await tester.pumpAndSettle();

    expect(find.text('Members'), findsNothing);
    expect(find.text('Registrations'), findsNothing);
    await tester.ensureVisible(find.text('Announcements').first);
    await tester.tap(find.text('Announcements').first);
    await settle(tester);
    expect(find.text('Final match tomorrow'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Approve'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Publish'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('captain can submit an announcement for approval and it is sent without publish status', (tester) async {
    final state = await loggedInState();
    final api = FakeCollabApi(
      accessMap: _access(
        role: 'captain',
        owner: false,
        manageMembers: false,
        manageRegistrations: false,
        manageAnnouncements: false,
        approveAnnouncements: false,
        submitAnnouncements: true,
      ),
    );
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      wrap(state, TournamentDetailScreen(tournament: _tournament, api: api)),
    );
    await settle(tester);

    await tester.tap(find.byTooltip('Manage tournament'));
    await tester.pumpAndSettle();
    for (final label in [
      'Register Team',
      'Manage My Team',
      'Add Players',
      'My Registration',
      'Submit Announcement',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('Manage Members'), findsNothing);
    expect(find.text('Manage Tournament'), findsNothing);
    await tester.ensureVisible(find.text('Submit Announcement').last);
    await tester.tap(find.text('Submit Announcement').last);
    await tester.pumpAndSettle();

    expect(find.text('New announcement'), findsOneWidget);
    expect(find.text('Submit for approval'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Team arrival time');
    await tester.enterText(find.widgetWithText(TextField, 'Message'), 'Please reach the ground by 8 AM.');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Submit for approval'));
    await tester.tap(find.widgetWithText(FilledButton, 'Submit for approval'));
    await settle(tester);

    expect(api.createdAnnouncements.length, 1);
    final payload = api.createdAnnouncements.first;
    expect(payload['title'], 'Team arrival time');
    expect(payload['message'], 'Please reach the ground by 8 AM.');
    expect(payload.containsKey('status'), isFalse);
    expect(payload.containsKey('pinned'), isFalse);
  });

  testWidgets('owner invites a co-organizer with only the selected granular permission', (tester) async {
    final state = await loggedInState();
    final api = FakeCollabApi(
      accessMap: _access(),
      members: [
        {'id': 'm1', 'userId': 'u1', 'name': 'Asha', 'role': 'owner', 'permissions': [], 'status': 'active'},
      ],
      invitations: [
        {
          'id': 'inv_old',
          'invitedUserName': 'Dave Viewer',
          'role': 'viewer',
          'status': 'pending',
          'expiresAt': 1900000000000,
        },
      ],
    );
    await tester.binding.setSurfaceSize(const Size(390, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      wrap(
        state,
        TournamentMembersScreen(
          tournamentId: 'trn_1',
          tournamentName: 'Collab Cup',
          api: api,
          token: 'access_1',
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('OWNER'), findsOneWidget);
    expect(find.text('Dave Viewer'), findsOneWidget);

    await tester.tap(find.byTooltip('Invite member'));
    await tester.pumpAndSettle();
    expect(find.text('Invite member'), findsWidgets);
    await tester.enterText(
      find.widgetWithText(TextField, 'Phone / username / email'),
      '9876543212',
    );
    await tester.ensureVisible(find.text('Review registrations'));
    await tester.tap(find.text('Review registrations'));
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Create invitation'));
    await tester.tap(find.widgetWithText(FilledButton, 'Create invitation'));
    await settle(tester);

    expect(api.invitePayloads.length, 1);
    final payload = api.invitePayloads.first;
    expect(payload['role'], 'co_organizer');
    expect(payload['phone'], '9876543212');
    expect(payload['permissions'], ['manage_registrations']);
    expect(find.text('Invitation created'), findsOneWidget);
    expect(find.textContaining('/invite/tok_'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await settle(tester);

    // Revoke pending invitation.
    await tester.tap(find.byTooltip('Revoke invitation'));
    await settle(tester);
    expect(api.revokedInvites, ['inv_old']);
  });

  testWidgets('invalid/expired invitation shows clear error', (tester) async {
    final state = await loggedInState();
    final api = _ExpiredInviteApi();
    await tester.pumpWidget(
      wrap(
        state,
        TournamentInvitationAcceptScreen(inviteToken: 'expired_token_123456', api: api),
      ),
    );
    await settle(tester);
    expect(
      find.text('This invitation has expired. Ask the organiser for a new one.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('team invitation deep link accepts independently from tournament invitation', (tester) async {
    final state = await loggedInState();
    await tester.pumpWidget(
      wrap(
        state,
        TournamentInvitationAcceptScreen(
          inviteToken: 'team_token_1234567890',
          inviteType: 'team',
          api: _TeamInviteApi(),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Team invitation'), findsOneWidget);
    expect(find.text('Invitation accepted'), findsOneWidget);
    expect(find.textContaining('Alpha XI'), findsOneWidget);
    expect(find.textContaining('Captain'), findsOneWidget);
  });
}

class _ExpiredInviteApi extends TournamentApi {
  @override
  Future<Map<String, dynamic>> acceptInvitationLink(String token, String inviteToken) async {
    throw const TournamentApiException(
      'This invitation has expired',
      410,
      'INVITE_EXPIRED',
    );
  }

  @override
  Future<Map<String, dynamic>> acceptInvitation(String token, String inviteToken) async {
    throw const TournamentApiException(
      'This invitation has expired',
      410,
      'INVITE_EXPIRED',
    );
  }
}

class _TeamInviteApi extends TournamentApi {
  @override
  Future<Map<String, dynamic>> acceptTeamInvitation(String token, String inviteToken) async {
    return {
      'inviteType': 'team',
      'team': {'id': 't1', 'name': 'Alpha XI', 'shortName': 'ALP'},
      'membership': {'id': 'tm1', 'role': 'captain', 'state': 'active'},
      'alreadyMember': false,
    };
  }
}
