import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../state/app_state.dart';
import 'widgets.dart';

class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  final _api = DiscoveryApi();
  List<DiscoveryGroup> _groups = [];
  bool _loading = true;
  String? _error;

  String? get _token => AppScope.of(context).session?.token;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _error == null) _load();
  }

  Future<void> _load() async {
    final token = _token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in required.';
      });
      return;
    }
    try {
      final page = await _api.groups(token);
      if (!mounted) return;
      setState(() {
        _groups = page.items;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is DiscoveryApiException
            ? error.message
            : 'Could not load cricket communities.';
      });
    }
  }

  Future<void> _create() async {
    final name = TextEditingController();
    final description = TextEditingController();
    final city = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create cricket community'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Group name'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: description,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: city,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'City / town'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (name.text.trim().length < 3) return;
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created == true) {
      final token = _token;
      if (token == null) return;
      try {
        final group = await _api.createGroup(
          token,
          name: name.text.trim(),
          description: description.text.trim(),
          city: city.text.trim(),
        );
        if (!mounted) return;
        name.dispose();
        description.dispose();
        city.dispose();
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => GroupDetailScreen(initial: group, token: token),
          ),
        );
        if (mounted) _load();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is DiscoveryApiException
                  ? error.message
                  : 'Could not create the group.',
            ),
          ),
        );
      }
    } else {
      name.dispose();
      description.dispose();
      city.dispose();
    }
  }

  Future<void> _join(DiscoveryGroup group) async {
    final token = _token;
    if (token == null) return;
    try {
      final updated = group.isMember
          ? await _api.group(token, group.id)
          : await _api.joinGroup(token, group.id);
      if (!mounted) return;
      setState(() {
        final index = _groups.indexWhere((item) => item.id == group.id);
        if (index >= 0) _groups[index] = updated;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is DiscoveryApiException
                ? error.message
                : 'Could not update group membership.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cricket communities'),
        actions: [
          IconButton(
            tooltip: 'New community',
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ListView(
              children: [
                const SizedBox(height: 50),
                EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load communities',
                  body: _error!,
                  action: FilledButton.icon(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                      _load();
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                  ),
                ),
              ],
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: _groups.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 50),
                        EmptyState(
                          icon: Icons.groups_outlined,
                          title: 'No cricket communities yet',
                          body: 'Create a community for your club, league or cricket circle.',
                          action: FilledButton.icon(
                            onPressed: _create,
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Create community'),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                      itemCount: _groups.length,
                      itemBuilder: (context, index) {
                        final group = _groups[index];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () async {
                                final token = _token;
                                if (token == null) return;
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => GroupDetailScreen(
                                      initial: group,
                                      token: token,
                                    ),
                                  ),
                                );
                                if (mounted) _load();
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        color: scheme.primary.withValues(
                                          alpha: 0.12,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.groups_rounded,
                                        color: scheme.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            group.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Text(
                                            '${group.memberCount} member${group.memberCount == 1 ? '' : 's'}${group.city.isEmpty ? '' : ' Â· ${group.city}'}',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                          if (group.description.isNotEmpty)
                                            Text(
                                              group.description,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    group.isMember
                                        ? OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(0, 32),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                  ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: null,
                                            child: const Text('Joined'),
                                          )
                                        : FilledButton(
                                            style: FilledButton.styleFrom(
                                              minimumSize: const Size(0, 32),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                  ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () => _join(group),
                                            child: const Text('Join'),
                                          ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}

class GroupDetailScreen extends StatefulWidget {
  const GroupDetailScreen({
    super.key,
    required this.initial,
    required this.token,
  });

  final DiscoveryGroup initial;
  final String? token;

  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen> {
  final _api = DiscoveryApi();
  late DiscoveryGroup _group = widget.initial;
  bool _busy = false;

  Future<void> _toggle() async {
    final token = widget.token;
    if (token == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (_group.isMember) {
        await _api.leaveGroup(token, _group.id);
        final fresh = await _api.group(token, _group.id);
        if (mounted) setState(() => _group = fresh);
      } else {
        final fresh = await _api.joinGroup(token, _group.id);
        if (mounted) setState(() => _group = fresh);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is DiscoveryApiException
                  ? error.message
                  : 'Could not update group membership.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(_group.name)),
      body: RefreshIndicator(
        onRefresh: () async {
          final token = widget.token;
          if (token == null) return;
          try {
            final fresh = await _api.group(token, _group.id);
            if (mounted) setState(() => _group = fresh);
          } catch (_) {}
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.groups_rounded,
                          color: scheme.primary,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _group.name,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${_group.memberCount} member${_group.memberCount == 1 ? '' : 's'}${_group.city.isEmpty ? '' : ' Â· ${_group.city}'}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _group.isMember
                          ? OutlinedButton(
                              onPressed: _busy ? null : _toggle,
                              child: const Text('Leave'),
                            )
                          : FilledButton(
                              onPressed: _busy ? null : _toggle,
                              child: const Text('Join'),
                            ),
                    ],
                  ),
                  if (_group.description.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      _group.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeader(title: 'Members'),
            if (_group.members.isEmpty)
              const EmptyState(
                icon: Icons.people_outline_rounded,
                title: 'No members listed',
                body: 'Join the community to be the first member.',
              )
            else
              for (final member in _group.members)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: scheme.surfaceContainerHigh,
                    child: Text(
                      member.name.isEmpty
                          ? '?'
                          : member.name.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  title: Text(
                    member.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      if (member.groupRole == 'owner') 'Owner',
                      if (member.role.isNotEmpty) member.role,
                      '@${member.username}',
                    ].join(' Â· '),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
