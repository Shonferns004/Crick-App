import { useCallback, useEffect, useMemo, useState } from 'react';
import { adminLogin, api, clearSession, defaultBase, fmtDate, persist, savedKey } from './api.js';
import Designer from './Designer.jsx';
import ThemeStudio from './ThemeStudio.jsx';
import ControlRoom from './ControlRoom.jsx';
import Packages from './Packages.jsx';

/* ------------------------------------------------------------------ login */

function Login({ onDone }) {
  const [base, setBase] = useState(defaultBase());
  const [key, setKey] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  async function submit(event) {
    event.preventDefault();
    setError('');
    setBusy(true);
    try {
      await adminLogin(base.replace(/\/+$/, ''), key.trim());
      persist(base.replace(/\/+$/, ''), key.trim());
      onDone();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="login-wrap">
      <form className="login-card" onSubmit={submit}>
        <div className="logo">🏏</div>
        <h1>CrikApp Admin</h1>
        <p className="muted">Moderate the feed, manage tickers, watch live matches.</p>
        <label>
          API base
          <input value={base} onChange={(e) => setBase(e.target.value)} placeholder="http://localhost:4000" />
        </label>
        <label>
          Admin key
          <input
            type="password"
            value={key}
            onChange={(e) => setKey(e.target.value)}
            placeholder="admin123"
            autoFocus
          />
        </label>
        <button className="primary" disabled={busy}>
          {busy ? 'Signing in…' : 'Sign in'}
        </button>
        <p className="error">{error}</p>
      </form>
    </div>
  );
}

/* ---------------------------------------------------------------- overview */

function Overview({ data }) {
  const cards = useMemo(
    () => [
      ['Users', data.users],
      ['Teams', data.teams],
      ['Matches', data.matches],
      ['Live now', data.liveMatches],
      ['Posts', data.posts],
      ['Hidden posts', data.hiddenPosts],
      ['Tickers', data.tickers],
      ['Active tickers', data.activeTickers],
      ['Orders', data.orders],
      ['Revenue', `Rs ${data.revenue}`],
    ],
    [data],
  );

  return (
    <>
      <div className="stats">
        {cards.map(([label, value]) => (
          <div className="stat" key={label}>
            <div className="v">{value}</div>
            <div className="l">{label}</div>
          </div>
        ))}
      </div>
      <div className="card">
        <h3>Recent matches</h3>
        {data.recentMatches.length === 0 && <p className="muted">No matches yet.</p>}
        {data.recentMatches.map((m) => (
          <div className="list-row" key={m.id}>
            <span className="mono">{m.id}</span>
            <span className={`badge ${m.status}`}>{m.status}</span>
            <span className="muted small">{fmtDate(m.created_at)}</span>
          </div>
        ))}
      </div>
    </>
  );
}

/* ------------------------------------------------------------------- posts */

function Posts({ rows, onChanged, notify }) {
  async function toggle(post) {
    try {
      await api(localStorage.getItem('crikapp_admin_base'), `/admin/posts/${post.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ hidden: !post.hidden }),
      });
      notify(post.hidden ? 'Post restored' : 'Post hidden');
      onChanged();
    } catch (err) {
      notify(err.message);
    }
  }

  async function remove(post) {
    if (!window.confirm('Delete this post permanently?')) return;
    try {
      await api(localStorage.getItem('crikapp_admin_base'), `/admin/posts/${post.id}`, { method: 'DELETE' });
      notify('Post deleted');
      onChanged();
    } catch (err) {
      notify(err.message);
    }
  }

  return (
    <div className="card">
      <h3>All posts</h3>
      <table>
        <thead>
          <tr>
            <th>Kind</th>
            <th>Author</th>
            <th>Title</th>
            <th>Likes</th>
            <th>Status</th>
            <th />
          </tr>
        </thead>
        <tbody>
          {rows.map((p) => (
            <tr key={p.id}>
              <td>
                <span className="badge setup">{p.kind}</span>
              </td>
              <td>{p.author}</td>
              <td>
                <strong>{p.title}</strong>
                <div className="muted small clamp">{p.body}</div>
              </td>
              <td>{p.likes}</td>
              <td>{p.hidden ? <span className="badge hiddenp">hidden</span> : <span className="badge completed">visible</span>}</td>
              <td className="row-actions">
                <button onClick={() => toggle(p)}>{p.hidden ? 'Unhide' : 'Hide'}</button>
                <button className="danger" onClick={() => remove(p)}>
                  Delete
                </button>
              </td>
            </tr>
          ))}
          {rows.length === 0 && (
            <tr>
              <td colSpan="6" className="muted">
                No posts yet.
              </td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

/* ----------------------------------------------------------------- tickers */

function Tickers({ rows, onChanged, notify, base }) {
  const [text, setText] = useState('');
  const [kind, setKind] = useState('news');
  const [order, setOrder] = useState(0);
  const [busy, setBusy] = useState(false);

  async function create(event) {
    event.preventDefault();
    if (!text.trim()) return;
    setBusy(true);
    try {
      await api(base, '/admin/tickers', {
        method: 'POST',
        body: JSON.stringify({ text: text.trim(), kind, sortOrder: Number(order) || 0 }),
      });
      setText('');
      notify('Ticker created');
      onChanged();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }

  async function toggle(ticker) {
    try {
      await api(base, `/admin/tickers/${ticker.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ active: !ticker.active }),
      });
      notify('Ticker updated');
      onChanged();
    } catch (err) {
      notify(err.message);
    }
  }

  async function remove(ticker) {
    if (!window.confirm('Delete this ticker?')) return;
    try {
      await api(base, `/admin/tickers/${ticker.id}`, { method: 'DELETE' });
      notify('Ticker deleted');
      onChanged();
    } catch (err) {
      notify(err.message);
    }
  }

  return (
    <>
      <div className="card" style={{ marginBottom: 16 }}>
        <h3>New ticker</h3>
        <form className="ticker-form" onSubmit={create}>
          <input
            value={text}
            onChange={(e) => setText(e.target.value)}
            placeholder="Riverside XI 42/1 (5.2) — Kabir 21*"
            maxLength={140}
          />
          <select value={kind} onChange={(e) => setKind(e.target.value)}>
            <option value="news">news</option>
            <option value="score">score</option>
            <option value="promo">promo</option>
          </select>
          <input
            className="order"
            type="number"
            value={order}
            onChange={(e) => setOrder(e.target.value)}
            title="Sort order"
          />
          <button className="primary" disabled={busy}>
            {busy ? 'Creating…' : 'Create'}
          </button>
        </form>
        <p className="muted small">Active tickers scroll in the app's top strip, ordered by sort order.</p>
      </div>

      <div className="card">
        <h3>All tickers</h3>
        <table>
          <thead>
            <tr>
              <th>Text</th>
              <th>Kind</th>
              <th>Order</th>
              <th>Status</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {rows.map((t) => (
              <tr key={t.id}>
                <td>{t.text}</td>
                <td>
                  <span className="badge setup">{t.kind}</span>
                </td>
                <td>{t.sort_order}</td>
                <td>{t.active ? <span className="badge completed">active</span> : <span className="badge hiddenp">off</span>}</td>
                <td className="row-actions">
                  <button onClick={() => toggle(t)}>{t.active ? 'Turn off' : 'Turn on'}</button>
                  <button className="danger" onClick={() => remove(t)}>
                    Delete
                  </button>
                </td>
              </tr>
            ))}
            {rows.length === 0 && (
              <tr>
                <td colSpan="5" className="muted">
                  No tickers yet — create one above.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </>
  );
}

/* ----------------------------------------------------------------- matches */

function Matches({ rows, onChanged, notify, base }) {
  const [draft, setDraft] = useState({});

  async function save(match) {
    const status = draft[match.matchId] || match.status;
    try {
      await api(base, `/admin/matches/${match.matchId}`, {
        method: 'PATCH',
        body: JSON.stringify({ status }),
      });
      notify('Match status updated');
      onChanged();
    } catch (err) {
      notify(err.message);
    }
  }

  return (
    <div className="card">
      <h3>Matches</h3>
      <table>
        <thead>
          <tr>
            <th>Match</th>
            <th>Status</th>
            <th>Score</th>
            <th>Venue</th>
            <th />
          </tr>
        </thead>
        <tbody>
          {rows.map((m) => (
            <tr key={m.matchId}>
              <td>
                {m.teamA?.shortName ?? '?'} v {m.teamB?.shortName ?? '?'}
                <div className="muted small mono">{m.matchId}</div>
              </td>
              <td>
                <span className={`badge ${m.status}`}>{m.status}</span>
              </td>
              <td>{m.score ? `${m.score.runs}/${m.score.wickets} (${m.score.overs})` : '—'}</td>
              <td className="muted small">{m.venue ?? ''}</td>
              <td className="row-actions">
                <select
                  value={draft[m.matchId] || m.status}
                  onChange={(e) => setDraft({ ...draft, [m.matchId]: e.target.value })}
                >
                  {['setup', 'live', 'completed', 'abandoned'].map((s) => (
                    <option key={s} value={s}>
                      {s}
                    </option>
                  ))}
                </select>
                <button onClick={() => save(m)}>Save</button>
              </td>
            </tr>
          ))}
          {rows.length === 0 && (
            <tr>
              <td colSpan="5" className="muted">
                No matches yet.
              </td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

/* ------------------------------------------------------------ users/orders */

function Users({ rows }) {
  return (
    <div className="card">
      <h3>Users</h3>
      <table>
        <thead>
          <tr>
            <th>Name</th>
            <th>Email</th>
            <th>Role</th>
            <th>Joined</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((u) => (
            <tr key={u.id}>
              <td>{u.name}</td>
              <td className="muted">{u.email}</td>
              <td>
                <span className="badge setup">{u.role}</span>
              </td>
              <td className="muted small">{fmtDate(u.created_at)}</td>
            </tr>
          ))}
          {rows.length === 0 && (
            <tr>
              <td colSpan="4" className="muted">
                No users yet.
              </td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

function Orders({ rows }) {
  return (
    <div className="card">
      <h3>Orders</h3>
      <table>
        <thead>
          <tr>
            <th>Order</th>
            <th>Total</th>
            <th>Items</th>
            <th>Created</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((o) => (
            <tr key={o.id}>
              <td className="mono">{o.id}</td>
              <td>Rs {o.total}</td>
              <td className="muted small">{o.items_json}</td>
              <td className="muted small">{fmtDate(o.created_at)}</td>
            </tr>
          ))}
          {rows.length === 0 && (
            <tr>
              <td colSpan="4" className="muted">
                No orders yet.
              </td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

/* ---------------------------------------------------------------- graphics */

function Graphics({ rows, onChanged, notify, base }) {
  const [name, setName] = useState('');
  const [type, setType] = useState('banner');
  const [text, setText] = useState('OUT');
  const [subtext, setSubtext] = useState('');
  const [footer, setFooter] = useState('{batting} need {need} runs');
  const [accent, setAccent] = useState('#e21c28');
  const [layout, setLayout] = useState('broadcast');
  const [sponsor, setSponsor] = useState('CRIKAPP');
  const [tag, setTag] = useState('LIVE');
  const [showMeta, setShowMeta] = useState(true);
  const [showSponsor, setShowSponsor] = useState(true);
  const [html, setHtml] = useState(
    '<div class="ov">\n  <div class="teams">{{teamAShort}} v {{teamBShort}}</div>\n  <div class="score">{{score}} <span>({{overs}})</span></div>\n  <div class="bat">{{batter1}} {{batter1Runs}} ({{batter1Balls}})</div>\n  <div class="foot">{{battingTeam}} need {{need}} in {{balls}} balls</div>\n</div>',
  );
  const [css, setCss] = useState(
    '.ov{position:absolute;left:48px;bottom:48px;padding:16px 22px;background:rgba(10,12,14,.92);border-left:5px solid #e21c28;border-radius:8px;color:#fff;font-family:system-ui}\n.ov .teams{font-size:11px;letter-spacing:.14em;color:#8b949e}\n.ov .score{font-size:40px;font-weight:900}\n.ov .score span{font-size:14px;color:#8b949e}\n.ov .bat{font-size:13px;font-weight:700}\n.ov .foot{margin-top:8px;font-size:11px;color:#e8a317}',
  );
  const [busy, setBusy] = useState(false);

  async function create(event) {
    event.preventDefault();
    if (!name.trim()) return;
    setBusy(true);
    const config =
      type === 'summary'
        ? { title: text, subtitle: subtext, footer, accent }
        : type === 'banner'
          ? { text, subtext, accent }
          : type === 'scorebar'
            ? { accent, layout, sponsor, showMeta, showSponsor }
            : type === 'custom'
              ? { html, css }
              : { accent, tag };
    try {
      await api(base, '/admin/graphics', {
        method: 'POST',
        body: JSON.stringify({ name: name.trim(), type, config, active: true }),
      });
      setName('');
      notify('Graphic created');
      onChanged();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }

  async function toggle(g) {
    try {
      await api(base, `/admin/graphics/${g.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ active: !g.active }),
      });
      notify('Updated');
      onChanged();
    } catch (err) {
      notify(err.message);
    }
  }

  async function remove(g) {
    if (!window.confirm('Delete this graphic?')) return;
    try {
      await api(base, `/admin/graphics/${g.id}`, { method: 'DELETE' });
      notify('Deleted');
      onChanged();
    } catch (err) {
      notify(err.message);
    }
  }

  return (
    <>
      <div className="card" style={{ marginBottom: 16 }}>
        <h3>New graphic</h3>
        <form className="ticker-form" onSubmit={create}>
          <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Name (e.g. OUT banner)" />
          <select value={type} onChange={(e) => setType(e.target.value)}>
            <option value="banner">Announcement (OUT)</option>
            <option value="summary">Match summary card</option>
            <option value="scorebar">Broadcast scorebar</option>
            <option value="ticker">Ticker only</option>
            <option value="custom">Custom (HTML/CSS)</option>
          </select>
          <input
            value={text}
            onChange={(e) => setText(e.target.value)}
            placeholder={type === 'summary' ? 'Title' : 'Big text'}
          />
          <input
            value={subtext}
            onChange={(e) => setSubtext(e.target.value)}
            placeholder={type === 'summary' ? 'Subtitle' : 'Sub text'}
          />
          {type === 'summary' && (
            <input value={footer} onChange={(e) => setFooter(e.target.value)} placeholder="Footer ({need} {rrr})" />
          )}
          {type === 'scorebar' && (
            <>
              <select value={layout} onChange={(e) => setLayout(e.target.value)}>
                <option value="broadcast">Broadcast</option>
                <option value="compact">Compact</option>
              </select>
              <input value={sponsor} onChange={(e) => setSponsor(e.target.value)} placeholder="Sponsor" style={{ width: 130 }} />
              <label className="inline-check">
                <input type="checkbox" checked={showMeta} onChange={(e) => setShowMeta(e.target.checked)} /> Meta
              </label>
              <label className="inline-check">
                <input type="checkbox" checked={showSponsor} onChange={(e) => setShowSponsor(e.target.checked)} /> Sponsor
              </label>
            </>
          )}
          {type === 'ticker' && (
            <input value={tag} onChange={(e) => setTag(e.target.value)} placeholder="Tag (LIVE)" style={{ width: 110 }} />
          )}
          <input value={accent} onChange={(e) => setAccent(e.target.value)} style={{ width: 110 }} />
          {type === 'custom' && (
            <>
              <textarea className="code" value={html} onChange={(e) => setHtml(e.target.value)} rows={7} spellCheck={false} />
              <textarea className="code" value={css} onChange={(e) => setCss(e.target.value)} rows={6} spellCheck={false} />
            </>
          )}
          <button className="primary" disabled={busy}>
            {busy ? 'Creating…' : 'Create'}
          </button>
        </form>
        <p className="muted small">
          Open a graphic in OBS with its URL: <code>{base}/overlay/?graphic=&lt;id&gt;</code>
        </p>
        {type === 'custom' && (
          <p className="muted small">
            Tokens: <code>{'{{teamA}} {{teamB}} {{teamAShort}} {{teamBShort}} {{battingTeam}} {{bowlingTeam}} {{score}} {{runs}} {{wickets}} {{overs}} {{crr}} {{target}} {{need}} {{balls}} {{rrr}} {{batter1}} {{batter1Runs}} {{batter1Balls}} {{batter2}} {{batter2Runs}} {{batter2Balls}} {{bowler}} {{bowlerFig}} {{partnership}} {{sixes}} {{overBalls}}'}</code>
          </p>
        )}
      </div>

      <div className="card">
        <h3>All graphics</h3>
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Type</th>
              <th>Status</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {rows.map((g) => (
              <tr key={g.id}>
                <td>{g.name}</td>
                <td>
                  <span className="badge setup">{g.type}</span>
                </td>
                <td>{g.active ? <span className="badge completed">active</span> : <span className="badge hiddenp">off</span>}</td>
                <td className="row-actions">
                  <a className="btn-link" href={`${base}/overlay/?graphic=${g.id}&preview=1`} target="_blank" rel="noreferrer">
                    Preview ↗
                  </a>
                  <button onClick={() => toggle(g)}>{g.active ? 'Turn off' : 'Turn on'}</button>
                  <button className="danger" onClick={() => remove(g)}>
                    Delete
                  </button>
                </td>
              </tr>
            ))}
            {rows.length === 0 && (
              <tr>
                <td colSpan="4" className="muted">
                  No graphics yet.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </>
  );
}

/* -------------------------------------------------------------------- shell */

const TABS = [
  ['overview', 'Overview'],
  ['posts', 'Posts'],
  ['tickers', 'Tickers'],
  ['graphics', 'Graphics'],
  ['themes', 'Themes'],
  ['control', 'Control Room'],
  ['packages', 'Packages'],
  ['designer', 'Designer'],
  ['matches', 'Matches'],
  ['users', 'Users'],
  ['orders', 'Orders'],
];

export default function App() {
  const [authed, setAuthed] = useState(Boolean(savedKey()));
  const [tab, setTab] = useState('overview');
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(false);
  const [toast, setToast] = useState('');
  const base = useMemo(defaultBase, []);

  const notify = useCallback((message) => {
    setToast(message);
    window.clearTimeout(notify.timer);
    notify.timer = window.setTimeout(() => setToast(''), 2400);
  }, []);

  const load = useCallback(async () => {
    if (!authed) return;
    if (tab === 'designer' || tab === 'themes' || tab === 'control' || tab === 'packages') {
      setData([]);
      setLoading(false);
      return;
    }
    setLoading(true);
    try {
      const paths = {
        overview: '/admin/overview',
        posts: '/admin/posts',
        tickers: '/admin/tickers',
        graphics: '/admin/graphics',
        matches: '/admin/matches',
        users: '/admin/users',
        orders: '/admin/orders',
      };
      const result = await api(base, paths[tab]);
      setData(result);
    } catch (err) {
      if (err.status === 401) {
        clearSession();
        setAuthed(false);
      } else {
        notify(err.message);
      }
    } finally {
      setLoading(false);
    }
  }, [authed, base, tab, notify]);

  useEffect(() => {
    load();
  }, [load]);

  if (!authed) {
    return (
      <Login
        onDone={() => {
          setAuthed(true);
          setTab('overview');
        }}
      />
    );
  }

  return (
    <div className="app">
      <aside className="sidebar">
        <div className="brand">
          <span>🏏</span> CrikApp
        </div>
        <nav>
          {TABS.map(([id, label]) => (
            <button
              key={id}
              className={`nav ${tab === id ? 'active' : ''}`}
              onClick={() => {
                setData(null);
                setTab(id);
              }}
            >
              {label}
            </button>
          ))}
        </nav>
        <a
          className="nav overlay-link"
          href={`${base}/overlay/setup.html`}
          target="_blank"
          rel="noreferrer"
        >
          OBS overlay ↗
        </a>
        <button
          className="logout"
          onClick={() => {
            clearSession();
            setAuthed(false);
          }}
        >
          Sign out
        </button>
      </aside>

      <main>
        <header className="topbar">
          <h2>{TABS.find(([id]) => id === tab)?.[1]}</h2>
          <div className="top-actions">
            <span className="muted small">{base}</span>
            <button onClick={load} disabled={loading}>
              {loading ? 'Refreshing…' : 'Refresh'}
            </button>
          </div>
        </header>

        {!data && loading && <p className="muted">Loading…</p>}
        {!data && !loading && <p className="muted">No data.</p>}

        {data && tab === 'overview' && <Overview data={data} />}
        {data && tab === 'posts' && <Posts rows={data} onChanged={load} notify={notify} />}
        {data && tab === 'tickers' && <Tickers rows={data} onChanged={load} notify={notify} base={base} />}
        {data && tab === 'graphics' && <Graphics rows={data} onChanged={load} notify={notify} base={base} />}
        {data && tab === 'themes' && <ThemeStudio base={base} notify={notify} />}
        {data && tab === 'control' && <ControlRoom base={base} notify={notify} />}
        {data && tab === 'packages' && <Packages base={base} notify={notify} />}
        {data && tab === 'designer' && <Designer base={base} notify={notify} onSaved={load} />}
        {data && tab === 'matches' && <Matches rows={data} onChanged={load} notify={notify} base={base} />}
        {data && tab === 'users' && <Users rows={data} />}
        {data && tab === 'orders' && <Orders rows={data} />}
      </main>

      <div className={`toast ${toast ? 'show' : ''}`}>{toast}</div>
    </div>
  );
}
