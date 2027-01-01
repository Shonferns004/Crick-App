import 'dart:async';

import 'package:flutter/material.dart';

import '../data/friendly_error.dart';
import '../state/app_state.dart';
import 'scoring_screen.dart';
import 'start_match_shared.dart';

/// Opened by the QR code of a scorer: this phone goes on with the match.
class ScorerInviteScreen extends StatefulWidget {
  const ScorerInviteScreen({
    super.key,
    required this.matchId,
    required this.code,
  });

  final String matchId;
  final String code;

  @override
  State<ScorerInviteScreen> createState() => _ScorerInviteScreenState();
}

class _ScorerInviteScreenState extends State<ScorerInviteScreen> {
  bool _started = false;
  bool _accepted = false;
  String _wrong = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_accept());
  }

  Future<void> _accept() async {
    final client = AppScope.of(context).repository.client;
    try {
      await client.v1('POST', '/matches/${widget.matchId}/scorer-code/accept', {
        'code': widget.code,
      });
      if (mounted) setState(() => _accepted = true);
    } catch (error) {
      if (mounted) setState(() => _wrong = friendlyError(error));
    }
  }

  @override
  Widget build(BuildContext context) => _accepted
      ? ScoringScreen(matchId: widget.matchId, takeOver: true)
      : FlowTheme(
          child: Scaffold(
            appBar: const FlowAppBar(title: 'Change scorer'),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: _wrong.isEmpty
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.qr_code_2_rounded,
                            size: 46,
                            color: flowMuted,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _wrong,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 15, height: 1.4),
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: () {
                              setState(() => _wrong = '');
                              unawaited(_accept());
                            },
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        );
}
