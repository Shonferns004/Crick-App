import { isLegalBall, runsSwapStrike, teamRunsOf } from '../score.js';
import { cityKey, groundKey } from './grounds.js';

/**
 * Made-up people, teams, tournaments, matches, places and posts, to look at
 * every page of the app with something on it. The admin panel adds and removes
 * them. Everything made here has an id that begins with "demo_" (a match: one
 * of MATCH_IDS), and every team, tournament and place says "Demo" in its name.
 */
const DAY = 24 * 60 * 60 * 1000;
const MINUTE = 60 * 1000;
const OVERS = 8;
const CITY = 'Mumbai';
const ABOUT = 'Demo account for testing. It will be removed.';
const PLACE_ABOUT = 'Demo entry for testing. It will be removed.';
const MATCH_IDS = Array.from({ length: 8 }, (_, i) => String(9909001 + i));

/** The test login numbers (+91 10000 009xx) belong to nobody. */
const phoneOf = (n) => `+911000000${900 + n}`;
/** Whoever tests with this number may manage the demo tournaments too. */
const TESTER_PHONE = '+911000000001';

/** name, username, avatar, playing role, batting, bowling, jobs in the Community */
const PEOPLE = [
  ['Aarav Kulkarni', 'aarav', 'male-1', 'All-rounder', 'Right-hand bat', 'Right-arm medium', []],
  ['Vihaan Deshmukh', 'vihaan', 'male-2', 'Batter', 'Left-hand bat', '', []],
  ['Ishaan Pawar', 'ishaan', 'male-3', 'Bowler', 'Right-hand bat', 'Right-arm fast', []],
  ['Kabir Sawant', 'kabir', 'male-4', 'Wicket-keeper', 'Right-hand bat', '', []],
  ['Reyansh Naik', 'reyansh', 'male-5', 'Batter', 'Right-hand bat', 'Right-arm off break', []],
  ['Ananya Joshi', 'ananya', 'female-1', '', '', '', ['scorer']],
  ['Meera Iyer', 'meera', 'female-2', '', '', '', ['commentator', 'scorer']],
  ['Rohan Bhosale', 'rohan', 'male-6', '', '', '', ['umpire']],
  ['Farhan Qureshi', 'farhan', 'male-3', 'Bowler', 'Left-hand bat', 'Left-arm orthodox', ['umpire', 'scorer']],
  ['Dev Malhotra', 'dev', 'male-2', '', '', '', ['streamer', 'commentator']],
  ['Sneha Kadam', 'sneha', 'female-3', 'All-rounder', 'Right-hand bat', 'Right-arm leg break', []],
  ['Nikhil Rane', 'nikhil', 'male-5', '', '', '', ['umpire']],
];
const userId = (n) => `demo_u${n}`;

/**
 * name, short name, colour, logo, city, and who of PEOPLE plays in it at which
 * place of the batting order; the first of them owns and leads the team
 */
const TEAMS = [
  ['Demo Meteors', 'MET', 0xff1565c0, 'eagle', CITY, [[1, 5], [2, 2], [3, 9]]],
  ['Demo Falcons', 'FAL', 0xffc62828, 'lion', CITY, [[4, 3], [5, 1]]],
  ['Demo Chargers', 'CHG', 0xffef6c00, 'tiger', 'Thane', [[9, 8]]],
  ['Demo Titans', 'TIT', 0xff6a1b9a, 'trophy', 'Navi Mumbai', [[11, 6]]],
  ['Demo Riders', 'RID', 0xff2e7d32, '', CITY, [[2, 1]]],
  ['Demo Warriors', 'WAR', 0xff00838f, 'leather-ball', 'Pune', [[3, 7]]],
  ['Demo Kings', 'KIN', 0xffad1457, '', CITY, [[5, 2]]],
  ['Demo Hawks', 'HAW', 0xff4e342e, 'ball-in-hand', 'Thane', [[9, 10]]],
];
const teamId = (n) => `demo_t${n}`;
const playerId = (team, n) => `demo_p${team}_${n}`;
const ownerOf = (team) => userId(TEAMS[team - 1][5][0][0]);
const captainOf = (team) => playerId(team, TEAMS[team - 1][5][0][1]);

const FIRST = ['Aditya', 'Omkar', 'Siddharth', 'Yash', 'Pranav', 'Tejas', 'Karan', 'Manav', 'Arjun', 'Varun', 'Harsh', 'Sahil', 'Akash', 'Neel', 'Parth', 'Ruturaj', 'Soham', 'Tanmay', 'Vedant', 'Zaid'];
const LAST = ['Patil', 'Shinde', 'More', 'Jadhav', 'Gaikwad', 'Chavan', 'Salunkhe', 'Kamble', 'Mhatre', 'Thakur', 'Bhagat', 'Dalvi', 'Ghosh', 'Menon', 'Nair', 'Shetty', 'Parab', 'Sane', 'Tambe'];
const ROLES = ['batter', 'batter', 'wicketKeeper', 'batter', 'allRounder', 'allRounder', 'bowler', 'bowler', 'bowler', 'bowler', 'batter'];

const GROUNDS = [
  ['Demo Ground Charkop', CITY, 'Turf', 'evening-stadium'],
  ['Demo Ground Dadar', CITY, 'Matting', 'pitch'],
  ['Demo Ground Vashi', 'Navi Mumbai', 'Turf', 'sunset-ground'],
  ['Demo Ground Kothrud', 'Pune', 'Cement', 'mountain-ground'],
];

const PLACES = [
  ['academy', 'Demo Cricket Academy Andheri', CITY, 'Andheri West', 'batter', 12],
  ['academy', 'Demo Batting School Thane', 'Thane', 'Ghodbunder Road', 'stumps', 11],
  ['academy', 'Demo Pace Academy Pune', 'Pune', 'Kothrud', 'red-ball', 12],
  ['club', 'Demo Sports Club Dadar', CITY, 'Dadar East', 'floodlights', 1],
  ['club', 'Demo Gymkhana Vashi', 'Navi Mumbai', 'Sector 12, Vashi', 'sunset-ground', 11],
  ['club', 'Demo Cricket Club Borivali', CITY, 'Borivali West', 'evening-stadium', 4],
  ['association', 'Demo City Cricket Association', CITY, 'Churchgate', 'floodlights', 12],
  ['association', 'Demo District Cricket Association', 'Thane', 'Thane West', 'mountain-ground', 11],
  ['box_cricket', 'Demo Box Arena Malad', CITY, 'Malad West', 'pitch', 4],
  ['box_cricket', 'Demo Nets Navi Mumbai', 'Navi Mumbai', 'Nerul', 'stumps', 12],
];

/** who, what, and the facts of the post */
const LOOKING = [
  [1, 'match', { team: 'Demo Meteors', ball: 'tennis', ground: 'open', overs: 8, in: 3, time: '07:30' }],
  [4, 'players', { team: 'Demo Falcons', role: 'bowler', style: 'Right-arm fast', ball: 'leather', ground: 'turf', days: 'weekends' }],
  [3, 'team', { role: 'bowler', style: 'Right-arm fast', ball: 'tennis', days: 'weekends' }],
  [11, 'umpire', { purpose: 'tournament', tournamentName: 'Demo Monsoon Cup', ball: 'tennis', in: 12 }],
  [1, 'scorer', { purpose: 'match', ball: 'tennis', ground: 'open', in: 3 }],
  [11, 'tournament_teams', { tournamentName: 'Demo Monsoon Cup', totalTeams: 8, neededTeams: 4, overs: 8, ball: 'tennis', ground: 'turf', format: 'league_knockout', in: 12 }],
  [5, 'ground', { purpose: 'match', ground: 'box', ball: 'tennis', in: 5, time: '19:00' }],
];

const POSTS = [
  [2, 'Good nets today', 'Two hours of batting practice at Demo Ground Charkop. The pitch plays well in the morning.'],
  [4, 'Keeping gloves', 'Which keeping gloves do you use for tennis ball cricket? Mine lasted one season only.'],
  [11, 'Demo Monsoon Cup is open', 'Eight teams, eight overs a side. Captains can register their team in the app.'],
];

/** The same numbers every time, so that the demo matches never change. */
function randomFrom(seed) {
  let s = seed;
  return () => {
    s = (s + 0x6d2b79f5) | 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const SHOTS = ['thirdMan', 'deepFineLeg', 'deepSquareLeg', 'deepMidWicket', 'longOn', 'longOff', 'deepCover', 'deepPoint'];

/** One innings, ball by ball. [balls] ends it early, for a match that goes on. */
function playInnings({ id, batting, bowling, target = null, random, at, balls = OVERS * 6 }) {
  const pick = (list) => list[Math.floor(random() * list.length)];
  const events = [];
  let [striker, other] = [batting[0], batting[1]];
  let next = 2;
  let runs = 0;
  let legal = 0;
  let wickets = 0;
  let over = -1;
  let bowler = null;
  while (legal < balls && wickets < 10 && (target == null || runs < target)) {
    if (Math.floor(legal / 6) !== over) {
      over = Math.floor(legal / 6);
      // Five bowlers, two overs at most, never two overs in a row.
      bowler = bowling[4 + (over % 5)];
      if (over > 0) [striker, other] = [other, striker];
    }
    const dice = random();
    const ball = {
      id: `demo_e_${id}_${events.length + 1}`, innings_id: id, seq: events.length + 1,
      batter_id: striker, non_striker_id: other, bowler_id: bowler,
      runs_bat: 0, extra_runs: 0, extra_type: 'none', is_wicket: 0, wicket_type: null,
      dismissed_player_id: null, fielder_id: null, details: null,
      created_at: at + events.length * 40_000,
    };
    if (dice < 0.085) {
      const how = pick(['bowled', 'caught', 'caught', 'caught', 'lbw', 'runOut', 'stumped']);
      Object.assign(ball, { is_wicket: 1, wicket_type: how, dismissed_player_id: striker });
      if (how === 'caught' || how === 'runOut') ball.fielder_id = pick(bowling.filter((p) => p !== bowler));
      if (how === 'stumped') ball.fielder_id = bowling[2];
      if (how === 'caught') ball.details = { shot: pick(SHOTS) };
    } else if (dice < 0.125) {
      Object.assign(ball, { extra_type: 'wide', extra_runs: 1 });
    } else if (dice < 0.135) {
      Object.assign(ball, { extra_type: 'noBall', extra_runs: 1 });
    } else if (dice < 0.15) {
      Object.assign(ball, { extra_type: 'legBye', extra_runs: 1 });
    } else {
      ball.runs_bat = dice < 0.38 ? 0 : dice < 0.66 ? 1 : dice < 0.75 ? 2 : dice < 0.91 ? 4 : 6;
      if (ball.runs_bat) ball.details = { shot: pick(SHOTS) };
    }
    events.push(ball);
    runs += teamRunsOf(ball);
    if (isLegalBall(ball)) legal += 1;
    if (ball.is_wicket) {
      wickets += 1;
      striker = batting[next];
      next += 1;
    } else if (runsSwapStrike(ball)) {
      [striker, other] = [other, striker];
    }
  }
  return { events, runs, wickets };
}

/** A whole match with its rows. [live]: the chase is still going on. */
function playMatch({ id, a, b, at, tournament, round, venue, live = false, seed, officials }) {
  const squad = (team) => ROLES.map((_, n) => playerId(team, n + 1));
  for (let attempt = 0; ; attempt += 1) {
    const random = randomFrom(seed + attempt * 101);
    const one = playInnings({ id: `${id}_i1`, batting: squad(a), bowling: squad(b), random, at });
    const target = one.runs + 1;
    const two = playInnings({
      id: `${id}_i2`, batting: squad(b), bowling: squad(a), target, random, at: at + 45 * MINUTE,
      balls: live ? 27 : OVERS * 6,
    });
    const won = two.runs >= target;
    // No ties, and a live match must not be over yet.
    if (two.runs === one.runs || (live && (won || two.wickets > 6))) continue;
    const end = at + 90 * MINUTE;
    const [nameA, nameB] = [TEAMS[a - 1][0], TEAMS[b - 1][0]];
    const plural = (n, what) => `${n} ${what}${n === 1 ? '' : 's'}`;
    return {
      match: {
        id, team_a_id: teamId(a), team_b_id: teamId(b), overs: OVERS, venue, tournament: tournament.name,
        tournament_id: tournament.id, fixture_id: `demo_f_${id}`, status: live ? 'live' : 'completed',
        result_text: live ? '' : won ? `${nameB} won by ${plural(10 - two.wickets, 'wicket')}` : `${nameA} won by ${plural(target - 1 - two.runs, 'run')}`,
        toss_winner_id: teamId(a), toss_decision: 'bat', overs_per_bowler: 2, power_play: 2,
        created_by: tournament.owner_user_id, created_at: at, updated_at: end, completed_at: live ? null : end,
        details: {
          format: 'Limited Overs', ballType: 'Tennis', pitchType: 'Turf', round,
          captains: { [teamId(a)]: captainOf(a), [teamId(b)]: captainOf(b) },
          keepers: { [teamId(a)]: playerId(a, 3), [teamId(b)]: playerId(b, 3) },
        },
      },
      winner: live ? null : won ? teamId(b) : teamId(a),
      innings: [
        { id: `${id}_i1`, match_id: id, number: 1, batting_team_id: teamId(a), bowling_team_id: teamId(b), target: null },
        { id: `${id}_i2`, match_id: id, number: 2, batting_team_id: teamId(b), bowling_team_id: teamId(a), target },
      ],
      events: [...one.events, ...two.events],
      players: [a, b].flatMap((team) => squad(team).map((player, n) => ({
        match_id: id, team_id: teamId(team), player_id: player, batting_order: n + 1,
      }))),
      lease: {
        match_id: id, scorer_user_id: userId(officials.scorer), epoch: 1, lease_expires_at: 0, created_at: at, updated_at: end,
      },
      officials: [['umpire', officials.umpire], ['umpire', officials.second], ['commentator', officials.commentator], ['stream_operator', officials.streamer]]
        .filter(([, who]) => who)
        .map(([role, who]) => ({
          id: `demo_o_${id}_${role}_${who}`, match_id: id, role, name: PEOPLE[who - 1][0], phone: phoneOf(who),
          status: 'accepted', user_id: userId(who), message_status: 'sent', assigned_at: at,
        })),
    };
  }
}

/** Every row of the demo data, by table, in the order they can be saved. */
export function buildDemoData({ now, publicBase, testerId = null }) {
  const design = (kind, name) => (name ? `${publicBase}/designs/${kind}-${name}.webp` : '');
  const ago = (days) => now - days * DAY;
  const day = (offset) => {
    const at = new Date(now + offset * DAY);
    return Date.UTC(at.getUTCFullYear(), at.getUTCMonth(), at.getUTCDate());
  };
  const rows = {};
  const add = (table, ...list) => (rows[table] ??= []).push(...list);

  PEOPLE.forEach(([name, username, avatar, , , , jobs], i) => {
    const n = i + 1;
    add('users', {
      id: userId(n), name, username: `demo_${username}`, email: `demo_${username}@demo.actiscore.local`, password_hash: '!',
      role: 'player', account_type: 'player', city: n % 4 === 0 ? 'Thane' : CITY, bio: ABOUT, avatar_url: `${publicBase}/avatars/${avatar}.webp`,
      phone_e164: phoneOf(n), phone_verified_at: now, onboarding_completed_at: now, created_at: ago(60 - n),
    });
    if (jobs.length) {
      const city = n % 4 === 0 ? 'Thane' : CITY;
      add('community_profiles', {
        user_id: userId(n), roles: jobs, city, city_key: cityKey(city), days: [6, 7], times: ['morning', 'evening'],
        experience_years: 2 + (n % 5), about: ABOUT, visible: true, status: 'listed', verified_at: n % 2 ? null : now,
        created_at: ago(40), updated_at: ago(40),
      });
    }
  });

  let named = 0;
  TEAMS.forEach(([name, short, color, logo, city, people], i) => {
    const n = i + 1;
    const owner = ownerOf(n);
    const made = ago(50 - n);
    add('teams', {
      id: teamId(n), name, short_name: short, color, city, logo_url: design('logo', logo), owner_user_id: owner, created_at: made,
    });
    ROLES.forEach((role, at) => {
      const who = people.find(([, place]) => place === at + 1)?.[0];
      const filler = `${FIRST[named % FIRST.length]} ${LAST[(named * 7) % LAST.length]}`;
      if (!who) named += 1;
      add('players', { id: playerId(n, at + 1), name: who ? PEOPLE[who - 1][0] : filler, team_id: teamId(n), role, created_at: made + at });
      if (who) {
        add('team_memberships', {
          id: `demo_m${n}_${who}`, team_id: teamId(n), user_id: userId(who), player_id: playerId(n, at + 1),
          role: userId(who) === owner ? 'owner' : 'player', state: 'active', invited_by: owner, created_at: made, updated_at: made,
        });
      }
    });
  });
  rows.captains = TEAMS.map((_, i) => ({ id: teamId(i + 1), captain: captainOf(i + 1) }));
  PEOPLE.forEach(([, , , role, batting, bowling], i) => {
    if (!role) return;
    const home = TEAMS.findIndex((team) => team[5].some(([who]) => who === i + 1)) + 1;
    add('cricket_profiles', {
      user_id: userId(i + 1), player_id: playerId(home, TEAMS[home - 1][5].find(([who]) => who === i + 1)[1]), team_id: teamId(home),
      playing_role: role, batting_style: batting, bowling_style: bowling, updated_at: now,
    });
  });

  GROUNDS.forEach(([name, city, pitch, photo], i) =>
    add('grounds', {
      id: `demo_g${i + 1}`, name, name_key: groundKey(name), city, city_key: cityKey(city), pitch, source: 'user',
      photo_url: design('banner', photo), created_by: userId(1), created_at: ago(45),
    }));
  PLACES.forEach(([kind, name, city, address, photo, owner], i) =>
    add('community_places', {
      id: `demo_c${i + 1}`, kind, name, city, city_key: cityKey(city), address, about: PLACE_ABOUT,
      photo_url: design('banner', photo), owner_user_id: userId(owner), status: 'approved', reviewed_at: now,
      created_at: ago(30), updated_at: ago(30),
    }));

  const cup = (id, name, fields) => ({
    id: `demo_cup_${id}`, name, city: CITY, ground: 'Demo Ground Charkop', category: 'OPEN', ball_type: 'Tennis', pitch_type: 'Turf',
    match_types: ['Limited Overs'], needs_officials: true, heroes: {}, sponsors: [], registration_state: 'closed', ...fields,
  });
  const league = cup('league', 'Demo Premier League', {
    organiser_name: PEOPLE[0][0], created_by: userId(1), owner_user_id: userId(1), state: 'in_progress', start_date: day(-6), end_date: day(8),
    banner_url: design('banner', 'floodlights'), logo_url: design('logo', 'trophy'), team_target: 4, capacity: 4, created_at: ago(20),
    rounds: ['League matches', 'Final'],
    groups: [{ round: 'League matches', name: 'Group A', teams: TEAMS.slice(0, 4).map(([name]) => name) }],
  });
  const open = cup('open', 'Demo Monsoon Cup', {
    organiser_name: PEOPLE[10][0], created_by: userId(11), owner_user_id: userId(11), state: 'published', start_date: day(12), end_date: day(15),
    ground: 'Demo Ground Vashi', city: 'Navi Mumbai', banner_url: design('banner', 'sunset-ground'), logo_url: design('logo', 'lion'),
    team_target: 8, capacity: 8, registration_state: 'open', registration_closes_at: now + 9 * DAY, rounds: ['League matches'], groups: [], created_at: ago(5),
  });
  const past = cup('past', 'Demo Corporate Shield', {
    organiser_name: PEOPLE[0][0], created_by: userId(1), owner_user_id: userId(1), state: 'completed', start_date: day(-40), end_date: day(-38),
    ground: 'Demo Ground Dadar', banner_url: design('banner', 'stumps'), logo_url: design('logo', 'red-ball'), team_target: 2, capacity: 2,
    rounds: ['Final'], groups: [], created_at: ago(55),
  });
  add('tournaments', league, open, past);

  for (const t of [league, open, past]) {
    const member = (who, role, key) => ({
      id: `demo_tm_${t.id}_${key}`, tournament_id: t.id, user_id: who, role, status: 'active', created_at: t.created_at, updated_at: t.created_at,
    });
    add('tournament_members', member(t.owner_user_id, 'owner', 'owner'));
    if (testerId) {
      const tester = member(testerId, 'co_organizer', 'tester');
      add('tournament_members', tester);
      for (const key of ['manage_members', 'manage_registrations', 'manage_teams', 'manage_fixtures', 'manage_rules', 'manage_announcements', 'score_matches', 'manage_gallery']) {
        add('tournament_permissions', { id: `${tester.id}_${key}`, tournament_member_id: tester.id, permission_key: key, granted: true, updated_at: now });
      }
    }
    for (let n = 1; n <= 7; n += 1) {
      if (userId(n) !== t.owner_user_id) add('tournament_follows', { tournament_id: t.id, user_id: userId(n), created_at: ago(n) });
    }
  }

  const register = (t, team, status, fields = {}) => {
    const at = t.created_at + team * 3 * 60 * MINUTE;
    const id = `demo_r_${t.id}_${team}`;
    add('tournament_registrations', {
      id, tournament_id: t.id, team_id: teamId(team), submitted_by: ownerOf(team), status, fee_status: 'not_required', note: '',
      reviewed_by: ['approved', 'rejected'].includes(status) ? t.owner_user_id : null, reviewed_at: ['approved', 'rejected'].includes(status) ? at : null,
      created_at: at, updated_at: at, players_required: false, wait_reason: '', ...fields,
    });
    add('registration_roster', ...ROLES.map((_, n) => ({ registration_id: id, player_id: playerId(team, n + 1), batting_order: n + 1 })));
  };
  for (let team = 1; team <= 4; team += 1) register(league, team, 'approved');
  register(past, 1, 'approved');
  register(past, 2, 'approved');
  register(open, 1, 'approved');
  register(open, 2, 'approved');
  register(open, 3, 'rejected', { note: 'Demo: this team already plays another tournament on these days.' });
  register(open, 5, 'submitted');
  register(open, 6, 'submitted', { note: 'Demo: we can play on both days.' });
  register(open, 7, 'waitlisted', { players_required: true, wait_reason: 'players' });
  register(open, 8, 'waitlisted');

  const stage = (t, round) => ({
    id: `demo_s_${t.id}`, tournament_id: t.id, seq: 1, name: round, format: t === past ? 'manual' : 'round_robin', round_name: round, published: 1, config: {},
    created_at: t.created_at, updated_at: t.created_at,
  });
  add('tournament_stages', stage(league, 'League matches'), stage(past, 'Final'));
  const games = [
    { a: 1, b: 2, at: ago(6), t: league }, { a: 3, b: 4, at: ago(5), t: league }, { a: 1, b: 3, at: ago(3), t: league },
    { a: 2, b: 4, at: ago(2), t: league }, { a: 4, b: 1, at: now - 70 * MINUTE, t: league, live: true },
    { a: 2, b: 1, at: ago(38), t: past },
  ].map((game, i) => playMatch({
    ...game, id: MATCH_IDS[i], tournament: game.t, seed: 2027 + i * 17, round: game.t === past ? 'Final' : 'League matches',
    venue: game.t === past ? 'Demo Ground Dadar, Mumbai' : 'Demo Ground Charkop, Mumbai',
    officials: { scorer: [6, 7, 9][i % 3], umpire: 8, second: i % 2 ? 12 : 9, commentator: i % 2 ? 7 : 10, streamer: i < 3 ? 10 : 0 },
  }));
  const fixture = (t, slot, a, b, at, fields = {}) => ({
    id: `demo_f_${t.id}_${slot}`, tournament_id: t.id, stage_id: `demo_s_${t.id}`, round: t === past ? 'Final' : 'League matches', slot,
    team_a_id: teamId(a), team_b_id: teamId(b), scheduled_at: at, venue: t.ground, status: 'scheduled', created_at: t.created_at, updated_at: now, ...fields,
  });
  games.forEach(({ match, innings, events, players, lease, officials, winner }, i) => {
    add('matches', match);
    add('innings', ...innings);
    add('ball_events', ...events);
    add('match_players', ...players);
    add('scorer_leases', lease);
    add('match_officials', ...officials);
    const t = match.tournament_id === past.id ? past : league;
    add('fixtures', fixture(t, i, Number(match.team_a_id.slice(6)), Number(match.team_b_id.slice(6)), match.created_at, {
      id: match.fixture_id, match_id: match.id, status: match.status, winner_team_id: winner, result_text: match.result_text,
    }));
  });
  add('fixtures', fixture(league, 8, 2, 3, day(2) + 3 * 60 * MINUTE));

  LOOKING.forEach(([who, tag, { in: days, ...facts }], i) => {
    const date = days == null ? null : new Date(now + days * DAY + 330 * MINUTE).toISOString().slice(0, 10);
    const details = { ...facts, ...(date ? { date } : {}) };
    add('posts', {
      id: `demo_l${i + 1}`, kind: 'looking', author: PEOPLE[who - 1][0], user_id: userId(who), tag, title: 'Demo post for testing',
      body: 'Demo post for testing.', details, city: CITY, city_key: cityKey(CITY), contact: 'message',
      open_until: now + 20 * DAY, created_at: now - (i + 1) * 97 * MINUTE, updated_at: now,
    });
  });
  POSTS.forEach(([who, title, body], i) =>
    add('posts', {
      id: `demo_n${i + 1}`, kind: 'community', author: PEOPLE[who - 1][0], user_id: userId(who), tag: null, title, body, details: {}, city: '',
      city_key: '', contact: 'message', open_until: null, created_at: now - (i + 2) * 5 * 60 * MINUTE, updated_at: now,
    }));
  add('post_comments', {
    id: 'demo_k1', post_id: 'demo_n1', user_id: userId(5), author_name: PEOPLE[4][0], body: 'See you there on Sunday!', created_at: now - 60 * MINUTE,
  });
  for (const [by, whom] of [[2, 1], [3, 1], [4, 1], [5, 1], [1, 2], [3, 2], [1, 4], [5, 4], [11, 4], [1, 11], [6, 11]]) {
    add('follows', { id: `demo_w${by}_${whom}`, follower_id: userId(by), following_id: userId(whom), created_at: ago(10) });
  }
  for (const [by, whom, rating] of [[4, 1, 5], [9, 1, 4], [5, 11, 5]]) {
    add('organiser_reviews', {
      id: `demo_v${by}_${whom}`, organiser_user_id: userId(whom), reviewer_user_id: userId(by), rating, body: 'Demo review for testing.',
      created_at: ago(8), updated_at: ago(8),
    });
  }
  return rows;
}

const JSON_COLUMNS = new Set(['details', 'match_types', 'rounds', 'groups', 'heroes', 'sponsors', 'config']);

/** Saves many rows with few trips to a database that may be far away. */
async function insertRows(run, table, rows) {
  for (let from = 0; from < rows.length; from += 150) {
    const some = rows.slice(from, from + 150);
    const keys = [...new Set(some.flatMap(Object.keys))];
    const values = [];
    const places = some.map((row) =>
      `(${keys.map((key) => {
        const value = row[key];
        if (value === undefined) return 'DEFAULT';
        values.push(JSON_COLUMNS.has(key) && value !== null ? JSON.stringify(value) : value);
        return `$${values.length}${JSON_COLUMNS.has(key) ? '::jsonb' : ''}`;
      }).join(', ')})`);
    await run(`INSERT INTO ${table} (${keys.join(', ')}) VALUES ${places.join(', ')}`, values);
  }
}

const DEMO = String.raw`LIKE 'demo\_%'`;
/** Also what a tester made while signed in as one of the demo people. */
const USERS = `SELECT id FROM users WHERE id ${DEMO}`;
const TEAMS_SQL = `SELECT id FROM teams WHERE id ${DEMO} OR owner_user_id IN (${USERS})`;
const CUPS_SQL = `SELECT id FROM tournaments WHERE id ${DEMO} OR owner_user_id IN (${USERS}) OR created_by IN (${USERS})`;

/** [db]: sideDb. [removePictures]: takes the paths of uploaded photos out of the storage. */
export function createDemoData({ db, removePictures = null, now = () => Date.now(), publicBase }) {
  const status = async () => {
    const row = await db.one(
      `SELECT (SELECT count(*)::int FROM users WHERE id ${DEMO}) AS people, (SELECT count(*)::int FROM teams WHERE id ${DEMO}) AS teams,
              (SELECT count(*)::int FROM tournaments WHERE id ${DEMO}) AS tournaments,
              (SELECT count(*)::int FROM matches WHERE created_by IN (${USERS})) AS matches,
              (SELECT count(*)::int FROM community_places WHERE id ${DEMO}) + (SELECT count(*)::int FROM grounds WHERE id ${DEMO}) AS places,
              (SELECT count(*)::int FROM posts WHERE user_id IN (${USERS})) AS posts`,
    );
    return { added: row.people > 0, ...row };
  };

  async function remove() {
    const gone = await db.transaction(async (run) => {
      const ids = async (sql, values = []) => (await run(sql, values)).rows.map((row) => row.id);
      const teams = await ids(TEAMS_SQL);
      const cups = await ids(CUPS_SQL);
      const people = await ids(USERS);
      const players = await ids(`SELECT id FROM players WHERE id ${DEMO} OR team_id = ANY($1)`, [teams]);
      // A match against a demo team cannot be shown without that team.
      const matches = await ids(
        `SELECT id FROM matches WHERE created_by = ANY($1) OR tournament_id = ANY($2) OR team_a_id = ANY($3) OR team_b_id = ANY($3)`,
        [people, cups, teams],
      );
      const pages = [...matches, ...cups, ...players];
      await run('DELETE FROM ball_events WHERE innings_id IN (SELECT id FROM innings WHERE match_id = ANY($1))', [matches]);
      for (const table of ['match_players', 'innings', 'match_officials', 'match_awards', 'badge_awards']) {
        await run(`DELETE FROM ${table} WHERE match_id = ANY($1)`, [matches]);
      }
      await run('DELETE FROM match_officials WHERE user_id = ANY($1)', [people]);
      await run('DELETE FROM badge_awards WHERE player_id = ANY($1)', [players]);
      await run('DELETE FROM matches WHERE id = ANY($1)', [matches]);
      await run('DELETE FROM page_views WHERE entity_id = ANY($1)', [pages]);
      await run('DELETE FROM page_view_days WHERE entity_id = ANY($1)', [pages]);
      await run('DELETE FROM posts WHERE user_id = ANY($1)', [people]);
      await run('DELETE FROM post_comments WHERE user_id = ANY($1)', [people]);
      await run('DELETE FROM notifications WHERE actor_id = ANY($1) OR entity_id = ANY($2)', [people, [...pages, ...teams]]);
      await run(`DELETE FROM grounds WHERE id ${DEMO} OR created_by = ANY($1)`, [people]);
      // The files of the gallery are removed by the clean-up that runs anyway.
      await run(`UPDATE tournament_media SET status = 'deleting', updated_at = $2 WHERE tournament_id = ANY($1)`, [cups, now()]);
      await run('DELETE FROM tournaments WHERE id = ANY($1)', [cups]);
      await run('DELETE FROM teams WHERE id = ANY($1)', [teams]);
      await run('DELETE FROM players WHERE id = ANY($1)', [players]);
      const pictures = (await run('DELETE FROM pictures WHERE owner_user_id = ANY($1) RETURNING path', [people])).rows.map((row) => row.path);
      await run('DELETE FROM otp_challenges WHERE phone_e164 IN (SELECT phone_e164 FROM users WHERE id = ANY($1))', [people]);
      await run('DELETE FROM users WHERE id = ANY($1)', [people]);
      return { people: people.length, teams: teams.length, tournaments: cups.length, matches, pictures };
    });
    if (gone.pictures.length) {
      await Promise.resolve(removePictures?.(gone.pictures)).catch((err) => console.error('[demo] photos are still in storage:', err.message));
    }
    return gone;
  }

  /** Adds everything, or puts it back as it was on the first day. */
  async function add() {
    const before = await remove();
    const tester = await db.one('SELECT id FROM users WHERE phone_e164 = $1 AND deleted_at IS NULL', [TESTER_PHONE]);
    const { captains, ...rows } = buildDemoData({ now: now(), publicBase, testerId: tester?.id ?? null });
    await db.transaction(async (run) => {
      // Somebody may have signed in with one of these test numbers, or use one of these names.
      const taken = (await run(
        'SELECT phone_e164, lower(username) AS username FROM users WHERE phone_e164 = ANY($1) OR lower(username) = ANY($2)',
        [rows.users.map((u) => u.phone_e164), rows.users.map((u) => u.username)],
      )).rows;
      for (const user of rows.users) {
        if (taken.some((t) => t.phone_e164 === user.phone_e164)) Object.assign(user, { phone_e164: null, phone_verified_at: null });
        if (taken.some((t) => t.username === user.username)) user.username += '_test';
      }
      for (const [table, list] of Object.entries(rows)) await insertRows(run, table, list);
      await run(
        'UPDATE teams t SET captain_player_id = x.captain FROM unnest($1::text[], $2::text[]) AS x(id, captain) WHERE t.id = x.id',
        [captains.map((c) => c.id), captains.map((c) => c.captain)],
      );
    });
    return { matches: [...new Set([...before.matches, ...rows.matches.map((m) => m.id)])], finished: rows.matches.filter((m) => m.status === 'completed').map((m) => m.id) };
  }

  return { status, add, remove };
}
