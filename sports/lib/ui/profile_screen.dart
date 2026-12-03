import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _editName(BuildContext context) async {
    final state = AppScope.of(context);
    final controller = TextEditingController(text: state.userName);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Display name'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    if (name != null) await state.setUserName(name);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              leading: CircleAvatar(
                radius: 26,
                backgroundColor: scheme.primaryContainer,
                child: Text(state.userName.isEmpty ? '?' : state.userName.substring(0, 1).toUpperCase(),
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: scheme.onPrimaryContainer)),
              ),
              title: Text(state.userName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              subtitle: Text(state.isPro ? 'Pro member' : 'Free player', style: const TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _editName(context),
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeader(title: 'Membership'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  value: state.isPro,
                  onChanged: (v) => state.setPro(v),
                  secondary: Icon(Icons.workspace_premium, color: scheme.secondary),
                  title: const Text('Pro mode'),
                  subtitle: const Text('Local toggle for now â€” unlocks the Pro UI, no payment attached.'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeader(title: 'Themes'),
          SizedBox(
            height: 118,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: AppThemeVariant.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final v = AppThemeVariant.values[i];
                final selected = state.themeVariant == v;
                return GestureDetector(
                  onTap: () => state.setThemeVariant(v),
                  child: Container(
                    width: 104,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: v.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? v.seed : Theme.of(context).colorScheme.outlineVariant,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(width: 14, height: 14, decoration: BoxDecoration(color: v.seed, shape: BoxShape.circle)),
                            const Spacer(),
                            if (selected) Icon(Icons.check_circle_rounded, size: 15, color: v.seed),
                          ],
                        ),
                        const Spacer(),
                        Container(
                          height: 8,
                          width: 52,
                          decoration: BoxDecoration(color: v.seed.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(3)),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          height: 6,
                          width: 34,
                          decoration: BoxDecoration(color: v.seed.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(3)),
                        ),
                        const Spacer(),
                        Text(v.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: v.seed,
                            )),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeader(title: 'Mode'),
          Card(
            child: Column(
              children: [
                RadioListTile<ThemeMode>(
                  value: ThemeMode.system,
                  groupValue: state.themeMode,
                  onChanged: (v) => state.setThemeMode(v!),
                  title: const Text('System'),
                ),
                RadioListTile<ThemeMode>(
                  value: ThemeMode.light,
                  groupValue: state.themeMode,
                  onChanged: (v) => state.setThemeMode(v!),
                  title: const Text('Light'),
                ),
                RadioListTile<ThemeMode>(
                  value: ThemeMode.dark,
                  groupValue: state.themeMode,
                  onChanged: (v) => state.setThemeMode(v!),
                  title: const Text('Dark'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeader(title: 'Backend'),
          const _BackendCard(),
          const SizedBox(height: 22),
          const SectionHeader(title: 'Data'),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.phone_android),
                  title: Text('Stored on this device'),
                  subtitle: Text('Every match, team and ball lives in a local SQLite database. No account, no server, works offline.',
                      style: TextStyle(fontSize: 12)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.info_outline, color: scheme.onSurfaceVariant),
                  title: const Text('Version'),
                  subtitle: const Text('1.0.0 (local build)'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          Center(
            child: Text('Built for scoring at the ground, not in a boardroom.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}

class _BackendCard extends StatefulWidget {
  const _BackendCard();

  @override
  State<_BackendCard> createState() => _BackendCardState();
}

class _BackendCardState extends State<_BackendCard> {
  final _client = ApiClient();
  String? _base;
  String? _error;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final error = await _client.test();
    final base = await _client.baseUrl();
    if (!mounted) return;
    setState(() {
      _error = error;
      _base = base;
      _checking = false;
    });
    AppScope.of(context).bumpBackend();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final online = _error == null && _base != null;
    return Card(
      child: ListTile(
        leading: Icon(
          online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
          color: online ? AppColors.green : scheme.onSurfaceVariant,
        ),
        title: Text(
          _checking ? 'Checking server…' : (online ? 'Server connected' : 'Server offline'),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          _checking
              ? 'Live scores and tickers load automatically.'
              : (online
                  ? 'Built in: $_base'
                  : 'Using offline mode. Start the backend and tap refresh.'),
          style: const TextStyle(fontSize: 11.5),
        ),
        trailing: IconButton(
          tooltip: 'Check again',
          onPressed: _checking ? null : _check,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ),
    );
  }
}
