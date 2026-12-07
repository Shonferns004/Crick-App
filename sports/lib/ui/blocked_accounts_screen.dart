import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../state/app_state.dart';
import 'widgets.dart';

class BlockedAccountsScreen extends StatefulWidget {
  const BlockedAccountsScreen({super.key});

  @override
  State<BlockedAccountsScreen> createState() => _BlockedAccountsScreenState();
}

class _BlockedAccountsScreenState extends State<BlockedAccountsScreen> {
  final _api = DiscoveryApi();
  List<DiscoveryUser> _blocked = [];
  List<DiscoveryUser> _muted = [];
  bool _loading = true;
  bool _busy = false;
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
      final results = await Future.wait([
        _api.blockedUsers(token),
        _api.mutedUsers(token),
      ]);
      if (!mounted) return;
      setState(() {
        _blocked = results[0];
        _muted = results[1];
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is DiscoveryApiException
            ? error.message
            : 'Could not load blocked accounts.';
      });
    }
  }

  Future<void> _unblock(DiscoveryUser user) async {
    final token = _token;
    if (token == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _api.unblock(token, user.id);
      if (mounted) {
        setState(() => _blocked.removeWhere((item) => item.id == user.id));
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unmute(DiscoveryUser user) async {
    final token = _token;
    if (token == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _api.unmute(token, user.id);
      if (mounted) {
        setState(() => _muted.removeWhere((item) => item.id == user.id));
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error is DiscoveryApiException
              ? error.message
              : 'Could not update this account.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked accounts')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ListView(
              children: [
                const SizedBox(height: 50),
                EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load accounts',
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
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                const SectionHeader(title: 'Blocked'),
                if (_blocked.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Text(
                      'No blocked accounts.',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final user in _blocked)
                    _AccountRow(
                      user: user,
                      actionLabel: 'Unblock',
                      onAction: () => _unblock(user),
                    ),
                const SizedBox(height: 20),
                const SectionHeader(title: 'Muted'),
                if (_muted.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Text(
                      'No muted accounts.',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final user in _muted)
                    _AccountRow(
                      user: user,
                      actionLabel: 'Unmute',
                      onAction: () => _unmute(user),
                    ),
              ],
            ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.user,
    required this.actionLabel,
    required this.onAction,
  });

  final DiscoveryUser user;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: scheme.surfaceContainerHigh,
        child: Text(
          user.name.isEmpty ? '?' : user.name.substring(0, 1).toUpperCase(),
          style: TextStyle(fontWeight: FontWeight.w800, color: scheme.primary),
        ),
      ),
      title: Text(
        user.name,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '@${user.username}',
        style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
      ),
      trailing: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: onAction,
        child: Text(actionLabel),
      ),
    );
  }
}
