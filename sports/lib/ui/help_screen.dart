import 'package:flutter/material.dart';

import 'dropdown_scroll.dart';
import 'support_sheet.dart';

/// Common questions, and how to reach support.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _faqs = [
    (
      'How do I start scoring?',
      'From the home plus menu choose Start a match, select two teams, add squads and set the overs. Then score each ball from the Scoring tab.',
    ),
    (
      'How do I add my team?',
      'From the home plus menu choose Add team. Give it a name and a city; the captain gets a link with which they join.',
    ),
    (
      'How do I add a player?',
      'Open your team and tap Add player. You can type the name or choose people from your contacts.',
    ),
    (
      'How do I go live?',
      'From the home plus menu choose Go live, then select a mobile phone, a professional camera or a capture device.',
    ),
    (
      'Why is my overlay not updating?',
      'Check that the match id in the overlay URL is the match you are scoring. The scoreboard and ticker refresh over the live connection.',
    ),
    (
      'How do I change the ticker text?',
      'Open the admin panel, go to Tickers, create or edit a line and keep it active. The ticker on your live video shows the same lines.',
    ),
    (
      'Can I score without internet?',
      'ActiScore is built around live sync. If the connection drops, keep the scoring screen open and the app will reconnect.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Help / FAQs')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          for (final (question, answer) in _faqs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ScrollsUpWhenOpened(
                builder: (onExpansionChanged) => ExpansionTile(
                  onExpansionChanged: onExpansionChanged,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(
                    question,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      answer,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            'Still need help?',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          const SupportOptions(),
        ],
      ),
    );
  }
}
