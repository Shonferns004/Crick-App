import { DEFAULT_WEIGHTS } from './scoring_weights.js';

export const jaccard = (a, b) => {
  if (!a?.size || !b?.size) return 0;
  let intersection = 0;
  for (const value of a) if (b.has(value)) intersection += 1;
  const union = a.size + b.size - intersection;
  return union === 0 ? 0 : intersection / union;
};

const sharedIds = (a, b) => {
  const out = [];
  for (const value of a || []) if (b?.has(value)) out.push(value);
  return out;
};

export function scoreCandidate({
  viewer,
  candidate,
  weights = DEFAULT_WEIGHTS,
}) {
  const viewerTeams = viewer.teamIds ?? new Set();
  const candidateTeams = candidate.teamIds ?? new Set();
  const viewerInterests = viewer.interests ?? new Set();
  const candidateInterests = candidate.interests ?? new Set();
  const viewerGroups = viewer.groupIds ?? new Set();
  const candidateGroups = candidate.groupIds ?? new Set();
  const viewerPlayers = viewer.playerIds ?? new Set();
  const candidatePlayers = candidate.playerIds ?? new Set();
  const viewerTournaments = viewer.tournaments ?? new Set();
  const candidateTournaments = candidate.tournaments ?? new Set();

  const mutual = Number(candidate.mutualCount || 0);
  const values = {
    teams: jaccard(viewerTeams, candidateTeams),
    mutual: Math.min(mutual / 10, 1),
    interests: jaccard(viewerInterests, candidateInterests),
    groups: jaccard(viewerGroups, candidateGroups),
    players: jaccard(viewerPlayers, candidatePlayers),
    tournaments: jaccard(viewerTournaments, candidateTournaments),
    role:
      viewer.role && candidate.role && viewer.role === candidate.role ? 1 : 0,
    city:
      viewer.locationDiscovery &&
      viewer.city &&
      candidate.city &&
      viewer.city.toLowerCase() === candidate.city.toLowerCase()
        ? 1
        : 0,
  };

  const available = {
    teams: viewerTeams.size > 0 && candidateTeams.size > 0,
    mutual: Number(viewer.followingCount || 0) > 0 && Number(candidate.followerCount || 0) > 0,
    interests: viewerInterests.size > 0 && candidateInterests.size > 0,
    groups: viewerGroups.size > 0 && candidateGroups.size > 0,
    players: viewerPlayers.size > 0 && candidatePlayers.size > 0,
    tournaments: viewerTournaments.size > 0 && candidateTournaments.size > 0,
    role: Boolean(viewer.role && candidate.role),
    city: Boolean(viewer.locationDiscovery && viewer.city && candidate.city),
  };

  let availableWeight = 0;
  let weighted = 0;
  for (const key of Object.keys(weights)) {
    if (!available[key]) continue;
    const weight = Number(weights[key] || 0);
    if (weight <= 0) continue;
    availableWeight += weight;
    weighted += weight * values[key];
  }
  const score = availableWeight > 0 ? weighted / availableWeight : 0;

  const sharedTeams = sharedIds(viewerTeams, candidateTeams);
  const sharedInterests = sharedIds(viewerInterests, candidateInterests);
  const sharedGroups = sharedIds(viewerGroups, candidateGroups);
  const sharedPlayers = sharedIds(viewerPlayers, candidatePlayers);
  const sharedTournaments = sharedIds(viewerTournaments, candidateTournaments);

  const reasons = [];
  if (mutual > 0) {
    reasons.push(
      `Followed by ${mutual === 1 ? '1 person' : `${mutual} people`} you follow`,
    );
  }
  if (sharedTeams.length > 0) {
    const names = sharedTeams
      .map((id) => candidate.teamNames?.get(id) ?? viewer.teamNames?.get(id))
      .filter(Boolean);
    reasons.push(
      names.length
        ? `Supports ${names[0]}`
        : 'Shares your favourite cricket team',
    );
  }
  if (sharedInterests.length > 0) {
    reasons.push('Shares your cricket interests');
  }
  if (sharedGroups.length > 0) {
    reasons.push('Member of your cricket community');
  }
  if (sharedTournaments.length > 0) {
    reasons.push(`Interested in ${sharedTournaments[0]}`);
  }
  if (sharedPlayers.length > 0) {
    reasons.push('Follows players you like');
  }
  if (available.role && values.role === 1) {
    reasons.push('Plays the same role');
  }
  if (values.city === 1) {
    reasons.push(`Plays cricket in ${candidate.city}`);
  }

  return {
    score,
    similarity: Math.round(score * 100),
    availableWeight,
    signals: values,
    reasons: reasons.slice(0, 3),
  };
}
