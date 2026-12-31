import { Router } from 'express';

import { requireAdmin, requireAuth } from './auth.js';
import { many, newId, now, one, q } from './db.js';
import { computeMatchMvp } from './mvp.js';
import { loadMvpConfig } from './mvp_config.js';

export const badgeApi = Router();

const h = (fn) => (req, res, next) =>
  Promise.resolve(fn(req, res, next)).catch(next);

const METRICS = new Set([
  'runs',
  'balls',
  'sr',
  'fours',
  'sixes',
  'wickets',
  'economy',
  'dots',
  'maidens',
  'catches',
  'mvp',
  'potm',
  'fifties',
  'hundreds',
  'wins',
  'matches',
]);

const OPS = new Set(['>=', '>', '<=', '<', '==']);

const asNumber = (value) => {
  const number = Number(value);
  return Number.isFinite(number) ? number : 0;
};

export function normaliseRule(input) {
  const rule = input && typeof input === 'object' ? input : {};
  return {
    metric: METRICS.has(String(rule.metric)) ? String(rule.metric) : 'runs',
    op: OPS.has(String(rule.op)) ? String(rule.op) : '>=',
    value: asNumber(rule.value),
    scope: rule.scope === 'career' ? 'career' : 'match',
    matchType: rule.matchType ? String(rule.matchType) : '',
    role: rule.role ? String(rule.role) : '',
  };
}

export function ruleMatches(rule, stats) {
  const raw = stats?.[rule.metric];
  if (raw === undefined || raw === null) return false;
  const value = asNumber(raw);
  switch (rule.op) {
    case '>':
      return value > rule.value;
    case '<=':
      return value <= rule.value;
    case '<':
      return value < rule.value;
    case '==':
      return value === rule.value;
    default:
      return value >= rule.value;
  }
}

const publicBadge = (row) => ({
  id: row.id,
  name: row.name,
  description: row.description || '',
  icon: row.icon || '🏅',
  imageUrl: row.image_url || '',
  color: row.color || '#E8A317',
  rule: row.rule_json || {},
  active: row.active !== false,
  createdAt: Number(row.created_at || 0),
});

const notifying = async (playerId, badge, matchId) => {
  const link = await one(
    'SELECT user_id FROM cricket_profiles WHERE player_id = $1 LIMIT 1',
    [playerId],
  );
  if (!link?.user_id) return;
  await q(
    `INSERT INTO notifications (id, user_id, actor_id, type, entity_id, is_read, created_at)
     SELECT $1,$2,NULL,'badge',$3,0,$4::bigint
      WHERE COALESCE((SELECT in_app = 1 AND COALESCE((categories->>'badges')::boolean, TRUE)
                        FROM user_notification_preferences WHERE user_id = $2), TRUE)`,
    [newId('ntf_'), link.user_id, badge.id, now()],
  );
};

async function awardBadges(ruleScope, badge, playerId, stats, matchId) {
  if (!ruleMatches(badge.rule_json || {}, stats)) return false;
  const inserted = await q(
    `INSERT INTO badge_awards (id, badge_id, player_id, match_id, earned_at, context_json)
     VALUES ($1,$2,$3,$4,$5,$6::jsonb)
     ON CONFLICT (badge_id, player_id, match_id) DO NOTHING
     RETURNING id`,
    [
      newId('bga_'),
      badge.id,
      playerId,
      ruleScope === 'career' ? '' : matchId,
      now(),
      JSON.stringify(stats),
    ],
  );
  if (inserted.rowCount > 0) {
    await notifying(playerId, badge, matchId);
    return true;
  }
  return false;
}

/** Computes awards and match-scope badges for one completed match. */
export async function awardMatch(matchId, options = {}) {
  const match = await one('SELECT * FROM matches WHERE id = $1', [matchId]);
  if (!match) return { awards: 0, badges: 0 };
  const innings = await many(
    'SELECT * FROM innings WHERE match_id = $1 ORDER BY number',
    [match.id],
  );
  if (!innings.length) return { awards: 0, badges: 0 };
  const ids = innings.map((inn) => inn.id);
  const events = await many(
    'SELECT * FROM ball_events WHERE innings_id = ANY($1::text[]) AND voided_at IS NULL ORDER BY innings_id, seq',
    [ids],
  );
  const matchPlayers = await many(
    'SELECT player_id, team_id, batting_order FROM match_players WHERE match_id = $1',
    [match.id],
  );
  const playerIds = [
    ...new Set([
      ...matchPlayers.map((entry) => entry.player_id),
      ...events.flatMap((event) => [
        event.batter_id,
        event.bowler_id,
        event.non_striker_id,
        event.fielder_id,
        event.dismissed_player_id,
      ]),
    ]),
  ].filter(Boolean);
  const players = playerIds.length
    ? await many('SELECT id, name, role FROM players WHERE id = ANY($1::text[])', [
        playerIds,
      ])
    : [];
  const eventsByInnings = {};
  for (const event of events) {
    (eventsByInnings[event.innings_id] ||= []).push(event);
  }
  const config = options.config || (await loadMvpConfig());
  const mvp = computeMatchMvp({
    match,
    innings,
    eventsByInnings,
    players,
    matchPlayers,
    config,
  });

  let awards = 0;
  const saveAward = async (award, player) => {
    if (!player) return;
    await q(
      `INSERT INTO match_awards (match_id, award, player_id, points, created_at)
       VALUES ($1,$2,$3,$4,$5)
       ON CONFLICT (match_id, award) DO UPDATE
         SET player_id = EXCLUDED.player_id, points = EXCLUDED.points`,
      [match.id, award, player.playerId, player.total, now()],
    );
    awards += 1;
  };
  await saveAward('potm', mvp.playerOfMatch);
  await saveAward(
    'best_batter',
    [...mvp.players].sort((a, b) => b.batting - a.batting)[0],
  );
  await saveAward(
    'best_bowler',
    [...mvp.players].sort((a, b) => b.bowling - a.bowling)[0],
  );
  await saveAward('fighter', mvp.fighterOfMatch);

  const winners = new Set(
    matchPlayers
      .filter((entry) => entry.team_id === mvp.winnerTeamId)
      .map((entry) => entry.player_id),
  );
  const badges = await many('SELECT * FROM badges WHERE active = TRUE');
  const roleById = new Map(players.map((player) => [player.id, player.role]));
  let badgeCount = 0;
  for (const badge of badges) {
    const rule = normaliseRule(badge.rule_json);
    if (rule.scope !== 'match') continue;
    if (rule.role && rule.role !== 'any') {
      // Role filters use the player's own role label.
    }
    for (const player of mvp.players) {
      if (rule.role && rule.role !== 'any') {
        const role = roleById.get(player.playerId) || '';
        if (role.toLowerCase() !== rule.role.toLowerCase()) continue;
      }
      const stats = {
        ...player,
        potm:
          mvp.playerOfMatch?.playerId === player.playerId
            ? 1
            : 0,
        wins: winners.has(player.playerId) ? 1 : 0,
        matches: 1,
        sr: player.balls ? (player.runs / player.balls) * 100 : 0,
        economy:
          player.ballsBowled > 0
            ? player.runsConceded / (player.ballsBowled / 6)
            : 0,
      };
      if (await awardBadges('match', badge, player.playerId, stats, match.id)) {
        badgeCount += 1;
      }
    }
  }

  return { awards, badges: badgeCount, mvp };
}

/** Recomputes every completed match, awards match + career badges. */
export async function recalculateEverything() {
  const config = await loadMvpConfig();
  const matches = await many(
    "SELECT id FROM matches WHERE status = 'completed' ORDER BY created_at",
  );
  const career = new Map();
  let awards = 0;
  let badges = 0;
  for (const match of matches) {
    const result = await awardMatch(match.id, { config });
    awards += result.awards;
    badges += result.badges;
    for (const player of result.mvp?.players || []) {
      const entry = career.get(player.playerId) || {
        playerId: player.playerId,
        matches: 0,
        runs: 0,
        balls: 0,
        fours: 0,
        sixes: 0,
        wickets: 0,
        catches: 0,
        mvp: 0,
        potm: 0,
        fifties: 0,
        hundreds: 0,
        wins: 0,
        economy: 0,
        dots: 0,
        maidens: 0,
        sr: 0,
      };
      entry.matches += 1;
      entry.runs += player.runs;
      entry.balls += player.balls;
      entry.fours += player.fours;
      entry.sixes += player.sixes;
      entry.wickets += player.wickets;
      entry.catches += player.catches;
      entry.mvp += player.total;
      entry.fifties += player.fifties;
      entry.hundreds += player.hundreds;
      entry.dots += player.dots;
      entry.maidens += player.maidens;
      entry.economy += player.runsConceded || 0;
      if (result.mvp.playerOfMatch?.playerId === player.playerId) entry.potm += 1;
      career.set(player.playerId, entry);
    }
  }

  const badgesList = await many('SELECT * FROM badges WHERE active = TRUE');
  for (const badge of badgesList) {
    const rule = normaliseRule(badge.rule_json);
    if (rule.scope !== 'career') continue;
    for (const stats of career.values()) {
      if (await awardBadges('career', badge, stats.playerId, stats, '')) {
        badges += 1;
      }
    }
  }

  return { matches: matches.length, awards, badges };
}

/* --------------------------------------------------------------- app APIs */

/** Badges earned by the signed-in player, newest first. */
badgeApi.get(
  '/me/badges',
  requireAuth,
  h(async (req, res) => {
    const link = await one(
      'SELECT player_id FROM cricket_profiles WHERE user_id = $1',
      [req.user.sub],
    );
    if (!link?.player_id) return res.json({ items: [] });
    const rows = await many(
      `SELECT ba.earned_at, ba.match_id, ba.context_json,
              b.id, b.name, b.description, b.icon, b.image_url, b.color
       FROM badge_awards ba
       JOIN badges b ON b.id = ba.badge_id
       WHERE ba.player_id = $1
       ORDER BY ba.earned_at DESC
       LIMIT 100`,
      [link.player_id],
    );
    res.json({
      items: rows.map((row) => ({
        id: row.id,
        name: row.name,
        description: row.description || '',
        icon: row.icon || '🏅',
        imageUrl: row.image_url || '',
        color: row.color || '#E8A317',
        matchId: row.match_id || '',
        earnedAt: Number(row.earned_at || 0),
      })),
    });
  }),
);

/** Badges unlocked in one match. */
badgeApi.get(
  '/matches/:id/badges',
  h(async (req, res) => {
    const rows = await many(
      `SELECT ba.player_id, ba.earned_at, b.id, b.name, b.description,
              b.icon, b.image_url, b.color,
              p.name AS player_name
       FROM badge_awards ba
       JOIN badges b ON b.id = ba.badge_id
       LEFT JOIN players p ON p.id = ba.player_id
       WHERE ba.match_id = $1
       ORDER BY ba.earned_at`,
      [req.params.id],
    );
    res.json({
      items: rows.map((row) => ({
        id: row.id,
        name: row.name,
        description: row.description || '',
        icon: row.icon || '🏅',
        imageUrl: row.image_url || '',
        color: row.color || '#E8A317',
        playerId: row.player_id,
        playerName: row.player_name || row.player_id,
        earnedAt: Number(row.earned_at || 0),
      })),
    });
  }),
);

/* -------------------------------------------------------------- admin APIs */

badgeApi.get(
  '/admin/badges',
  requireAdmin,
  h(async (_req, res) => {
    const rows = await many(
      `SELECT b.*, (SELECT COUNT(*)::int FROM badge_awards ba WHERE ba.badge_id = b.id) AS earned
       FROM badges b ORDER BY b.created_at DESC`,
    );
    res.json({
      items: rows.map((row) => ({ ...publicBadge(row), earned: row.earned || 0 })),
    });
  }),
);

badgeApi.post(
  '/admin/badges',
  requireAdmin,
  h(async (req, res) => {
    const body = req.body || {};
    const name = String(body.name || '').trim();
    if (name.length < 2) return res.status(400).json({ error: 'name required' });
    const id = newId('bdg_');
    await q(
      `INSERT INTO badges (id, name, description, icon, image_url, color, rule_json, active, created_by, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9,$10)`,
      [
        id,
        name,
        String(body.description || '').trim().slice(0, 240),
        String(body.icon || '🏅').slice(0, 8),
        String(body.imageUrl || '').trim().slice(0, 500),
        String(body.color || '#E8A317').slice(0, 9),
        JSON.stringify(normaliseRule(body.rule)),
        body.active !== false,
        req.admin?.id || null,
        now(),
      ],
    );
    const row = await one('SELECT * FROM badges WHERE id = $1', [id]);
    res.status(201).json(publicBadge(row));
  }),
);

badgeApi.patch(
  '/admin/badges/:id',
  requireAdmin,
  h(async (req, res) => {
    const body = req.body || {};
    const existing = await one('SELECT * FROM badges WHERE id = $1', [req.params.id]);
    if (!existing) return res.status(404).json({ error: 'badge not found' });
    await q(
      `UPDATE badges SET name=$1, description=$2, icon=$3, image_url=$4,
         color=$5, rule_json=$6::jsonb, active=$7 WHERE id=$8`,
      [
        body.name === undefined ? existing.name : String(body.name).trim(),
        body.description === undefined
          ? existing.description
          : String(body.description).trim().slice(0, 240),
        body.icon === undefined ? existing.icon : String(body.icon).slice(0, 8),
        body.imageUrl === undefined
          ? existing.image_url
          : String(body.imageUrl).trim().slice(0, 500),
        body.color === undefined ? existing.color : String(body.color).slice(0, 9),
        JSON.stringify(
          body.rule === undefined ? existing.rule_json : normaliseRule(body.rule),
        ),
        body.active === undefined ? existing.active : Boolean(body.active),
        req.params.id,
      ],
    );
    const row = await one('SELECT * FROM badges WHERE id = $1', [req.params.id]);
    res.json(publicBadge(row));
  }),
);

badgeApi.delete(
  '/admin/badges/:id',
  requireAdmin,
  h(async (req, res) => {
    await q('DELETE FROM badges WHERE id = $1', [req.params.id]);
    res.json({ ok: true });
  }),
);

/** How many players would earn this rule right now (career scope only). */
badgeApi.post(
  '/admin/badges/preview',
  requireAdmin,
  h(async (req, res) => {
    const rule = normaliseRule(req.body?.rule);
    if (rule.scope !== 'career') {
      return res.json({ count: 0, note: 'Match badges are previewed on recalculate.' });
    }
    const result = await recalculatePreview(rule);
    res.json(result);
  }),
);

async function recalculatePreview(rule) {
  const matches = await many(
    "SELECT id FROM matches WHERE status = 'completed'",
  );
  const config = await loadMvpConfig();
  const career = new Map();
  for (const match of matches) {
    const result = await awardMatchStats(match.id, config);
    for (const player of result) {
      const entry = career.get(player.playerId) || {
        playerId: player.playerId,
        name: player.name,
        matches: 0,
        runs: 0,
        balls: 0,
        wickets: 0,
        catches: 0,
        mvp: 0,
        fifties: 0,
        hundreds: 0,
        potm: 0,
        wins: 0,
      };
      entry.matches += 1;
      entry.runs += player.runs;
      entry.balls += player.balls;
      entry.wickets += player.wickets;
      entry.catches += player.catches;
      entry.mvp += player.total;
      entry.fifties += player.fifties;
      entry.hundreds += player.hundreds;
      career.set(player.playerId, entry);
    }
  }
  const hits = [...career.values()].filter((stats) => ruleMatches(rule, stats));
  return {
    count: hits.length,
    players: hits.slice(0, 20).map((stats) => ({
      playerId: stats.playerId,
      name: stats.name,
      value: stats[rule.metric],
    })),
  };
}

async function awardMatchStats(matchId, config) {
  const match = await one('SELECT * FROM matches WHERE id = $1', [matchId]);
  if (!match) return [];
  const innings = await many(
    'SELECT * FROM innings WHERE match_id = $1 ORDER BY number',
    [matchId],
  );
  if (!innings.length) return [];
  const ids = innings.map((inn) => inn.id);
  const events = await many(
    'SELECT * FROM ball_events WHERE innings_id = ANY($1::text[]) AND voided_at IS NULL ORDER BY innings_id, seq',
    [ids],
  );
  const matchPlayers = await many(
    'SELECT player_id, team_id, batting_order FROM match_players WHERE match_id = $1',
    [matchId],
  );
  const playerIds = [...new Set(matchPlayers.map((entry) => entry.player_id))];
  const players = playerIds.length
    ? await many('SELECT id, name FROM players WHERE id = ANY($1::text[])', [
        playerIds,
      ])
    : [];
  const eventsByInnings = {};
  for (const event of events) {
    (eventsByInnings[event.innings_id] ||= []).push(event);
  }
  return computeMatchMvp({
    match,
    innings,
    eventsByInnings,
    players,
    matchPlayers,
    config,
  }).players;
}

badgeApi.get(
  '/admin/mvp/weights',
  requireAdmin,
  h(async (_req, res) => {
    res.json({ weights: await loadMvpConfig() });
  }),
);

badgeApi.put(
  '/admin/mvp/weights',
  requireAdmin,
  h(async (req, res) => {
    const weights = req.body?.weights || {};
    for (const [key, value] of Object.entries(weights)) {
      const number = Number(value);
      if (!Number.isFinite(number)) continue;
      await q(
        `INSERT INTO mvp_config (key, value, updated_at) VALUES ($1,$2,$3)
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = EXCLUDED.updated_at`,
        [key, number, now()],
      );
    }
    res.json({ weights: await loadMvpConfig() });
  }),
);

badgeApi.post(
  '/admin/mvp/recalculate',
  requireAdmin,
  h(async (_req, res) => {
    const result = await recalculateEverything();
    res.json(result);
  }),
);

/** A single match's stored awards, used by the summary tab. */
badgeApi.get(
  '/matches/:id/awards',
  h(async (req, res) => {
    const rows = await many(
      `SELECT ma.award, ma.player_id, ma.points, p.name
       FROM match_awards ma
       LEFT JOIN players p ON p.id = ma.player_id
       WHERE ma.match_id = $1`,
      [req.params.id],
    );
    const out = {};
    for (const row of rows) {
      out[row.award] = {
        playerId: row.player_id,
        name: row.name || row.player_id,
        points: Number(row.points || 0),
      };
    }
    res.json(out);
  }),
);
