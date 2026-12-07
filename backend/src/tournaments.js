import { Router } from 'express';

import { requireAuth } from './auth.js';
import { many, newId, now, one, q } from './db.js';
import { aggregateMvp, computeMatchMvp } from './mvp.js';
import { loadMvpConfig } from './mvp_config.js';

export const tournamentApi = Router();

const h = (fn) => (req, res, next) =>
  Promise.resolve(fn(req, res, next)).catch(next);

const CATEGORIES = new Set([
  'OPEN',
  'CORPORATE',
  'COMMUNITY',
  'SCHOOL',
  'SERIES',
  'COLLEGE',
  'UNIVERSITY',
  'OTHER',
]);

const BALL_TYPES = new Set(['Tennis', 'Leather', 'Other']);

const PITCH_TYPES = new Set([
  'Rough',
  'Cement',
  'Turf',
  'Astroturf',
  'Matting',
]);

const MATCH_TYPES = new Set([
  'Limited Overs',
  'Box/Turf Cricket',
  'Pair Cricket',
  'Test Match',
  'The Hundred',
]);

const asArray = (value) => (Array.isArray(value) ? value : []);

const publicTournament = (row) => ({
  id: row.id,
  name: row.name,
  city: row.city || '',
  ground: row.ground || '',
  organiserName: row.organiser_name || '',
  organiserNumber: row.organiser_number || '',
  organiserEmail: row.organiser_email || '',
  startDate: row.start_date == null ? null : Number(row.start_date),
  endDate: row.end_date == null ? null : Number(row.end_date),
  category: row.category || 'OPEN',
  ballType: row.ball_type || 'Tennis',
  pitchType: row.pitch_type || 'Turf',
  matchTypes: asArray(row.match_types),
  bannerUrl: row.banner_url || '',
  logoUrl: row.logo_url || '',
  teamTarget: Number(row.team_target || 0),
  needsOfficials: Boolean(row.needs_officials),
  rounds: asArray(row.rounds),
  groups: asArray(row.groups),
  heroes: row.heroes || {},
  sponsors: asArray(row.sponsors),
  createdBy: row.created_by || '',
  createdAt: Number(row.created_at || 0),
  matchCount: Number(row.match_count || 0),
});

tournamentApi.get(
  '/tournaments',
  requireAuth,
  h(async (req, res) => {
    const limit = Math.max(1, Math.min(50, Number(req.query.limit) || 30));
    const rows = await many(
      `SELECT t.*,
              (SELECT COUNT(*)::int FROM matches m
               WHERE lower(m.tournament) = lower(t.name)) AS match_count
       FROM tournaments t
       ORDER BY t.created_at DESC
       LIMIT $1`,
      [limit],
    );
    res.json({ items: rows.map(publicTournament) });
  }),
);

tournamentApi.post(
  '/tournaments',
  requireAuth,
  h(async (req, res) => {
    const body = req.body || {};
    const name = String(body.name || '').trim();
    if (name.length < 3 || name.length > 80) {
      return res.status(400).json({ error: 'tournament name must be 3-80 characters' });
    }
    const category = CATEGORIES.has(String(body.category))
      ? String(body.category)
      : 'OPEN';
    const ballType = BALL_TYPES.has(String(body.ballType))
      ? String(body.ballType)
      : 'Tennis';
    const pitchType = PITCH_TYPES.has(String(body.pitchType))
      ? String(body.pitchType)
      : 'Turf';
    const matchTypes = [
      ...new Set(
        asArray(body.matchTypes)
          .map((value) => String(value))
          .filter((value) => MATCH_TYPES.has(value)),
      ),
    ].slice(0, 5);

    const id = newId('trn_');
    await q(
      `INSERT INTO tournaments
        (id, name, city, ground, organiser_name, organiser_number, organiser_email,
         start_date, end_date, category, ball_type, pitch_type, match_types,
         banner_url, logo_url, team_target, needs_officials, created_by, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13::jsonb,$14,$15,$16,$17,$18,$19)`,
      [
        id,
        name,
        String(body.city || '').trim().slice(0, 80),
        String(body.ground || '').trim().slice(0, 120),
        String(body.organiserName || '').trim().slice(0, 80),
        String(body.organiserNumber || '').trim().slice(0, 24),
        String(body.organiserEmail || '').trim().slice(0, 120),
        body.startDate ? Number(body.startDate) : null,
        body.endDate ? Number(body.endDate) : null,
        category,
        ballType,
        pitchType,
        JSON.stringify(matchTypes),
        String(body.bannerUrl || '').trim().slice(0, 500),
        String(body.logoUrl || '').trim().slice(0, 500),
        Math.max(0, Math.min(512, Number(body.teamTarget) || 0)),
        Boolean(body.needsOfficials),
        req.user.sub,
        now(),
      ],
    );
    const row = await one('SELECT * FROM tournaments WHERE id = $1', [id]);
    res.status(201).json(publicTournament(row));
  }),
);

tournamentApi.get(
  '/tournaments/:id',
  requireAuth,
  h(async (req, res) => {
    const row = await one(
      `SELECT t.*,
              (SELECT COUNT(*)::int FROM matches m
               WHERE lower(m.tournament) = lower(t.name)) AS match_count
       FROM tournaments t WHERE t.id = $1`,
      [req.params.id],
    );
    if (!row) return res.status(404).json({ error: 'tournament not found' });
    res.json(publicTournament(row));
  }),
);

tournamentApi.patch(
  '/tournaments/:id',
  requireAuth,
  h(async (req, res) => {
    const body = req.body || {};
    const existing = await one('SELECT * FROM tournaments WHERE id = $1', [
      req.params.id,
    ]);
    if (!existing) return res.status(404).json({ error: 'tournament not found' });
    if (existing.created_by && existing.created_by !== req.user.sub) {
      return res.status(403).json({ error: 'only the organiser can edit' });
    }

    const next = {
      name: body.name === undefined ? existing.name : String(body.name).trim(),
      city: body.city === undefined ? existing.city : String(body.city).trim(),
      ground:
        body.ground === undefined ? existing.ground : String(body.ground).trim(),
      organiser_name:
        body.organiserName === undefined
          ? existing.organiser_name
          : String(body.organiserName).trim(),
      organiser_number:
        body.organiserNumber === undefined
          ? existing.organiser_number
          : String(body.organiserNumber).trim(),
      organiser_email:
        body.organiserEmail === undefined
          ? existing.organiser_email
          : String(body.organiserEmail).trim(),
      start_date:
        body.startDate === undefined
          ? existing.start_date
          : body.startDate
            ? Number(body.startDate)
            : null,
      end_date:
        body.endDate === undefined
          ? existing.end_date
          : body.endDate
            ? Number(body.endDate)
            : null,
      category:
        body.category === undefined ? existing.category : String(body.category),
      ball_type:
        body.ballType === undefined ? existing.ball_type : String(body.ballType),
      pitch_type:
        body.pitchType === undefined
          ? existing.pitch_type
          : String(body.pitchType),
      match_types:
        body.matchTypes === undefined
          ? existing.match_types
          : asArray(body.matchTypes)
              .map((value) => String(value))
              .slice(0, 5),
      banner_url:
        body.bannerUrl === undefined
          ? existing.banner_url
          : String(body.bannerUrl).trim().slice(0, 500),
      logo_url:
        body.logoUrl === undefined
          ? existing.logo_url
          : String(body.logoUrl).trim().slice(0, 500),
      team_target:
        body.teamTarget === undefined
          ? existing.team_target
          : Math.max(0, Math.min(512, Number(body.teamTarget) || 0)),
      needs_officials:
        body.needsOfficials === undefined
          ? existing.needs_officials
          : Boolean(body.needsOfficials),
      rounds:
        body.rounds === undefined
          ? existing.rounds
          : asArray(body.rounds).map((value) => String(value)).slice(0, 20),
      groups:
        body.groups === undefined
          ? existing.groups
          : asArray(body.groups).slice(0, 32),
      heroes:
        body.heroes === undefined
          ? existing.heroes
          : body.heroes && typeof body.heroes === 'object'
            ? body.heroes
            : {},
      sponsors:
        body.sponsors === undefined
          ? existing.sponsors
          : asArray(body.sponsors).slice(0, 20),
    };
    next.match_types = JSON.stringify(asArray(next.match_types));
    next.rounds = JSON.stringify(asArray(next.rounds));
    next.groups = JSON.stringify(asArray(next.groups));
    next.heroes = JSON.stringify(
      next.heroes && typeof next.heroes === 'object' ? next.heroes : {},
    );
    next.sponsors = JSON.stringify(asArray(next.sponsors));

    if (!next.name) return res.status(400).json({ error: 'name required' });

    await q(
      `UPDATE tournaments SET
         name=$1, city=$2, ground=$3, organiser_name=$4, organiser_number=$5,
         organiser_email=$6, start_date=$7, end_date=$8, category=$9,
         ball_type=$10, pitch_type=$11, match_types=$12::jsonb, banner_url=$13,
         logo_url=$14, team_target=$15, needs_officials=$16, rounds=$17::jsonb,
         groups=$18::jsonb, heroes=$19::jsonb, sponsors=$20::jsonb
       WHERE id=$21`,
      [
        next.name,
        next.city,
        next.ground,
        next.organiser_name,
        next.organiser_number,
        next.organiser_email,
        next.start_date,
        next.end_date,
        next.category,
        next.ball_type,
        next.pitch_type,
        next.match_types,
        next.banner_url,
        next.logo_url,
        next.team_target,
        next.needs_officials,
        next.rounds,
        next.groups,
        next.heroes,
        next.sponsors,
        req.params.id,
      ],
    );
    const row = await one(
      `SELECT t.*,
              (SELECT COUNT(*)::int FROM matches m
               WHERE lower(m.tournament) = lower(t.name)) AS match_count
       FROM tournaments t WHERE t.id = $1`,
      [req.params.id],
    );
    res.json(publicTournament(row));
  }),
);

tournamentApi.delete(
  '/tournaments/:id',
  requireAuth,
  h(async (req, res) => {
    const existing = await one('SELECT created_by FROM tournaments WHERE id = $1', [
      req.params.id,
    ]);
    if (!existing) return res.status(404).json({ error: 'tournament not found' });
    if (existing.created_by && existing.created_by !== req.user.sub) {
      return res.status(403).json({ error: 'only the organiser can delete' });
    }
    await q('DELETE FROM tournaments WHERE id = $1', [req.params.id]);
    res.json({ ok: true });
  }),
);

/** Tournament MVP table, aggregated from every completed match. */
tournamentApi.get(
  '/tournaments/:id/mvp',
  h(async (req, res) => {
    const tournament = await one('SELECT * FROM tournaments WHERE id = $1', [
      req.params.id,
    ]);
    if (!tournament) return res.status(404).json({ error: 'tournament not found' });

    const matches = await many(
      'SELECT * FROM matches WHERE lower(tournament) = lower($1)',
      [tournament.name],
    );
    const results = [];
    const config = await loadMvpConfig();
    for (const match of matches) {
      const innings = await many(
        'SELECT * FROM innings WHERE match_id = $1 ORDER BY number',
        [match.id],
      );
      const ids = innings.map((inn) => inn.id);
      const events = ids.length
        ? await many(
            'SELECT * FROM ball_events WHERE innings_id = ANY($1::text[]) ORDER BY innings_id, seq',
            [ids],
          )
        : [];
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
        ? await many('SELECT id, name FROM players WHERE id = ANY($1::text[])', [
            playerIds,
          ])
        : [];
      const eventsByInnings = {};
      for (const event of events) {
        (eventsByInnings[event.innings_id] ||= []).push(event);
      }
      results.push(
        computeMatchMvp({
          match,
          innings,
          eventsByInnings,
          players,
          matchPlayers,
          config,
        }),
      );
    }
    res.json({ matches: matches.length, ...aggregateMvp(results) });
  }),
);

export { publicTournament };
