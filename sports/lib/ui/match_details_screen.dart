import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/match_api.dart';
import '../data/match_ids.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'city_picker_screen.dart';
import 'scoring_screen.dart';
import 'squad_sheet.dart';
import 'staggered.dart';
import 'start_match_shared.dart';

class MatchDetailsScreen extends StatefulWidget {
  const MatchDetailsScreen({
    super.key,
    required this.draft,
    this.staggered = false,
    this.onBack,
    this.embedded = false,
    this.showTeamHeader = true,
  });

  final StartMatchDraft draft;
  final bool staggered;
  final VoidCallback? onBack;
  final bool embedded;
  final bool showTeamHeader;

  @override
  State<MatchDetailsScreen> createState() => _MatchDetailsScreenState();
}

class _MatchDetailsScreenState extends State<MatchDetailsScreen> {
  StartMatchDraft get _draft => widget.draft;

  late final TextEditingController _oversCtrl = TextEditingController(
    text: '${_draft.overs}',
  );
  late final TextEditingController _oversPerBowlerCtrl = TextEditingController(
    text: '${_draft.oversPerBowler}',
  );
  late final TextEditingController _groundCtrl = TextEditingController(
    text: _draft.ground,
  );

  bool _started = false;
  bool _loading = true;
  bool _creating = false;
  bool _isPro = false;
  bool _overlayLoading = false;
  List<RemoteOverlayPackage> _overlayPackages = const [];
  List<RemoteOfficial> _officials = const [];
  bool _officialsLoaded = false;
  bool _officialsLoading = false;
  Future<bool>? _officialsFuture;
  final Map<String, RemoteOfficial> _pickedOfficials = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void dispose() {
    _oversCtrl.dispose();
    _oversPerBowlerCtrl.dispose();
    _groundCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    if (_draft.teamA != null) {
      await _draft.refreshSquad(repo, _draft.teamA!);
    }
    if (_draft.teamB != null) {
      await _draft.refreshSquad(repo, _draft.teamB!);
    }
    if (!mounted) return;

    final isPro = AppScope.of(context).isPro;
    if (isPro && _draft.overlaySlug.isEmpty) {
      _draft.overlaySlug = 'builtin';
      _draft.overlayName = 'ActiScore built-in';
    }

    if (!mounted) return;
    setState(() {
      _isPro = isPro;
      _overlayLoading = isPro;
      _loading = false;
    });
    if (_draft.officials.isNotEmpty) {
      unawaited(_ensureOfficialsLoaded());
    }
    if (!isPro) return;

    final packages = (await ApiClient().overlayPackages())
        .where((pkg) => pkg.graphics.isNotEmpty)
        .toList();
    if (!mounted) return;
    setState(() {
      _overlayPackages = packages;
      _overlayLoading = false;
      if (_draft.overlaySlug != 'builtin' &&
          packages.every((pkg) => pkg.slug != _draft.overlaySlug)) {
        _draft.overlaySlug = 'builtin';
        _draft.overlayName = 'ActiScore built-in';
      }
    });
  }

  Future<void> _editSquad(Team team) async {
    await editSquad(context, _draft, team);
    if (mounted) setState(() {});
  }

  Future<void> _pickCity() async {
    final city = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => CityPickerScreen(selected: _draft.city),
      ),
    );
    if (city != null && mounted) setState(() => _draft.city = city);
  }

  Future<bool> _ensureOfficialsLoaded() {
    if (_officialsLoaded) return Future.value(true);
    return _officialsFuture ??= _loadOfficials();
  }

  Future<bool> _loadOfficials() async {
    setState(() => _officialsLoading = true);
    final officials = await ApiClient().officials();
    if (!mounted) return false;
    setState(() {
      final merged = <String, RemoteOfficial>{
        for (final official in _officials) official.id: official,
        for (final official in officials) official.id: official,
      };
      _officials = merged.values.toList();
      _officialsLoaded = true;
      _officialsLoading = false;
      _officialsFuture = null;
    });
    return true;
  }

  RemoteOfficial? _officialFor(MatchOfficialRole role) {
    final officialId = _draft.officials[role.code];
    if (officialId == null || officialId.isEmpty) return null;
    final picked = _pickedOfficials[role.code];
    if (picked?.id == officialId) return picked;
    for (final official in _officials) {
      if (official.id == officialId) return official;
    }
    return RemoteOfficial(
      id: officialId,
      name: 'Official selected',
      phone: '',
      role: role.code,
    );
  }

  Future<void> _pickOfficial(MatchOfficialRole role) async {
    await _ensureOfficialsLoaded();
    if (!mounted) return;
    final current = _officialFor(role);
    final result = await showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: flowSurface,
      builder: (sheetContext) => FlowTheme(
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.68,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select ${role.label}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'The selected official will get the match details on WhatsApp.',
                        style: TextStyle(fontSize: 11.5, color: flowMuted),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _officials.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(26),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.badge_outlined,
                                  size: 36,
                                  color: flowMuted,
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'No officials yet',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Add the first official and they will be saved for future matches.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: flowMuted,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: () =>
                                      Navigator.of(sheetContext)
                                          .pop(const _AddOfficialRequest()),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: const Text('Add official'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          itemCount: _officials.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final official = _officials[index];
                            final selected = current?.id == official.id;
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                radius: 19,
                                backgroundColor: flowSurfaceHigh,
                                child: Text(
                                  official.name.isEmpty
                                      ? '?'
                                      : official.name
                                            .substring(0, 1)
                                            .toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              title: Text(
                                official.name,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${MatchOfficialRole.fromCode(official.role).label} · ${official.phone}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: flowMuted,
                                ),
                              ),
                              trailing: selected
                                  ? const Icon(
                                      Icons.check_circle_rounded,
                                      color: flowTeal,
                                      size: 21,
                                    )
                                  : null,
                              onTap: () =>
                                  Navigator.of(sheetContext).pop(official),
                            );
                          },
                        ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextButton.icon(
                    onPressed: () =>
                        Navigator.of(sheetContext)
                            .pop(const _AddOfficialRequest()),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                    label: const Text('Add new official'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (result is _AddOfficialRequest) {
      await _addOfficial(role);
    } else if (result is RemoteOfficial) {
      setState(() {
        _draft.officials[role.code] = result.id;
        _pickedOfficials[role.code] = result;
      });
    }
  }

  Future<void> _addOfficial([MatchOfficialRole? initialRole]) async {
    final result =
        await showModalBottomSheet<
          ({String name, String phone, MatchOfficialRole role})
        >(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          backgroundColor: flowSurface,
          builder: (_) => FlowTheme(
            child: _OfficialFormSheet(
              defaultRole: initialRole ?? MatchOfficialRole.umpire,
            ),
          ),
        );
    if (result == null || !mounted) return;
    final created = await ApiClient().createOfficial(
      name: result.name,
      phone: result.phone,
      role: result.role.code,
    );
    if (!mounted) return;
    if (created == null) {
      _snack('Could not save the official. Check your connection.');
      return;
    }
    setState(() {
      _officials = [
        created,
        ..._officials.where((official) => official.id != created.id),
      ];
      _officialsLoaded = true;
      _draft.officials[result.role.code] = created.id;
      _pickedOfficials[result.role.code] = created;
    });
    _snack('${created.name} added as ${result.role.label}');
  }

  Widget _officialsCard() {
    return Container(
      decoration: BoxDecoration(
        color: flowSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: flowLine),
      ),
      child: Column(
        children: [
          if (_officialsLoading)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: flowTeal,
                    ),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Loading officials…',
                    style: TextStyle(fontSize: 11, color: flowMuted),
                  ),
                ],
              ),
            ),
          for (var i = 0; i < MatchOfficialRole.values.length; i++) ...[
            _OfficialRoleRow(
              role: MatchOfficialRole.values[i],
              official: _officialFor(MatchOfficialRole.values[i]),
              onTap: () => _pickOfficial(MatchOfficialRole.values[i]),
              onClear: () => setState(() {
                _draft.officials.remove(MatchOfficialRole.values[i].code);
                _pickedOfficials.remove(MatchOfficialRole.values[i].code);
              }),
            ),
            if (i != MatchOfficialRole.values.length - 1)
              const Divider(height: 1),
          ],
          const Divider(height: 1),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 12, 2),
              child: TextButton.icon(
                onPressed: () => _addOfficial(),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                label: const Text('Add new official'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _draft.scheduledAt,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
      builder: flowChildTheme,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_draft.scheduledAt),
      builder: flowChildTheme,
    );
    if (time == null || !mounted) return;
    setState(() {
      _draft.scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  void _syncOvers(String value) {
    final overs = int.tryParse(value);
    if (overs == null || overs < 1 || overs > 90) return;
    setState(() {
      _draft.overs = overs;
      if (_draft.oversPerBowler > overs) {
        _draft.oversPerBowler = overs;
        _oversPerBowlerCtrl.text = '$overs';
      }
      if (_draft.powerPlay > overs) _draft.powerPlay = overs;
    });
  }

  void _syncOversPerBowler(String value) {
    final valueInt = int.tryParse(value);
    if (valueInt == null || valueInt < 1) return;
    setState(() {
      _draft.oversPerBowler = valueInt.clamp(1, _draft.overs);
      if (_draft.oversPerBowler.toString() != value) {
        _oversPerBowlerCtrl.text = '${_draft.oversPerBowler}';
      }
    });
  }

  Future<void> _editPowerPlay() async {
    var value = _draft.powerPlay;
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: flowSurface,
      builder: (sheetContext) => FlowTheme(
        child: StatefulBuilder(
          builder: (context, setSheet) => SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Power Play',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Overs in the first fielding restriction.',
                    style: TextStyle(fontSize: 12, color: flowMuted),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      _StepperButton(
                        icon: Icons.remove_rounded,
                        onTap: value > 1 ? () => setSheet(() => value--) : null,
                      ),
                      Expanded(
                        child: Text(
                          '$value overs',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      _StepperButton(
                        icon: Icons.add_rounded,
                        onTap: value < _draft.overs
                            ? () => setSheet(() => value++)
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(value),
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _draft.powerPlay = result);
    }
  }

  Future<void> _showPreferences() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: flowSurface,
      builder: (sheetContext) => FlowTheme(
        child: StatefulBuilder(
          builder: (context, setSheet) => SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Match preferences',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'These settings are applied when you start scoring.',
                    style: TextStyle(fontSize: 12, color: flowMuted),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _draft.wagonWheel,
                    onChanged: (value) {
                      setSheet(() => _draft.wagonWheel = value);
                      setState(() {});
                    },
                    title: const Text(
                      'Wagon wheel',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Show wagon wheel for 1s, 2s and 3s',
                      style: TextStyle(fontSize: 11, color: flowMuted),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _nextToss() async {
    if (!_draft.canStart) {
      _snack('Pick at least two players in each squad first.');
      return;
    }
    final result = await showModalBottomSheet<_TossResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: flowSurface,
      builder: (_) => FlowTheme(child: _TossSheet(draft: _draft)),
    );
    if (result == null || !mounted) return;
    await _create(
      startNow: true,
      tossWinnerId: result.winnerId,
      decision: result.decision,
    );
  }

  Future<void> _schedule() async {
    if (!_draft.canStart) {
      _snack('Pick at least two players in each squad first.');
      return;
    }
    await _create(
      startNow: false,
      tossWinnerId: _draft.tossWinnerId ?? _draft.teamA!.id,
      decision: _draft.tossDecision,
    );
  }

  Future<void> _create({
    required bool startNow,
    required String tossWinnerId,
    required TossDecision decision,
  }) async {
    if (_creating) return;
    setState(() => _creating = true);

    final repo = AppScope.of(context).repository;
    final ground = _groundCtrl.text.trim();
    _draft.ground = ground;
    final venue = [
      ground,
      _draft.city,
    ].where((part) => part.trim().isNotEmpty).join(', ');

    final existingMatches = await repo.getMatches();
    final match = Match(
      id: newMatchId(
        taken: {for (final existing in existingMatches) existing.id},
      ),
      teamAId: _draft.teamA!.id,
      teamBId: _draft.teamB!.id,
      overs: _draft.overs,
      tossWinnerId: tossWinnerId,
      tossDecision: decision,
      venue: venue,
      tournament:
          _draft.tournamentName ??
          (_draft.mode == StartMatchMode.tournament
              ? 'ActiScore League'
              : 'Individual Matches'),
      overlaySlug: _draft.overlaySlug,
      overlayName: _draft.overlayName,
      createdAt: startNow ? DateTime.now() : _draft.scheduledAt,
    );

    try {
      await repo.upsertMatch(match);
      final players = <MatchPlayer>[];
      for (final team in [_draft.teamA!, _draft.teamB!]) {
        final ids = _draft.selectedIds(team);
        for (var i = 0; i < ids.length; i++) {
          players.add(
            MatchPlayer(
              matchId: match.id,
              teamId: team.id,
              playerId: ids[i],
              battingOrder: i,
            ),
          );
        }
      }
      await repo.setMatchPlayers(match.id, players);

      final saved = await MatchApi(repo).push(match.id);
      if (!mounted) return;
      if (!saved) {
        setState(() => _creating = false);
        _snack('Cannot save the match online. Check your connection.');
        return;
      }

      final officialSelections = <Map<String, Object?>>[];
      for (final role in MatchOfficialRole.values) {
        final officialId = _draft.officials[role.code];
        if (officialId != null && officialId.isNotEmpty) {
          officialSelections.add({'officialId': officialId, 'role': role.code});
        }
      }
      if (officialSelections.isNotEmpty) {
        final assigner = AppScope.of(context).userName;
        final officialsOk = await ApiClient().assignMatchOfficials(
          matchId: match.id,
          officials: officialSelections,
          assigner: assigner,
        );
        if (!mounted) return;
        if (!officialsOk) {
          _snack(
            'Match saved, but the WhatsApp messages for officials could not be queued.',
          );
        }
      }

      if (startNow) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => ScoringScreen(matchId: match.id)),
          (route) => route.isFirst,
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => FlowTheme(
            child: AlertDialog(
              title: const Text('Match scheduled'),
              content: Text(
                '${_draft.teamA!.name} vs ${_draft.teamB!.name}\n'
                '${flowDateLabel(_draft.scheduledAt)}\n'
                '${venue.isEmpty ? 'Ground to be confirmed' : venue}',
                style: const TextStyle(fontSize: 13, height: 1.5),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
          ),
        );
        if (!mounted) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      _snack(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _section(int index, Widget child) {
    if (!widget.staggered) return child;
    return StaggeredEntrance(index: index, child: child);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return FlowTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(22),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: flowTeal,
                    ),
                  ),
                ),
              )
            else
              _detailsList(),
            _bottomActions(),
          ],
        ),
      );
    }
    return FlowTheme(
      child: Scaffold(
        appBar: FlowAppBar(
          title: 'Start a match',
          onBack: widget.onBack,
          actions: [
            FlowCircleButton(
              icon: Icons.settings_outlined,
              tooltip: 'Match preferences',
              onTap: _showPreferences,
            ),
          ],
        ),
        body: _loading
            ? const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: flowTeal,
                  ),
                ),
              )
            : _detailsList(),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton(
                    onPressed: _creating ? null : _schedule,
                    child: const Text(
                      'Schedule match',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: _creating ? null : _nextToss,
                    child: _creating
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Next (toss)',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomActions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 50,
              child: OutlinedButton(
                onPressed: _creating ? null : _schedule,
                child: const Text(
                  'Schedule match',
                  maxLines: 1,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: _creating ? null : _nextToss,
                child: _creating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Next (toss)',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailsList() {
    return ListView(
      shrinkWrap: widget.embedded,
      physics: widget.embedded ? const NeverScrollableScrollPhysics() : null,
      padding: widget.embedded
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(16, 4, 16, 22),
      children: [
        if (widget.showTeamHeader) _section(0, _teamHeader()),
        const SizedBox(height: 22),
        _section(
          1,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FlowSectionTitle('Match officials'),
              const SizedBox(height: 4),
              const Text(
                'Selected officials get a WhatsApp message with the match details.',
                style: TextStyle(fontSize: 11, color: flowMuted),
              ),
              const SizedBox(height: 10),
              _officialsCard(),
            ],
          ),
        ),
        const SizedBox(height: 26),
        _section(
          2,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FlowSectionTitle('Match type'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final format in MatchFormat.values)
                    FlowChoiceChip(
                      label: format.label,
                      selected: _draft.format == format,
                      onTap: () => setState(() => _draft.format = format),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        _section(
          3,
          Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: FlowUnderlineField(
                      label: 'No. of overs*',
                      controller: _oversCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: _syncOvers,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FlowUnderlineField(
                      label: 'Overs per bowler',
                      controller: _oversPerBowlerCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: _syncOversPerBowler,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _editPowerPlay,
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  label: Text('Power Play (${_draft.powerPlay} ov)'),
                ),
              ),
              const SizedBox(height: 4),
              FlowUnderlineTap(
                label: 'City / town*',
                value: _draft.city,
                showChevron: true,
                onTap: _pickCity,
              ),
              const SizedBox(height: 12),
              FlowUnderlineField(
                label: 'Ground*',
                controller: _groundCtrl,
                hint: 'Enter ground name',
                onChanged: (value) => _draft.ground = value,
              ),
              const SizedBox(height: 14),
              FlowUnderlineTap(
                label: 'Date and time',
                value: flowDateLabel(_draft.scheduledAt),
                onTap: _pickDateTime,
              ),
              const SizedBox(height: 24),
              const FlowSectionTitle('Ball type'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ball in BallType.values)
                    FlowChoiceChip(
                      label: ball.label,
                      selected: _draft.ballType == ball,
                      onTap: () => setState(() => _draft.ballType = ball),
                      leading: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: ball.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              if (_isPro) ...[
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Expanded(child: FlowSectionTitle('Overlay theme')),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: flowTeal.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'PRO',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: flowTeal,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'The OBS operator will receive only the selected theme link.',
                  style: TextStyle(fontSize: 11, color: flowMuted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FlowChoiceChip(
                      label: 'ActiScore built-in',
                      selected: _draft.overlaySlug == 'builtin',
                      onTap: () => setState(() {
                        _draft.overlaySlug = 'builtin';
                        _draft.overlayName = 'ActiScore built-in';
                      }),
                    ),
                    for (final pkg in _overlayPackages)
                      FlowChoiceChip(
                        label: pkg.name,
                        selected: _draft.overlaySlug == pkg.slug,
                        onTap: () => setState(() {
                          _draft.overlaySlug = pkg.slug;
                          _draft.overlayName = pkg.name;
                        }),
                      ),
                  ],
                ),
                if (_overlayLoading) ...[
                  const SizedBox(height: 10),
                  const Row(
                    children: [
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: flowTeal,
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Loading overlay themes…',
                        style: TextStyle(fontSize: 11, color: flowMuted),
                      ),
                    ],
                  ),
                ] else if (_overlayPackages.isEmpty) ...[
                  const SizedBox(height: 10),
                  const FlowNotice(
                    text:
                        'No custom overlay themes are published yet. '
                        'The built-in overlay will be used.',
                  ),
                ],
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Wagon wheel',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Show wagon wheel for 1s, 2s and 3s',
                          style: TextStyle(fontSize: 11, color: flowMuted),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _draft.wagonWheel,
                    onChanged: (value) =>
                        setState(() => _draft.wagonWheel = value),
                  ),
                ],
              ),
              if (!_draft.canStart) ...[
                const SizedBox(height: 16),
                const FlowNotice(
                  text:
                      'Each team needs at least two selected players before '
                      'you can start. Tap a Squad button to fix it.',
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _teamHeader() {
    return Row(
      children: [
        Expanded(
          child: _TeamHeaderTeam(
            team: _draft.teamA,
            count: _draft.selectedCount(_draft.teamA),
            onTap: _draft.teamA == null
                ? null
                : () => _editSquad(_draft.teamA!),
          ),
        ),
        const SizedBox(width: 8),
        const FlowVsBadge(size: 46),
        const SizedBox(width: 8),
        Expanded(
          child: _TeamHeaderTeam(
            team: _draft.teamB,
            count: _draft.selectedCount(_draft.teamB),
            onTap: _draft.teamB == null
                ? null
                : () => _editSquad(_draft.teamB!),
          ),
        ),
      ],
    );
  }
}

class _TeamHeaderTeam extends StatelessWidget {
  const _TeamHeaderTeam({
    required this.team,
    required this.count,
    required this.onTap,
  });

  final Team? team;
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FlowTeamAvatar(team: team, size: 76, onTap: onTap),
        const SizedBox(height: 7),
        Text(
          team?.name ?? 'Select team',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 30,
          child: FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(
              team == null
                  ? 'Select'
                  : (count == 0 ? 'Select squad' : 'Squad ($count)'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}

class _AddOfficialRequest {
  const _AddOfficialRequest();
}

class _OfficialRoleRow extends StatelessWidget {
  const _OfficialRoleRow({
    required this.role,
    required this.official,
    required this.onTap,
    required this.onClear,
  });

  final MatchOfficialRole role;
  final RemoteOfficial? official;
  final VoidCallback onTap;
  final VoidCallback onClear;

  IconData get _icon => switch (role) {
    MatchOfficialRole.scorer => Icons.scoreboard_outlined,
    MatchOfficialRole.umpire => Icons.sports_rounded,
    MatchOfficialRole.referee => Icons.gavel_rounded,
    MatchOfficialRole.commentator => Icons.mic_none_rounded,
    MatchOfficialRole.streamOperator => Icons.videocam_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: flowSurfaceHigh,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(_icon, size: 18, color: flowMuted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      role.label,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      official?.name ?? 'Select official',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: official == null
                            ? FontWeight.w400
                            : FontWeight.w600,
                        color: official == null ? flowMuted : flowTeal,
                      ),
                    ),
                  ],
                ),
              ),
              if (official != null)
                IconButton(
                  tooltip: 'Clear ${role.label}',
                  onPressed: onClear,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: flowMuted,
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: flowMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfficialFormSheet extends StatefulWidget {
  const _OfficialFormSheet({required this.defaultRole});

  final MatchOfficialRole defaultRole;

  @override
  State<_OfficialFormSheet> createState() => _OfficialFormSheetState();
}

class _OfficialFormSheetState extends State<_OfficialFormSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  late MatchOfficialRole _role = widget.defaultRole;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty || phone.isEmpty) return;
    Navigator.of(context).pop((name: name, phone: phone, role: _role));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 2,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Add official',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Saved once and available for every upcoming match.',
            style: TextStyle(fontSize: 12, color: flowMuted),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Official name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'WhatsApp number',
              hintText: '919876543210',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<MatchOfficialRole>(
            initialValue: _role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: MatchOfficialRole.values
                .map(
                  (role) =>
                      DropdownMenuItem(value: role, child: Text(role.label)),
                )
                .toList(),
            onChanged: (value) => setState(() => _role = value ?? _role),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _name.text.trim().isEmpty || _phone.text.trim().isEmpty
                ? null
                : _save,
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
            label: const Text('Add official'),
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: flowSurfaceHigh,
      shape: const CircleBorder(side: BorderSide(color: flowLine)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            icon,
            size: 20,
            color: onTap == null ? flowMuted.withValues(alpha: 0.4) : flowText,
          ),
        ),
      ),
    );
  }
}

class _TossResult {
  const _TossResult(this.winnerId, this.decision);

  final String winnerId;
  final TossDecision decision;
}

class _TossSheet extends StatefulWidget {
  const _TossSheet({required this.draft});

  final StartMatchDraft draft;

  @override
  State<_TossSheet> createState() => _TossSheetState();
}

class _TossSheetState extends State<_TossSheet> {
  late String _winnerId = widget.draft.tossWinnerId ?? widget.draft.teamA!.id;
  late TossDecision _decision = widget.draft.tossDecision;

  @override
  Widget build(BuildContext context) {
    final teamA = widget.draft.teamA!;
    final teamB = widget.draft.teamB!;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Toss',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'Who won the toss and what did they choose?',
              style: TextStyle(fontSize: 12, color: flowMuted),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _TossTeamCard(
                    team: teamA,
                    selected: _winnerId == teamA.id,
                    onTap: () => setState(() => _winnerId = teamA.id),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TossTeamCard(
                    team: teamB,
                    selected: _winnerId == teamB.id,
                    onTap: () => setState(() => _winnerId = teamB.id),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Text(
              'Chose to',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FlowChoiceChip(
                    label: 'Bat first',
                    selected: _decision == TossDecision.bat,
                    onTap: () => setState(() => _decision = TossDecision.bat),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FlowChoiceChip(
                    label: 'Bowl first',
                    selected: _decision == TossDecision.bowl,
                    onTap: () => setState(() => _decision = TossDecision.bowl),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                onPressed: () {
                  widget.draft.tossWinnerId = _winnerId;
                  widget.draft.tossDecision = _decision;
                  Navigator.of(context).pop(_TossResult(_winnerId, _decision));
                },
                child: const Text('Start scoring'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TossTeamCard extends StatelessWidget {
  const _TossTeamCard({
    required this.team,
    required this.selected,
    required this.onTap,
  });

  final Team team;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? flowTeal.withValues(alpha: 0.10) : flowSurface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: selected ? flowTeal : flowLine,
            width: selected ? 1.3 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FlowTeamAvatar(team: team, size: 44),
            const SizedBox(height: 7),
            Text(
              team.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: selected ? flowTeal : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? flowTeal : flowMuted,
                  width: 1.3,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
