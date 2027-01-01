import { batRunsOf, countsAsWicket, isFaced, isFour, isLegalBall, isSix } from './score.js';

/**
 * Match notes: a readable story of the match generated from the ball log.
 *
 * If OPENAI_API_KEY is configured the fact lines are rewritten into prose by
 * the model; otherwise the deterministic narrator below produces the same
 * information, so the Info tab always works.
 */

export function formatIst(millis) {
  if (!millis) return '';
  const date = new Date(Number(millis));
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Kolkata',
    day: '2-digit',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    hour12: true,
  }).formatToParts(date);
  const get = (type) => parts.find((part) => part.type === type)?.value || '';
  return `${get('day')} ${get('month')}, ${get('hour')}:${get('minute')} ${get(
    'dayPeriod',
  ).toUpperCase()}`;
}

const ordinal = (value) => {
  const mod100 = value % 100;
  if (mod100 >= 11 && mod100 <= 13) return `${value}th`;
  return `${value}${['th', 'st', 'nd', 'rd'][value % 10] || 'th'}`;
};

function inningsStats(events) {
  let runs = 0;
  let wickets = 0;
  let legal = 0;
  let extras = 0;
  const batters = new Map();
  const wicketsLog = [];
  let partnershipRuns = 0;
  let partnershipBalls = 0;
  let lastWicket = { first: null, second: null };

  for (const event of events) {
    const bat = batRunsOf(event);
    const extra = Number(event.extra_runs || 0);
    runs += bat + extra;
    extras += extra;
    if (isLegalBall(event)) legal += 1;

    const striker = batters.get(event.batter_id) || { runs: 0, balls: 0, fours: 0, sixes: 0 };
    striker.runs += bat;
    if (isFaced(event)) striker.balls += 1;
    if (isFour(event)) striker.fours += 1;
    if (isSix(event)) striker.sixes += 1;
    batters.set(event.batter_id, striker);

    const nonStriker = batters.get(event.non_striker_id) || {
      runs: 0,
      balls: 0,
      fours: 0,
      sixes: 0,
    };
    batters.set(event.non_striker_id, nonStriker);
    lastWicket = {
      first: { id: event.batter_id, ...striker },
      second: { id: event.non_striker_id, ...nonStriker },
    };

    partnershipRuns += bat + extra;
    if (isLegalBall(event)) partnershipBalls += 1;

    if (event.is_wicket) {
      if (countsAsWicket(event)) {
        wickets += 1;
        wicketsLog.push({
          number: wickets,
          runs: partnershipRuns,
          balls: partnershipBalls,
          first: { id: event.dismissed_player_id || event.batter_id, ...striker },
          second: lastWicket.second,
          extras,
        });
      }
      // Somebody who is absent never came in: the two at the crease go on.
      const out = event.dismissed_player_id || event.batter_id;
      if (out === event.batter_id || out === event.non_striker_id) {
        partnershipRuns = 0;
        partnershipBalls = 0;
      }
    }
  }

  return {
    runs,
    wickets,
    legal,
    extras,
    batters,
    wicketsLog,
  };
}

function topBatters(events, names, limit = 2) {
  const stats = inningsStats(events).batters;
  return [...stats.entries()]
    .filter(([, value]) => value.balls > 0 || value.runs > 0)
    .sort((a, b) => b[1].runs - a[1].runs)
    .slice(0, limit)
    .map(([id, value]) => ({
      id,
      name: names.get(id) || id,
      ...value,
    }));
}

export function buildMatchNotes({ match, innings, eventsByInnings, players = [] }) {
  const names = new Map(players.map((player) => [player.id, player.name]));
  const groups = [];
  const teamName = (id) => {
    const team = match.teams?.find?.((t) => t.id === id);
    return team?.name || id;
  };

  const startLabel = formatIst(match.created_at);
  const finished = ['completed', 'abandoned'].includes(match.status);
  const endLabel = formatIst(match.completed_at || match.updated_at || Date.now());

  innings.forEach((inn, index) => {
    const events = eventsByInnings[inn.id] || [];
    const stats = inningsStats(events);
    const overs = `${Math.floor(stats.legal / 6)}.${stats.legal % 6}`;
    const team = teamName(inn.batting_team_id);
    const top = topBatters(events, names, 2);
    const lines = [];

    if (index === 0) {
      lines.push(`Match started at ${startLabel}.`);
    } else {
      lines.push(`Innings started after the break.`);
    }

    // While an innings is being played only the score so far is a fact.
    const playing = index === innings.length - 1 && !finished;
    if (playing) {
      lines.push(`Score: ${team} - ${stats.runs}/${stats.wickets} in ${overs} overs`);
    } else if (index === 0) {
      const topLine = top.map((batter) => `${batter.name} ${batter.runs}`).join(', ');
      lines.push(
        `Innings Break: ${team} - ${stats.runs}/${stats.wickets} in ${overs} overs${topLine ? ` (${topLine})` : ''}`,
      );
    } else {
      lines.push(`${team}: ${stats.runs} runs in ${overs} overs, Extras ${stats.extras}`);
      for (const batter of top) {
        const boundary = `(${batter.fours} X 4, ${batter.sixes} X 6)`;
        lines.push(`${batter.name}: ${batter.runs} off ${batter.balls} balls ${boundary}`);
      }
    }

    const firstWicket = stats.wicketsLog[0];
    if (firstWicket && index > 0) {
      const one = firstWicket.first;
      const two = firstWicket.second;
      lines.push(
        `${ordinal(firstWicket.number)} Wicket: ${firstWicket.runs} runs in ${
          firstWicket.balls
        } balls (${one.name || names.get(one.id) || one.id} ${one.runs}(${one.balls}), ${
          two?.id ? names.get(two.id) || two.id : 'batter'
        } ${two?.runs ?? 0}(${two?.balls ?? 0}), Ex ${stats.extras})`,
      );
    }

    if (index === innings.length - 1 && finished) {
      const topLine = top.map((batter) => `${batter.name} ${batter.runs}`).join(', ');
      lines.push(
        `Final score: ${team} - ${stats.runs}/${stats.wickets} in ${overs} overs${topLine ? ` (${topLine})` : ''}`,
      );
      lines.push(`Match ended at ${endLabel}.`);
      if (match.result_text) lines.push(match.result_text);
    }

    groups.push({ title: team, lines });
  });

  return { groups, ai: false };
}

/** Optionally rewrites the notes with an LLM, keeping the facts intact. */
export async function enrichWithAi(notes) {
  const key = process.env.OPENAI_API_KEY;
  if (!key) return notes;
  try {
    const facts = notes.groups
      .map((group) => `${group.title}:\n- ${group.lines.join('\n- ')}`)
      .join('\n\n');
    const response = await fetch('https://api.openai.com/v1/chat/completions', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${key}`,
      },
      body: JSON.stringify({
        model: process.env.OPENAI_MODEL || 'gpt-4o-mini',
        temperature: 0.3,
        messages: [
          {
            role: 'system',
            content:
              'You are a cricket match reporter. Rewrite the provided facts as short, factual match notes. Never invent numbers, players or events. Keep one line per fact.',
          },
          { role: 'user', content: facts },
        ],
      }),
    });
    if (!response.ok) return notes;
    const data = await response.json();
    const text = data.choices?.[0]?.message?.content || '';
    if (!text.trim()) return notes;
    return {
      groups: notes.groups.map((group) => ({ ...group })),
      ai: true,
      summary: text.trim(),
    };
  } catch {
    return notes;
  }
}
