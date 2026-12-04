import bcrypt from 'bcryptjs';
import { initDb, many, newId, now, one, pool, q } from './db.js';
import { seedDefaultThemes } from './theme_service.js';
import { seedStarterPackage } from './packages.js';

await initDb();

if (!(await one('SELECT id FROM users LIMIT 1'))) {
  const demo = {
    id: newId('u_'),
    name: 'Demo Player',
    email: 'demo@crikapp.dev',
    password_hash: bcrypt.hashSync('demo1234', 10),
    role: 'player',
    created_at: now(),
  };
  await q(
    'INSERT INTO users (id, name, email, password_hash, role, created_at) VALUES ($1,$2,$3,$4,$5,$6)',
    [demo.id, demo.name, demo.email, demo.password_hash, demo.role, demo.created_at],
  );
  console.log('user    demo@crikapp.dev / demo1234');
}

const teams = [
  { name: 'Riverside XI', short: 'RXI', color: 0x0b6b3a, players: ['Kabir Shah', 'Arjun Mehta', 'Dev Patel', 'Rohan Iyer', 'Sameer Rao', 'Nikhil Desai'] },
  { name: 'Green Park CC', short: 'GPC', color: 0x1f6feb, players: ['Aditya Nair', 'Vikram Singh', 'Imran Khan', 'Yash Joshi', 'Manav Gupta', 'Rahul Verma'] },
];

const teamIds = [];
for (const t of teams) {
  const existing = await one('SELECT id FROM teams WHERE name = $1', [t.name]);
  if (existing) {
    teamIds.push(existing.id);
    continue;
  }
  const id = newId('t_');
  await q('INSERT INTO teams (id, name, short_name, color, created_at) VALUES ($1,$2,$3,$4,$5)', [
    id, t.name, t.short, t.color, now(),
  ]);
  for (const p of t.players) {
    await q('INSERT INTO players (id, name, team_id, role, created_at) VALUES ($1,$2,$3,$4,$5)', [
      newId('pl_'), p, id, 'batter', now(),
    ]);
  }
  teamIds.push(id);
}

if (!(await one('SELECT id FROM matches LIMIT 1'))) {
  const matchId = newId('m_');
  await q(
    'INSERT INTO matches (id, team_a_id, team_b_id, overs, venue, status, result_text, created_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8)',
    [matchId, teamIds[0], teamIds[1], 20, 'Oval Maidan', 'live', '', now()],
  );

  const inningsId = `${matchId}_i1`;
  await q(
    'INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target) VALUES ($1,$2,1,$3,$4,NULL)',
    [inningsId, matchId, teamIds[0], teamIds[1]],
  );

  const batters = (await many('SELECT id FROM players WHERE team_id = $1 ORDER BY created_at', [teamIds[0]])).map((r) => r.id);
  const bowlers = (await many('SELECT id FROM players WHERE team_id = $1 ORDER BY created_at', [teamIds[1]])).map((r) => r.id);
  const balls = [1, 4, 0, 6, 2, 1, 0, 4, 1, 1, 6, 0, 1, 2];

  for (let i = 0; i < balls.length; i += 1) {
    const striker = i % 2 === 0 ? batters[0] : batters[1];
    const nonStriker = i % 2 === 0 ? batters[1] : batters[0];
    await q(
      `INSERT INTO ball_events
        (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type, is_wicket, wicket_type, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,0,'none',0,NULL,$8)`,
      [newId('e_'), inningsId, i + 1, striker, nonStriker, bowlers[i < 7 ? 0 : 1], balls[i], now()],
    );
  }
  console.log('match   1 live match with 14 balls (Riverside XI vs Green Park CC)');
}

if (!(await one('SELECT id FROM posts LIMIT 1'))) {
  const posts = [
    ['community', 'Riverside XI', 'Sunday league result', 'Chased 148 in 18.2 overs. Kabir 64* off 41, and the new ball pair bowled 6 maidens between them.', null],
    ['community', 'Nadia K.', 'Looking for a scorer this weekend', 'U-16 district match at Oval Maidan, Saturday 9am. Phone scoring is fine, we will share the link.', null],
    ['looking', 'Sunil R.', 'Left-arm spinner available', 'Available for club matches in and around Pune on weekends. 24 wickets last season, can bat at 8.', 'players'],
    ['looking', 'Green Park CC', 'Need an umpire, Sunday 10am', 'Friendly 25-over game. Ground is booked, we cover travel and lunch.', 'umpire'],
  ];
  for (const [kind, author, title, body, tag] of posts) {
    await q(
      'INSERT INTO posts (id, kind, author, title, body, tag, likes, hidden, created_at) VALUES ($1,$2,$3,$4,$5,$6,$7,0,$8)',
      [newId('p_'), kind, author, title, body, tag, Math.floor(Math.random() * 20), now()],
    );
  }
  console.log('posts   4 seeded posts');
}

if (!(await one('SELECT id FROM products LIMIT 1'))) {
  const products = [
    ['English Willow Bat', 'Bats', 8499, '🏏'],
    ['Kashmir Willow Bat', 'Bats', 1899, '🏏'],
    ['Leather Match Ball', 'Balls', 899, '🔴'],
    ['Practice Ball (3 pack)', 'Balls', 649, '🟠'],
    ['Batting Pads', 'Protection', 2499, '🦵'],
    ['Batting Gloves', 'Protection', 1799, '🧤'],
    ['Steel Grill Helmet', 'Protection', 3299, '⛑️'],
    ['Full Kit Bag', 'Kits', 5999, '🎒'],
    ['Spike Shoes', 'Footwear', 2899, '👟'],
    ['Stump Set', 'Ground', 1499, '🏁'],
  ];
  for (const [name, category, price, icon] of products) {
    await q('INSERT INTO products (id, name, category, price, icon) VALUES ($1,$2,$3,$4,$5)', [
      newId('pr_'), name, category, price, icon,
    ]);
  }
  console.log('store   10 seeded products');
}

if (!(await one('SELECT id FROM tickers LIMIT 1'))) {
  const tickers = [
    ['Riverside XI 29/0 (2.2) - Kabir 18*', 'score', 1],
    ['Monsoon T20 league registration is open', 'news', 2],
    ['Pro members get free delivery in the store', 'promo', 3],
  ];
  for (const [text, kind, sortOrder] of tickers) {
    await q(
      'INSERT INTO tickers (id, text, kind, active, sort_order, created_at) VALUES ($1,$2,$3,1,$4,$5)',
      [newId('tk_'), text, kind, sortOrder, now()],
    );
  }
  console.log('tickers 3 seeded');
}

if (!(await one('SELECT id FROM graphics LIMIT 1'))) {
  const graphics = [
    {
      name: 'OUT announcement',
      type: 'banner',
      config: { text: 'OUT', subtext: 'WICKET', accent: '#e21c28' },
    },
    {
      name: 'Match summary card',
      type: 'summary',
      config: {
        title: 'MATCH SUMMARY',
        subtitle: '',
        footer: '{batting} need {need} runs in {balls} balls',
        accent: '#e21c28',
      },
    },
  ];
  for (const g of graphics) {
    await q('INSERT INTO graphics (id, name, type, config, active, created_at) VALUES ($1,$2,$3,$4,1,$5)', [
      newId('gr_'), g.name, g.type, JSON.stringify(g.config), now(),
    ]);
  }
  console.log('graphics 2 seeded');
}

await seedDefaultThemes();
await seedStarterPackage();

console.log('seed complete');
await pool.end();
