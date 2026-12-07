import { useCallback, useEffect, useMemo, useState } from 'react';
import { adminLogin, api, clearSession, defaultBase, fmtDate, persist, savedKey } from './api.js';
import Overlays from './Overlays.jsx';
import Scoring from './Scoring.jsx';
import DiscoveryAnalytics from './DiscoveryAnalytics.jsx';
import Badges from './Badges.jsx';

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
        <div className="logo">ðŸ</div>
        <h1>CrikApp Admin</h1>
        <p className="muted">Import overlays, manage tickers, score live matches.</p>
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
          {busy ? 'Signing inâ€¦' : 'Sign in'}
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
            placeholder="Riverside XI 42/1 (5.2) â€” Kabir 21*"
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
            {busy ? 'Creatingâ€¦' : 'Create'}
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
                  No tickers yet â€” create one above.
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
              <td>{m.score ? `${m.score.runs}/${m.score.wickets} (${m.score.overs})` : 'â€”'}</td>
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

/* -------------------------------------------------------------------- shell */

const TABS = [
  ['overview', 'Overview'],
  ['posts', 'Posts'],
  ['tickers', 'Tickers'],
  ['overlays', 'Overlays'],
  ['scoring', 'Scoring'],
  ['discovery', 'Discovery'],
  ['badges', 'Badges'],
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
    if (tab === 'overlays' || tab === 'scoring' || tab === 'discovery' || tab === 'badges') {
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
          <span>ðŸ</span> CrikApp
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
          OBS overlay â†—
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
              {loading ? 'Refreshingâ€¦' : 'Refresh'}
            </button>
          </div>
        </header>

        {!data && loading && <p className="muted">Loadingâ€¦</p>}
        {!data && !loading && <p className="muted">No data.</p>}

        {data && tab === 'overview' && <Overview data={data} />}
        {data && tab === 'posts' && <Posts rows={data} onChanged={load} notify={notify} />}
        {data && tab === 'tickers' && <Tickers rows={data} onChanged={load} notify={notify} base={base} />}
        {data && tab === 'overlays' && <Overlays base={base} notify={notify} />}
        {data && tab === 'scoring' && <Scoring base={base} notify={notify} />}
        {data && tab === 'discovery' && <DiscoveryAnalytics base={base} notify={notify} />}
        {data && tab === 'badges' && <Badges base={base} notify={notify} />}
        {data && tab === 'matches' && <Matches rows={data} onChanged={load} notify={notify} base={base} />}
        {data && tab === 'users' && <Users rows={data} />}
        {data && tab === 'orders' && <Orders rows={data} />}
      </main>

      <div className={`toast ${toast ? 'show' : ''}`}>{toast}</div>
    </div>
  );
}

