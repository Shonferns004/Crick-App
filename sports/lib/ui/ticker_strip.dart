import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Admin-managed ticker lines, fetched from `GET /api/tickers`.
/// Cycles one line at a time; hidden entirely when the backend is not set.
class TickerStrip extends StatefulWidget {
  const TickerStrip({super.key});

  @override
  State<TickerStrip> createState() => _TickerStripState();
}

class _TickerStripState extends State<TickerStrip> {
  final _client = ApiClient();
  List<RemoteTicker> _items = [];
  Timer? _rotate;
  Timer? _reload;
  int _index = 0;
  int _seenRevision = -1;

  @override
  void initState() {
    super.initState();
    _load();
    _rotate = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _items.length < 2) return;
      setState(() => _index = (_index + 1) % _items.length);
    });
    _reload = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final revision = AppScope.of(context).backendRevision;
    if (revision != _seenRevision) {
      _seenRevision = revision;
      _load();
    }
  }

  @override
  void dispose() {
    _rotate?.cancel();
    _reload?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    // Fetch both lists together: the live score is merged into the ticker even
    // when the backend only returns admin lines (older deployments).
    final tickersFuture = _client.tickers();
    final liveFuture = _client.live();
    final items = await tickersFuture;
    final live = await liveFuture;
    if (!mounted) return;

    final hasServerLive = items.any((i) => i.id.startsWith('live:'));
    final liveItems = hasServerLive
        ? const <RemoteTicker>[]
        : live
              .take(3)
              .map(
                (m) => RemoteTicker(
                  id: 'live:${m.matchId}',
                  text:
                      '${m.teamA} ${m.runs}/${m.wickets} (${m.overs}) vs ${m.teamB}',
                  kind: 'score',
                ),
              )
              .toList();

    setState(() {
      _items = [...liveItems, ...items];
      if (_index >= _items.length) _index = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final item = _items[_index];
    final accent = switch (item.kind) {
      'score' => AppColors.red,
      'promo' => AppColors.amber,
      _ => AppColors.teal,
    };

    return Container(
      height: 38,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              item.kind == 'score'
                  ? 'SCORE'
                  : (item.kind == 'promo' ? 'OFFER' : 'NEWS'),
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.6,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const PulseDot(size: 5),
          const SizedBox(width: 8),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.08, 0),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Text(
                item.text,
                key: ValueKey(item.id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          if (_items.length > 1)
            Text(
              '${_index + 1}/${_items.length}',
              style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
