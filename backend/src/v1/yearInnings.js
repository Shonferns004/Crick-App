import { batRunsOf, bowlerRunsOf, countsAsWicket, isBowlersWicket, isDelivery, isFaced, isFour, isLegalBall, isSix } from '../score.js';
import { winnerOf } from './fixtures.js';

const INDIA = 5.5 * 60 * 60 * 1000;

/** First and last moment of a year in India. */
export const yearSpan = (year) => [Date.UTC(year, 0, 1) - INDIA, Date.UTC(year + 1, 0, 1) - INDIA - 1];

/** In January and February people look back on the year that has just ended. */
export function yearToShow(at) {
  const day = new Date(at + INDIA);
  return day.getUTCMonth() < 2 ? day.getUTCFullYear() - 1 : day.getUTCFullYear();
}

const add = (map, key, by = 1) => map.set(key, (map.get(key) || 0) + by);

/** The key with the highest number; the same one every time when two are equal. */
const most = (map) =>
  [...map].reduce((best, [key, n]) => (n > 0 && (!best || n > best.n || (n === best.n && key < best.key)) ? { key, n } : best), null);

/**
 * A person's cricket of one year as the cards of a story. Only matches that
 * are finished count, and a card without anything to tell is left out.
 *
 * [playerIds] is the person: one id in every team. [matches], [innings] (with
 * the `runs` of the side), [events] (the balls the person had a part in) and
 * [squads] (who played, with the account behind them) are rows of the database.
 */
export function yearInnings({ playerIds, matches, innings, events, squads }) {
  const me = new Set(playerIds);
  const people = new Map(squads.map((row) => [row.player_id, { key: row.user_id || row.player_id, name: row.name || '' }]));
  const nameOf = new Map(squads.map((row) => [row.user_id || row.player_id, row.name || '']));
  const person = (id) => people.get(id)?.key ?? id;
  const named = (top) => (top && nameOf.get(top.key) ? { name: nameOf.get(top.key), n: top.n } : null);

  const bat = { innings: 0, runs: 0, balls: 0, fours: 0, sixes: 0, thirties: 0, fifties: 0, hundreds: 0 };
  const bowl = { innings: 0, balls: 0, runs: 0, wickets: 0, dots: 0, threes: 0, fives: 0, hatTricks: 0 };
  const field = { catches: 0, caughtAndBowled: 0, runOuts: 0, stumpings: 0 };
  let highest = null;
  let best = null;
  const batWins = { won: 0, of: 0 };
  const bowlWins = { won: 0, of: 0 };
  const runsAgainst = new Map();
  const wicketsOf = new Map();
  const beside = new Map();
  const facing = new Map();
  const grounds = new Map();

  for (const match of matches) {
    const mine = innings.filter((i) => i.match_id === match.id).sort((a, b) => a.number - b.number);
    const balls = new Map(mine.map((i) => [i.id, []]));
    for (const e of events) balls.get(e.innings_id)?.push(e);
    const team = squads.find((row) => row.match_id === match.id && me.has(row.player_id))?.team_id;
    const won = winnerOf(match, mine.map((i) => ({ team: i.batting_team_id, target: i.target ?? null, runs: Number(i.runs || 0) })));
    let runs = null;
    let wickets = 0;

    for (const inn of mine) {
      const rows = balls.get(inn.id).sort((a, b) => a.seq - b.seq);

      const faced = rows.filter((e) => me.has(e.batter_id));
      const out = rows.some((e) => countsAsWicket(e) && me.has(e.dismissed_player_id || e.batter_id));
      if (faced.some(isDelivery) || out) {
        const score = faced.reduce((sum, e) => sum + batRunsOf(e), 0);
        bat.innings += 1;
        bat.runs += score;
        bat.balls += faced.filter(isFaced).length;
        bat.fours += faced.filter(isFour).length;
        bat.sixes += faced.filter(isSix).length;
        if (score >= 100) bat.hundreds += 1;
        else if (score >= 50) bat.fifties += 1;
        else if (score >= 30) bat.thirties += 1;
        if (!highest || score > highest.runs || (score === highest.runs && !out)) highest = { runs: score, notOut: !out };
        runs = (runs ?? 0) + score;
        for (const e of faced) if (e.bowler_id) add(runsAgainst, person(e.bowler_id), batRunsOf(e));
      }

      const bowled = rows.filter((e) => me.has(e.bowler_id) && isDelivery(e));
      if (bowled.length) {
        const given = bowled.reduce((sum, e) => sum + bowlerRunsOf(e), 0);
        const taken = bowled.filter(isBowlersWicket);
        bowl.innings += 1;
        bowl.balls += bowled.filter(isLegalBall).length;
        bowl.runs += given;
        bowl.wickets += taken.length;
        bowl.dots += bowled.filter((e) => isLegalBall(e) && bowlerRunsOf(e) === 0).length;
        if (taken.length >= 5) bowl.fives += 1;
        else if (taken.length >= 3) bowl.threes += 1;
        if (!best || taken.length > best.wickets || (taken.length === best.wickets && given < best.runs)) {
          best = { wickets: taken.length, runs: given };
        }
        wickets += taken.length;
        for (const e of taken) add(wicketsOf, person(e.dismissed_player_id || e.batter_id));
        // Three in three balls of this bowler; a wide that is no wicket ends it.
        let run = 0;
        for (const e of bowled) {
          run = isBowlersWicket(e) ? run + 1 : 0;
          if (run === 3) {
            bowl.hatTricks += 1;
            run = 0;
          }
        }
      }

      for (const e of rows) {
        if (!countsAsWicket(e)) continue;
        const how = String(e.wicket_type || '');
        if (how === 'caughtAndBowled' && me.has(e.bowler_id)) field.caughtAndBowled += 1;
        if (!me.has(e.fielder_id)) continue;
        if (how === 'caught' && me.has(e.bowler_id)) field.caughtAndBowled += 1;
        else if (how === 'caught') field.catches += 1;
        else if (how === 'runOut') field.runOuts += 1;
        else if (how === 'stumped') field.stumpings += 1;
      }
    }

    if (runs !== null && runs >= 30) {
      batWins.of += 1;
      if (won && won === team) batWins.won += 1;
    }
    if (wickets >= 3) {
      bowlWins.of += 1;
      if (won && won === team) bowlWins.won += 1;
    }
    for (const row of squads) {
      if (row.match_id !== match.id || me.has(row.player_id)) continue;
      add(row.team_id === team ? beside : facing, person(row.player_id));
    }
    const ground = String(match.venue || '').trim();
    if (ground) {
      const key = ground.toLowerCase();
      const seen = grounds.get(key);
      grounds.set(key, { name: seen?.name ?? ground, n: (seen?.n || 0) + 1 });
    }
  }

  const cards = [];
  if (bat.innings) {
    cards.push({ type: 'batting', ...bat, highest: highest.runs, notOut: highest.notOut, wins: batWins.of ? batWins : null });
  }
  if (bowl.innings) {
    cards.push({
      type: 'bowling',
      ...bowl,
      best,
      economy: bowl.balls ? Number(((bowl.runs * 6) / bowl.balls).toFixed(2)) : null,
      wins: bowlWins.of ? bowlWins : null,
    });
  }
  if (Object.values(field).some(Boolean)) cards.push({ type: 'fielding', ...field });
  const ground = [...grounds.values()].sort((a, b) => b.n - a.n || (a.name < b.name ? -1 : 1))[0];
  if (ground) cards.push({ type: 'ground', name: ground.name, matches: ground.n, grounds: grounds.size });
  if (beside.size || facing.size) {
    cards.push({
      type: 'people',
      beside: beside.size,
      facing: facing.size,
      partner: named(most(beside)),
      runsAgainst: named(most(runsAgainst)),
      wicketsOf: named(most(wicketsOf)),
    });
  }
  return { matches: matches.length, cards };
}
