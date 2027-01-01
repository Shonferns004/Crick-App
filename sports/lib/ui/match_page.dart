import 'package:flutter/widgets.dart';

import '../data/models.dart';
import '../data/scoring_lock.dart';
import 'match_center_screen.dart';
import 'scoring_screen.dart';

/// Scoring for the people who may score this match, the scorecard for everyone
/// else. While that is not known yet, the scoring screen asks the server.
Widget matchPage(Match match) =>
    !match.isOver &&
        ScoringLock.mayScore(match.id) != false
    ? ScoringScreen(matchId: match.id)
    : MatchCenterScreen(matchId: match.id);
