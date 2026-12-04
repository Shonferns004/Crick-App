import 'dart:async';

import 'package:flutter/material.dart';

import '../data/theme_api.dart';
import '../ui/theme.dart';
import 'widgets.dart';

Color _hex(String? value, Color fallback) {
  final raw = (value ?? '').replaceAll('#', '').trim();
  if (raw.length != 6 && raw.length != 8) return fallback;
  final parsed = int.tryParse(raw, radix: 16);
  if (parsed == null) return fallback;
  return Color(raw.length == 6 ? 0xFF000000 | parsed : parsed);
}

const _quickGraphics = {
  'four',
  'six',
  'wicket',
  'fifty',
  'hundred',
  'five_wicket',
  'maiden',
  'scorecard',
  'playing_xi',
  'player_profile',
  'team_comparison',
  'fall_of_wickets',
  'match_summary',
  'match_result',
};

class BroadcastScreen extends StatefulWidget {
  const BroadcastScreen({super.key, required this.matchId});

  final String matchId;

  @override
  State<BroadcastScreen> createState() => _BroadcastScreenState();
}

class _BroadcastScreenState extends State<BroadcastScreen> {
  final _api = ThemeApi();
  List<BroadcastTheme> _themes = [];
  ThemeAssignment? _assignment;
  bool _loading = true;
  bool _busy = false;
  String? _status;
  String? _error;
  Timer? _timer;
  final Set<String> _hidden = {};

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) => _checkStatus());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _checkStatus() async {
    final status = await _api.connectionStatus();
    if (!mounted) return;
    setState(() => _status = status == null ? 'Connected' : status);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final themes = await _api.available();
    final assignment = await _api.assignment(widget.matchId);
    if (!mounted) return;
    setState(() {
      _themes = themes;
      _assignment = assignment;
      _loading = false;
      if (assignment?.components.isNotEmpty ?? false) {
        for (final c in assignment!.components) {
          final cfg = (c['config'] as Map?)?.cast<String, dynamic>() ?? {};
          if (cfg['visible'] == false) _hidden.add(c['key'] as String? ?? '');
        }
      }
    });
    _checkStatus();
  }

  Future<void> _assign(BroadcastTheme theme) async {
    setState(() => _busy = true);
    final ok = await _api.assign(widget.matchId, theme.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      _toast('Could not assign theme. Check the connection.');
      return;
    }
    _toast('${theme.name} is live on the overlay');
    await _load();
  }

  Future<void> _refreshTheme() async {
    setState(() => _busy = true);
    final ok = await _api.refresh(widget.matchId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      _toast('Could not refresh the theme.');
      return;
    }
    _toast('Overlay updated to the latest published version');
    await _load();
  }

  Future<void> _removeTheme() async {
    setState(() => _busy = true);
    final ok = await _api.remove(widget.matchId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      _toast('Could not remove the theme.');
      return;
    }
    _toast('Theme removed — overlay falls back to the classic scorebar');
    await _load();
  }

  Future<void> _toggle(String key, bool visible) async {
    final ok = await _api.graphic(
      widget.matchId,
      key,
      visible ? 'show' : 'hide',
    );
    if (!mounted) return;
    if (!ok) {
      _toast('Could not update the graphic.');
      return;
    }
    setState(() {
      if (visible) {
        _hidden.remove(key);
      } else {
        _hidden.add(key);
      }
    });
  }

  Future<void> _trigger(String key) async {
    final ok = await _api.graphic(widget.matchId, key, 'trigger');
    if (!mounted) return;
    if (!ok) {
      _toast('Could not trigger the graphic.');
      return;
    }
    setState(() => _hidden.remove(key));
    _toast('Graphic triggered on the broadcast');
  }

  Future<void> _dismissAll() async {
    final components = _assignment?.components ?? const [];
    for (final component in components) {
      final key = component['key'] as String? ?? '';
      if (key.isEmpty) continue;
      await _api.graphic(widget.matchId, key, 'hide');
      if (mounted) setState(() => _hidden.add(key));
    }
    if (mounted) _toast('Broadcast graphics dismissed');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final assignment = _assignment;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Broadcast'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Row(
                children: [
                  Icon(
                    _status == 'Connected'
                        ? Icons.cloud_done_rounded
                        : Icons.cloud_off_rounded,
                    size: 16,
                    color: _status == 'Connected'
                        ? AppColors.teal
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _status ?? 'Connecting…',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (_error != null) ...[
                    _ErrorCard(message: _error!, onRetry: _load),
                    const SizedBox(height: 14),
                  ],
                  _AssignmentCard(
                    assignment: assignment,
                    busy: _busy,
                    onRefresh: _refreshTheme,
                    onRemove: _removeTheme,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Themes',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_themes.isEmpty)
                    _ErrorCard(
                      message: 'No published themes found. Publish one in the admin panel.',
                      onRetry: _load,
                    ),
                  for (final theme in _themes) ...[
                    _ThemeTile(
                      theme: theme,
                      selected: assignment?.themeId == theme.id,
                      onTap: _busy ? null : () => _assign(theme),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (assignment != null &&
                      assignment.components.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Graphics',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Show or hide individual graphics on the overlay.',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final component in assignment.components.where(
                          (c) => _quickGraphics.contains(c['key']),
                        ))
                          ActionChip(
                            avatar: const Icon(
                              Icons.play_arrow_rounded,
                              size: 16,
                            ),
                            label: Text(
                              component['name'] as String? ?? 'Graphic',
                            ),
                            onPressed: () =>
                                _trigger(component['key'] as String? ?? ''),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.close_rounded, size: 16),
                          label: const Text('Dismiss all'),
                          onPressed: _dismissAll,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final component in assignment.components)
                      _GraphicTile(
                        name: component['name'] as String? ?? 'Graphic',
                        type: component['type'] as String? ?? '',
                        visible: !_hidden.contains(component['key']),
                        onChanged: (v) =>
                            _toggle(component['key'] as String? ?? '', v),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({
    required this.assignment,
    required this.busy,
    required this.onRefresh,
    required this.onRemove,
  });

  final ThemeAssignment? assignment;
  final bool busy;
  final VoidCallback onRefresh;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (assignment == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.podcasts_rounded, color: scheme.primary, size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    'No theme assigned',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Pick a theme below. The OBS overlay switches to it without a reload.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.podcasts_rounded, color: scheme.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    assignment!.themeName ?? 'Assigned theme',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Pill(
                  text: 'LIVE · v${assignment!.version}',
                  color: AppColors.teal,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final vid = assignment!.versionId ?? '';
                final short = vid.length > 10 ? vid.substring(0, 10) : vid;
                return Text(
                  'Pinned version $short',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : onRefresh,
                  icon: const Icon(Icons.system_update_alt_rounded, size: 17),
                  label: const Text('Use latest'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : onRemove,
                  icon: const Icon(Icons.layers_clear_rounded, size: 17),
                  label: const Text('Remove'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.theme,
    required this.selected,
    required this.onTap,
  });

  final BroadcastTheme theme;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = _hex(theme.tokens['primary'] as String?, scheme.primary);
    final accent = _hex(theme.tokens['accent'] as String?, scheme.primary);
    final panel = _hex(
      theme.tokens['secondary'] as String?,
      scheme.surfaceContainer,
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: panel,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            theme.name,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (selected)
                          Pill(text: 'SELECTED', color: AppColors.teal),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      theme.description.isEmpty
                          ? theme.category
                          : theme.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'v${theme.version} · ${theme.category}',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.chevron_right_rounded,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GraphicTile extends StatelessWidget {
  const _GraphicTile({
    required this.name,
    required this.type,
    required this.visible,
    required this.onChanged,
  });

  final String name;
  final String type;
  final bool visible;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: SwitchListTile(
        value: visible,
        onChanged: onChanged,
        title: Text(
          name,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          type,
          style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
        ),
        dense: true,
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.wifi_off_rounded, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: const TextStyle(fontSize: 12)),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
