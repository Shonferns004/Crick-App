import test from 'node:test';
import assert from 'node:assert/strict';

import { scoreCandidate, jaccard } from '../src/discovery/scorer.js';
import { DEFAULT_WEIGHTS } from '../src/discovery/scoring_weights.js';

const viewer = (overrides = {}) => ({
  teamIds: new Set(),
  teamNames: new Map(),
  interests: new Set(),
  groupIds: new Set(),
  groupNames: new Map(),
  playerIds: new Set(),
  tournaments: new Set(),
  role: '',
  city: '',
  followingCount: 0,
  locationDiscovery: false,
  ...overrides,
});

const candidate = (overrides = {}) => ({
  teamIds: new Set(),
  teamNames: new Map(),
  interests: new Set(),
  groupIds: new Set(),
  groupNames: new Map(),
  playerIds: new Set(),
  tournaments: new Set(),
  role: '',
  city: '',
  mutualCount: 0,
  followerCount: 0,
  ...overrides,
});

test('jaccard handles empty and overlapping sets', () => {
  assert.equal(jaccard(new Set(), new Set(['a'])), 0);
  assert.equal(jaccard(new Set(['a', 'b']), new Set(['a', 'b'])), 1);
  assert.equal(jaccard(new Set(['a', 'b']), new Set(['a', 'c'])), 1 / 3);
});

test('missing profile signals are renormalized instead of counted as mismatch', () => {
  const result = scoreCandidate({
    viewer: viewer({
      teamIds: new Set(['team-1']),
      teamNames: new Map([['team-1', 'Itna']]),
    }),
    candidate: candidate({
      teamIds: new Set(['team-1']),
      teamNames: new Map([['team-1', 'Itna']]),
      followerCount: 5,
    }),
  });

  assert.equal(result.availableWeight, DEFAULT_WEIGHTS.teams);
  assert.equal(result.score, 1);
  assert.deepEqual(result.reasons, ['Supports Itna']);
});

test('mutual connections normalize against ten people', () => {
  const result = scoreCandidate({
    viewer: viewer({ followingCount: 100 }),
    candidate: candidate({ mutualCount: 8, followerCount: 20 }),
  });

  assert.equal(result.availableWeight, DEFAULT_WEIGHTS.mutual);
  assert.ok(Math.abs(result.score - 0.8) < 0.0001);
  assert.deepEqual(result.reasons, ['Followed by 8 people you follow']);
});

test('no overlapping profile data produces a zero score', () => {
  const result = scoreCandidate({
    viewer: viewer({
      role: 'Batter',
      city: 'Mumbai',
      locationDiscovery: true,
    }),
    candidate: candidate({ role: 'Bowler', city: 'Delhi', followerCount: 2 }),
  });

  assert.equal(result.score, 0);
  assert.equal(result.similarity, 0);
});

test('weights can be overridden for ranking experiments', () => {
  const result = scoreCandidate({
    viewer: viewer({
      teamIds: new Set(['team-1']),
      teamNames: new Map([['team-1', 'Itna']]),
    }),
    candidate: candidate({
      teamIds: new Set(['team-1']),
      teamNames: new Map([['team-1', 'Itna']]),
    }),
    weights: { ...DEFAULT_WEIGHTS, teams: 100, mutual: 0 },
  });

  assert.equal(result.score, 1);
  assert.equal(result.availableWeight, 100);
});
