import '../data/models.dart';
import 'scoring_engine.dart';

/// Rule-based highlight detection over the ball log.
///
/// This is on-device pattern detection, not a language model: it watches the
/// event stream for the moments a viewer actually clips (boundaries, wickets,
/// milestones, collapses, late surges) and ranks them. The same interface can
/// later be backed by an LLM or a video-clip service without changing the UI.
enum HighlightKind { six, four, wicket, fifty, hundred, collapse, surge }

class MatchHighlight {
  const MatchHighlight({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.over,
    required this.weight,
  });

  final HighlightKind kind;
  final String title;
  final String subtitle;
  final String over;
  final int weight;
}

class HighlightEngine {
  const HighlightEngine();

  List<MatchHighlight> detect({
    required List<BallEvent> events,
    required InningsState state,
    required String Function(String) nameOf,
  }) {
    final out = <MatchHighlight>[];
    var legal = 0;
    final batterRuns = <String, int>{};
    final recentWickets = <int>[];
    final recentRuns = <int>[];
    var surgeFlagged = false;
    var collapseFlagged = false;
    var fiftyFlagged = <String>{};
    var hundredFlagged = <String>{};

    for (final e in events) {
      // Numbered like the commentary: the second ball of a match is 0.2.
      final over = '${legal ~/ 6}.${legal % 6 + 1}';
      if (e.isLegalDelivery) legal++;
      final scored = e.extraType == ExtraType.penalty ? 0 : e.totalRuns;
      recentRuns.add(scored);
      if (recentRuns.length > 12) recentRuns.removeAt(0);

      final batRuns =
          (e.extraType == ExtraType.none || e.extraType == ExtraType.noBall)
          ? e.runsBat
          : 0;
      batterRuns[e.batterId] = (batterRuns[e.batterId] ?? 0) + batRuns;

      if (batRuns == 6) {
        out.add(
          MatchHighlight(
            kind: HighlightKind.six,
            title: 'Six — ${nameOf(e.batterId)}',
            subtitle:
                '${e.totalRuns} off the over, struck clean over the rope.',
            over: over,
            weight: 6,
          ),
        );
      } else if (batRuns == 4) {
        out.add(
          MatchHighlight(
            kind: HighlightKind.four,
            title: 'Boundary — ${nameOf(e.batterId)}',
            subtitle: 'Threaded through the field for four.',
            over: over,
            weight: 3,
          ),
        );
      }

      if (e.countsAsWicket) {
        out.add(
          MatchHighlight(
            kind: HighlightKind.wicket,
            title: 'Wicket — ${nameOf(e.dismissedPlayerId ?? e.batterId)}',
            subtitle:
                '${e.wicketType?.label ?? 'Out'}, bowled by ${nameOf(e.bowlerId)}.',
            over: over,
            weight:
                e.wicketType == WicketType.caught ||
                    e.wicketType == WicketType.bowled
                ? 8
                : 6,
          ),
        );
        recentWickets.add(legal);
        recentWickets.removeWhere((w) => legal - w > 12);
        if (!collapseFlagged && recentWickets.length >= 3) {
          collapseFlagged = true;
          out.add(
            MatchHighlight(
              kind: HighlightKind.collapse,
              title: 'Collapse',
              subtitle:
                  '${recentWickets.length} wickets in 12 balls — the innings is wobbling.',
              over: over,
              weight: 10,
            ),
          );
        }
      }

      final runs = batterRuns[e.batterId] ?? 0;
      if (runs >= 100 && !hundredFlagged.contains(e.batterId)) {
        hundredFlagged.add(e.batterId);
        out.add(
          MatchHighlight(
            kind: HighlightKind.hundred,
            title: 'Hundred — ${nameOf(e.batterId)}',
            subtitle: 'Three figures, off the bat, in this innings.',
            over: over,
            weight: 14,
          ),
        );
      } else if (runs >= 50 &&
          runs < 100 &&
          !fiftyFlagged.contains(e.batterId)) {
        fiftyFlagged.add(e.batterId);
        out.add(
          MatchHighlight(
            kind: HighlightKind.fifty,
            title: 'Fifty — ${nameOf(e.batterId)}',
            subtitle: 'Half-century brought up.',
            over: over,
            weight: 9,
          ),
        );
      }

      if (!surgeFlagged && recentRuns.length == 12) {
        final window = recentRuns.fold<int>(0, (a, b) => a + b);
        if (window >= 22) {
          surgeFlagged = true;
          out.add(
            MatchHighlight(
              kind: HighlightKind.surge,
              title: 'Late surge',
              subtitle: '$window runs off the last 12 balls.',
              over: over,
              weight: 8,
            ),
          );
        }
      }
    }

    if (state.target != null &&
        state.isComplete &&
        state.runs >= state.target!) {
      out.add(
        MatchHighlight(
          kind: HighlightKind.surge,
          title: 'Chase completed',
          subtitle:
              '${state.runs}/${state.wickets} — target of ${state.target} reached.',
          over: state.oversText,
          weight: 15,
        ),
      );
    }

    out.sort((a, b) {
      final byWeight = b.weight.compareTo(a.weight);
      return byWeight != 0 ? byWeight : a.over.compareTo(b.over);
    });
    return out.take(10).toList();
  }
}
