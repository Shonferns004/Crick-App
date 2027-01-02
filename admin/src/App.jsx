import { useCallback, useEffect, useMemo, useState } from 'react';
import { adminLogin, api, clearSession, defaultBase, fmtDate, persist, savedKey } from './api.js';
import Overlays from './Overlays.jsx';
import Scoring from './Scoring.jsx';
import WhatsApp from './WhatsApp.jsx';
import WhatsAppV2 from './WhatsAppV2.jsx';
import { EntitlementsTab, ModerationTab, StreamsTab, TournamentsTab } from './CommunityOps.jsx';
import CommunityLists from './CommunityLists.jsx';
import DemoData from './DemoData.jsx';
import Officials from './Officials.jsx';
import DiscoveryAnalytics from './DiscoveryAnalytics.jsx';
import Badges from './Badges.jsx';
import { Icon, BrandMark } from './icons.jsx';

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
      const clean = base.trim().replace(/\/+$/, '');
      await adminLogin(clean, key.trim());
      persist(clean, key.trim());
      onDone(clean);
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="login">
      <form className="login-card" onSubmit={submit}>
        <div className="login-brand">
          <BrandMark size={30} />
          <div className="login-brand-text">
            <strong>ActiScore</strong>
            <span>Admin console</span>
          </div>
        </div>

        <div>
          <h1 className="login-title">Sign in to the control room.</h1>
          <p className="login-sub">Score matches, import OBS overlays and run the live app from one desk.</p>
        </div>

        <div className="login-form">
          <label className="field">
            <span className="field-label">API base</span>
            <input
              value={base}
              onChange={(e) => setBase(e.target.value)}
              placeholder="http://localhost:4000"
              autoComplete="url"
            />
          </label>
          <label className="field">
            <span className="field-label">Admin key</span>
            <input
              type="password"
              value={key}
              onChange={(e) => setKey(e.target.value)}
              placeholder="admin123"
              autoComplete="current-password"
              autoFocus
            />
          </label>
          {error && <p className="error" role="alert">{error}</p>}
          <button className="btn btn-primary btn-block" disabled={busy}>
            {busy ? 'Signing in…' : 'Sign in'}
          </button>
        </div>

        <p className="login-foot">
          <Icon name="key" size={12} /> The key is stored in this browser only.
        </p>
      </form>
    </div>
  );
}

/* ---------------------------------------------------------------- overview */

function Overview({ data, base, go, onOpenSetup, onChanged, notify }) {
  const recent = data.recentMatches ?? [];
  const money = (value) => Number(value || 0).toLocaleString();
  const cards = [
    ['Users', data.users, `${data.teams} teams`],
    ['Live now', data.liveMatches, data.liveMatches ? 'on air' : 'no fixture live'],
    ['Matches', data.matches, 'in catalogue'],
    ['Posts', data.posts, `${data.hiddenPosts} hidden`],
    ['Active tickers', data.activeTickers, `${data.tickers} total`],
    ['Orders', data.orders, 'store orders'],
    ['Revenue', `Rs ${money(data.revenue)}`, 'all time'],
    ['Teams', data.teams, 'registered sides'],
    ['Hidden posts', data.hiddenPosts, 'moderated'],
    ['Tickers', data.tickers, 'in queue'],
  ];

  const jumps = [
    { id: 'scoring', action: () => go('scoring'), icon: 'scoring', title: 'Score a live match', sub: 'Balls, extras, wickets and undo' },
    { id: 'overlays', action: () => go('overlays'), icon: 'overlays', title: 'Import an OBS overlay', sub: 'ZIP package to browser source' },
    { id: 'setup', action: onOpenSetup, icon: 'overlays', title: 'Configure the built-in scorebar', sub: 'Ticker, position, theme and URL' },
    { id: 'tickers', action: () => go('tickers'), icon: 'tickers', title: 'Write a ticker line', sub: 'Scrolling news, scores and promos' },
    { id: 'posts', action: () => go('posts'), icon: 'posts', title: 'Review community posts', sub: 'Hide or delete reported content' },
  ];

  return (
    <>
      <div className="readout">
        {cards.map(([label, value, note]) => (
          <div className="readout-cell" key={label}>
            <span className="readout-label">{label}</span>
            <div className={`readout-value${label === 'Live now' && Number(value) > 0 ? ' live' : ''}`}>{value ?? 0}</div>
            <span className="readout-note">{note}</span>
          </div>
        ))}
      </div>

      <DemoData base={base} notify={notify} onChanged={onChanged} />

      <div className="layout-main">
        <section className="panel">
          <div className="panel-head">
            <div>
              <h2 className="panel-title">Recent matches</h2>
              <p className="panel-sub">Newest fixtures created in the app.</p>
            </div>
            <div className="panel-actions">
              <span className="count-chip">{recent.length}</span>
            </div>
          </div>
          {recent.length === 0 ? (
            <div className="empty">
              <span className="empty-icon"><Icon name="matches" size={16} /></span>
              <strong>No matches yet</strong>
              <p>Fixtures appear here as soon as the app creates them. Score the first one from Live scoring.</p>
            </div>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Match</th>
                    <th>Status</th>
                    <th>Created</th>
                  </tr>
                </thead>
                <tbody>
                  {recent.map((m) => (
                    <tr key={m.id}>
                      <td className="id-cell">{m.id}</td>
                      <td><span className={`badge ${m.status}`}>{m.status}</span></td>
                      <td className="muted small tabular">{fmtDate(m.created_at)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>

        <div className="stack">
          <section className="panel">
            <div className="panel-head">
              <h2 className="panel-title">Jump back in</h2>
            </div>
            {jumps.map((item) => (
              <button key={item.id} className="action-row" onClick={item.action}>
                <span className="action-icon"><Icon name={item.icon} size={14} /></span>
                <span className="action-text">
                  <strong>{item.title}</strong>
                  <span>{item.sub}</span>
                </span>
                <Icon className="action-go" name="arrowRight" size={14} />
              </button>
            ))}
          </section>

          <section className="panel">
            <div className="panel-head">
              <h2 className="panel-title">Signal</h2>
              <div className="panel-actions">
                <span className="badge completed">Connected</span>
              </div>
            </div>
            <div className="signal-row">
              <span className="signal-dot" />
              <span className="signal-label">API</span>
              <span className="signal-value mono" title={base}>{base}</span>
            </div>
            <div className="signal-row">
              <span className={`signal-dot ${data.liveMatches ? 'live' : 'idle'}`} />
              <span className="signal-label">Live now</span>
              <span className="signal-value">{data.liveMatches ? `${data.liveMatches} match${data.liveMatches === 1 ? '' : 'es'} on air` : 'No fixture live'}</span>
            </div>
            <div className="signal-row">
              <span className={`signal-dot ${data.activeTickers ? 'warn' : 'idle'}`} />
              <span className="signal-label">Tickers</span>
              <span className="signal-value">{data.activeTickers} active of {data.tickers}</span>
            </div>
            <div className="signal-row">
              <span className="signal-dot" />
              <span className="signal-label">Revenue</span>
              <span className="signal-value tabular">Rs {money(data.revenue)} across {data.orders} orders</span>
            </div>
          </section>
        </div>
      </div>
    </>
  );
}

/* ------------------------------------------------------------------- posts */

function Posts({ rows, onChanged, notify }) {
  const hidden = rows.filter((p) => p.hidden).length;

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
    <section className="panel">
      <div className="panel-head">
        <div>
          <h2 className="panel-title">Community and looking-for posts</h2>
          <p className="panel-sub">Hiding pulls a post from every feed without deleting the record.</p>
        </div>
        <div className="panel-actions">
          <span className="count-chip">{rows.length} total</span>
          <span className="count-chip">{hidden} hidden</span>
        </div>
      </div>
      {rows.length === 0 ? (
        <div className="empty">
          <span className="empty-icon"><Icon name="posts" size={16} /></span>
          <strong>No posts yet</strong>
          <p>Community and looking-for posts appear here as soon as users publish them.</p>
        </div>
      ) : (
        <div className="table-wrap">
          <table className="table">
            <thead>
              <tr>
                <th>Kind</th>
                <th>Author</th>
                <th>Post</th>
                <th className="right">Likes</th>
                <th>Status</th>
                <th className="right">Actions</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((p) => (
                <tr key={p.id}>
                  <td><span className="badge setup">{p.kind}</span></td>
                  <td>{p.author}</td>
                  <td className="title-cell" style={{ maxWidth: 520 }}>
                    <strong>{p.title}</strong>
                    <div className="muted small clamp">{p.body}</div>
                  </td>
                  <td className="right tabular">{p.likes}</td>
                  <td>
                    {p.hidden
                      ? <span className="badge hiddenp">hidden</span>
                      : <span className="badge completed">visible</span>}
                  </td>
                  <td>
                    <div className="cell-actions">
                      <button className="btn btn-sm" onClick={() => toggle(p)}>
                        <Icon name={p.hidden ? 'eye' : 'eyeOff'} />
                        {p.hidden ? 'Unhide' : 'Hide'}
                      </button>
                      <button className="btn btn-sm btn-danger" onClick={() => remove(p)}>
                        <Icon name="trash" />
                        Delete
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

/* ----------------------------------------------------------------- tickers */

function Tickers({ rows, onChanged, notify, base }) {
  const [text, setText] = useState('');
  const [kind, setKind] = useState('news');
  const [order, setOrder] = useState(0);
  const [busy, setBusy] = useState(false);
  const active = rows.filter((t) => t.active).length;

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
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">New ticker line</h2>
            <p className="panel-sub">The line goes live the moment you create it and turn it on.</p>
          </div>
        </div>
        <div className="panel-body">
          <form className="ticker-form" onSubmit={create}>
            <label className="field">
              <span className="field-label">Text</span>
              <input
                value={text}
                onChange={(e) => setText(e.target.value)}
                placeholder="Riverside XI 42/1 (5.2) — Kabir 21*"
                maxLength={140}
              />
            </label>
            <label className="field">
              <span className="field-label">Kind</span>
              <select value={kind} onChange={(e) => setKind(e.target.value)}>
                <option value="news">news</option>
                <option value="score">score</option>
                <option value="promo">promo</option>
              </select>
            </label>
            <label className="field">
              <span className="field-label">Order</span>
              <input
                type="number"
                value={order}
                onChange={(e) => setOrder(e.target.value)}
                title="Sort order"
              />
            </label>
            <button className="btn btn-primary" disabled={busy}>
              {busy ? 'Creating…' : 'Create'}
            </button>
          </form>
        </div>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Ticker queue</h2>
            <p className="panel-sub">Turn a line off to stop it broadcasting without losing the copy.</p>
          </div>
          <div className="panel-actions">
            <span className="count-chip">{active} active</span>
            <span className="count-chip">{rows.length} total</span>
          </div>
        </div>
        {rows.length === 0 ? (
          <div className="empty">
            <span className="empty-icon"><Icon name="tickers" size={16} /></span>
            <strong>No tickers yet</strong>
            <p>Create the first line above, then turn it on to scroll it in the app.</p>
          </div>
        ) : (
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>Text</th>
                  <th>Kind</th>
                  <th>Order</th>
                  <th>Status</th>
                  <th className="right">Actions</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((t) => (
                  <tr key={t.id}>
                    <td className="title-cell" style={{ maxWidth: 560 }}>{t.text}</td>
                    <td><span className="badge setup">{t.kind}</span></td>
                    <td className="tabular">{t.sort_order}</td>
                    <td>{t.active ? <span className="badge completed">active</span> : <span className="badge hiddenp">off</span>}</td>
                    <td>
                      <div className="cell-actions">
                        <button className="btn btn-sm" onClick={() => toggle(t)}>
                          <Icon name={t.active ? 'eyeOff' : 'eye'} />
                          {t.active ? 'Turn off' : 'Turn on'}
                        </button>
                        <button className="btn btn-sm btn-danger" onClick={() => remove(t)}>
                          <Icon name="trash" />
                          Delete
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </>
  );
}

/* ----------------------------------------------------------------- matches */

const teamName = (team) => team?.name || team?.shortName || '?';

function Matches({ rows, onChanged, notify, base }) {
  const [draft, setDraft] = useState({});
  const [deleting, setDeleting] = useState('');
  const live = rows.filter((m) => m.status === 'live').length;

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

  async function remove(match) {
    const score = match.score ? `, ${match.score.runs}/${match.score.wickets} (${match.score.overs})` : '';
    const sure = window.confirm(
      [
        `Delete ${teamName(match.teamA)} v ${teamName(match.teamB)}?`,
        `Match ${match.matchId}, ${match.status}${score}`,
        match.status === 'live' ? 'This match is LIVE: somebody may be scoring it right now.' : '',
        'Its score, player stats, awards and points are removed for everybody. This cannot be undone.',
      ].filter(Boolean).join('\n\n'),
    );
    if (!sure) return;
    setDeleting(match.matchId);
    try {
      await api(base, `/match/${encodeURIComponent(match.matchId)}`, { method: 'DELETE' });
      notify('Match deleted');
      await onChanged();
    } catch (err) {
      notify(err.message);
    } finally {
      setDeleting('');
    }
  }

  return (
    <section className="panel">
      <div className="panel-head">
        <div>
          <h2 className="panel-title">Fixtures</h2>
          <p className="panel-sub">Changing status controls where the match appears in the app. Deleting removes it for everybody.</p>
        </div>
        <div className="panel-actions">
          <span className="count-chip">{live} live</span>
          <span className="count-chip">{rows.length} total</span>
        </div>
      </div>
      {rows.length === 0 ? (
        <div className="empty">
          <span className="empty-icon"><Icon name="matches" size={16} /></span>
          <strong>No matches yet</strong>
          <p>Fixtures created by the app will be listed here with their score and venue.</p>
        </div>
      ) : (
        <div className="table-wrap">
          <table className="table">
            <thead>
              <tr>
                <th>Match</th>
                <th>Status</th>
                <th>Score</th>
                <th>Venue</th>
                <th className="right">Actions</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((m) => (
                <tr key={m.matchId}>
                  <td className="title-cell">
                    <strong>{m.teamA?.shortName ?? '?'} v {m.teamB?.shortName ?? '?'}</strong>
                    <div className="muted small">{teamName(m.teamA)} v {teamName(m.teamB)}</div>
                    <div className="id-cell">{m.matchId}</div>
                  </td>
                  <td><span className={`badge ${m.status}`}>{m.status}</span></td>
                  <td className="tabular">{m.score ? `${m.score.runs}/${m.score.wickets} (${m.score.overs})` : '—'}</td>
                  <td className="muted small">{m.venue ?? '—'}</td>
                  <td>
                    <div className="cell-actions">
                      <select
                        aria-label={`Status for ${m.matchId}`}
                        value={draft[m.matchId] || m.status}
                        onChange={(e) => setDraft({ ...draft, [m.matchId]: e.target.value })}
                      >
                        {['setup', 'live', 'completed', 'abandoned'].map((s) => (
                          <option key={s} value={s}>{s}</option>
                        ))}
                      </select>
                      <button className="btn btn-sm" onClick={() => save(m)}>Save</button>
                      <button
                        className="btn btn-sm btn-danger"
                        aria-label={`Delete ${teamName(m.teamA)} v ${teamName(m.teamB)}, ${m.matchId}`}
                        disabled={deleting !== ''}
                        onClick={() => remove(m)}
                      >
                        <Icon name="trash" />
                        {deleting === m.matchId ? 'Deleting…' : 'Delete'}
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

/* ------------------------------------------------------------ users/orders */

function Users({ rows }) {
  const admins = rows.filter((u) => u.role && u.role !== 'user').length;
  return (
    <section className="panel">
      <div className="panel-head">
        <div>
          <h2 className="panel-title">Registered accounts</h2>
          <p className="panel-sub">Everyone who has joined the app, newest records included.</p>
        </div>
        <div className="panel-actions">
          {admins > 0 && <span className="count-chip">{admins} staff</span>}
          <span className="count-chip">{rows.length} total</span>
        </div>
      </div>
      {rows.length === 0 ? (
        <div className="empty">
          <span className="empty-icon"><Icon name="users" size={16} /></span>
          <strong>No users yet</strong>
          <p>Accounts appear here as soon as people sign up in the app.</p>
        </div>
      ) : (
        <div className="table-wrap">
          <table className="table">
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
                  <td><strong>{u.name}</strong></td>
                  <td className="muted">{u.email}</td>
                  <td><span className="badge setup">{u.role}</span></td>
                  <td className="muted small tabular">{fmtDate(u.created_at)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

function Orders({ rows }) {
  const gross = rows.reduce((sum, order) => sum + Number(order.total || 0), 0);
  return (
    <section className="panel">
      <div className="panel-head">
        <div>
          <h2 className="panel-title">Store orders</h2>
          <p className="panel-sub">Totals recorded by the app's checkout flow.</p>
        </div>
        <div className="panel-actions">
          <span className="count-chip">Rs {gross.toLocaleString()} gross</span>
          <span className="count-chip">{rows.length} orders</span>
        </div>
      </div>
      {rows.length === 0 ? (
        <div className="empty">
          <span className="empty-icon"><Icon name="orders" size={16} /></span>
          <strong>No orders yet</strong>
          <p>Completed checkouts will be listed here with their totals and line items.</p>
        </div>
      ) : (
        <div className="table-wrap">
          <table className="table">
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
                  <td className="id-cell">{o.id}</td>
                  <td className="tabular"><strong>Rs {o.total}</strong></td>
                  <td className="muted small mono clamp" style={{ maxWidth: 520 }}>{o.items_json}</td>
                  <td className="muted small tabular">{fmtDate(o.created_at)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

/* -------------------------------------------------------------------- shell */

const TABS = [
  { id: 'overview', label: 'Overview', icon: 'overview', title: 'Matchday control room.', sub: 'Community, fixtures and overlays at a glance. Every action here writes to the live app.' },
  { id: 'posts', label: 'Posts', icon: 'posts', title: 'Community posts.', sub: 'Hide a post to pull it from every feed without deleting the record.' },
  { id: 'moderation', label: 'Moderation', icon: 'posts', title: 'Community moderation.', sub: 'Review reports from the app and hide offending posts or comments.' },
  { id: 'community', label: 'Community', icon: 'users', title: 'Community lists.', sub: 'Approve academies and box cricket, verify scorers and umpires.' },
  { id: 'streams', label: 'Streams', icon: 'overlays', title: 'Watch streams.', sub: 'Configure live playback URLs shown in the Watch tab.' },
  { id: 'tournaments', label: 'Tournaments', icon: 'matches', title: 'Tournaments & registrations.', sub: 'Review submitted squads and approve, waitlist or reject entries.' },
  { id: 'entitlements', label: 'Entitlements', icon: 'badges', title: 'Entitlements.', sub: 'Grant paid access manually after verifying payment outside the demo checkout.' },
  { id: 'tickers', label: 'Tickers', icon: 'tickers', title: 'Ticker queue.', sub: 'Active lines scroll in the app top strip, ordered by sort order.' },
  { id: 'overlays', label: 'Overlays', icon: 'overlays', title: 'OBS overlay desk.', sub: 'Import a package, choose a graphic and copy its browser-source URL.' },
  { id: 'scoring', label: 'Scoring', icon: 'scoring', title: 'Live scoring.', sub: 'Backend authoritative: every ball updates the app, the SSE stream and every overlay.' },
  { id: 'whatsapp', label: 'WhatsApp', icon: 'whatsapp', title: 'WhatsApp officials desk.', sub: 'Link one number, edit the message options and track official notifications.' },
  { id: 'officials', label: 'Officials', icon: 'officials', title: 'Officials directory.', sub: 'Scorers, umpires, referees and commentators available while creating a match.' },
  { id: 'discovery', label: 'Discovery', icon: 'discovery', title: 'Discovery analytics.', sub: 'Recommendation impressions and follow conversion for the selected period.' },
  { id: 'badges', label: 'Badges', icon: 'badges', title: 'Achievements and MVP.', sub: 'Badge rules, awards and the weights behind Player of the Match.' },
  { id: 'matches', label: 'Matches', icon: 'matches', title: 'Match catalogue.', sub: 'Move fixtures between setup, live, completed and abandoned.' },
  { id: 'users', label: 'Users', icon: 'users', title: 'Accounts.', sub: 'Everyone registered in the app, with role and join date.' },
  { id: 'orders', label: 'Orders', icon: 'orders', title: 'Orders.', sub: 'Store orders and totals recorded by the app.' },
];

export default function App() {
  const [initialSetup] = useState(() => typeof window !== 'undefined' && window.location.hash === '#overlay-setup');
  const [authed, setAuthed] = useState(Boolean(savedKey()));
  const [tab, setTab] = useState(initialSetup ? 'overlays' : 'overview');
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [toast, setToast] = useState('');
  const [base, setBase] = useState(defaultBase);
  const [overlayMode, setOverlayMode] = useState(initialSetup ? 'builtin' : 'imported');

  const meta = useMemo(() => TABS.find((t) => t.id === tab) ?? TABS[0], [tab]);

  const notify = useCallback((message) => {
    setToast(message);
    window.clearTimeout(notify.timer);
    notify.timer = window.setTimeout(() => setToast(''), 2800);
  }, []);

  const load = useCallback(async () => {
    if (!authed) return;
    setError('');
    if (
      tab === 'overlays' ||
      tab === 'scoring' ||
      tab === 'discovery' ||
      tab === 'badges' ||
      tab === 'whatsapp' ||
      tab === 'moderation' ||
      tab === 'community' ||
      tab === 'streams' ||
      tab === 'tournaments' ||
      tab === 'entitlements' ||
      tab === 'officials'
    ) {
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
        setError(err.message);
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
        onDone={(nextBase) => {
          setBase(nextBase);
          setAuthed(true);
          setTab(initialSetup ? 'overlays' : 'overview');
          setOverlayMode(initialSetup ? 'builtin' : 'imported');
          setData(null);
        }}
      />
    );
  }

  const go = (next) => {
    if (next === tab) {
      load();
      return;
    }
    setData(null);
    setError('');
    setTab(next);
  };

  const openOverlaySetup = () => {
    setOverlayMode('builtin');
    go('overlays');
  };

  const signOut = () => {
    clearSession();
    setAuthed(false);
    setData(null);
  };

  return (
    <div className="app">
      <aside className="rail">
        <div className="rail-brand" title="ActiScore Admin">
          <BrandMark size={24} />
        </div>
        <nav className="rail-nav" aria-label="Admin sections">
          {TABS.map((item) => (
            <button
              key={item.id}
              className={`rail-item${tab === item.id ? ' active' : ''}`}
              onClick={() => go(item.id)}
              aria-current={tab === item.id ? 'page' : undefined}
            >
              <Icon name={item.icon} />
              <span>{item.label}</span>
            </button>
          ))}
        </nav>
        <div className="rail-foot">
          <button className="rail-item" onClick={openOverlaySetup} title="Open the overlay setup desk">
            <Icon name="overlays" />
            <span>OBS</span>
          </button>
          <button className="rail-item" onClick={signOut} title="Sign out of the admin console">
            <Icon name="logout" />
            <span>Exit</span>
          </button>
        </div>
      </aside>

      <div className="shell">
        <header className="topbar">
          <div className="crumbs">
            <span className="crumb-brand">ActiScore</span>
            <span className="crumb-sep">/</span>
            <span className="crumb-current">{meta.label}</span>
          </div>
          <div className="top-actions">
            <span className="api-pill" title={base}>
              <span className="api-dot" />
              {base.replace(/^https?:\/\//, '')}
            </span>
            <button className="btn btn-sm" onClick={load} disabled={loading}>
              <Icon name="refresh" />
              {loading ? 'Refreshing…' : 'Refresh'}
            </button>
            <button className="btn btn-sm" onClick={openOverlaySetup}>
              <Icon name="overlays" />
              Overlay setup
            </button>
          </div>
        </header>

        <main className="main">
          <div className="main-inner">
            <div className="page-head">
              <div>
                <h1 className="page-title">{meta.title}</h1>
                <p className="page-sub">{meta.sub}</p>
              </div>
            </div>

            {!data && loading && (
              <div className="panel">
                <div className="skeleton" aria-label="Loading">
                  <div className="skeleton-line w-40" />
                  <div className="skeleton-line h-28" />
                  <div className="skeleton-line h-28" />
                  <div className="skeleton-line w-70" />
                  <div className="skeleton-line h-28" />
                </div>
              </div>
            )}

            {!data && !loading && error && (
              <div className="panel">
                <div className="empty">
                  <span className="empty-icon"><Icon name="alert" size={16} /></span>
                  <strong>Could not reach the admin API</strong>
                  <p>{error}. Check the API base in the top bar and that the backend is running.</p>
                  <button className="btn btn-sm" style={{ marginTop: 12 }} onClick={load}>
                    <Icon name="refresh" />
                    Retry
                  </button>
                </div>
              </div>
            )}

            {!data && !loading && !error && (
              <div className="panel">
                <div className="empty">
                  <span className="empty-icon"><Icon name="alert" size={16} /></span>
                  <strong>No data returned</strong>
                  <p>The API answered without a payload. Refresh, or check the admin route on the backend.</p>
                </div>
              </div>
            )}

            {data && tab === 'overview' && <Overview data={data} base={base} go={go} onOpenSetup={openOverlaySetup} onChanged={load} notify={notify} />}
            {data && tab === 'posts' && <Posts rows={data} onChanged={load} notify={notify} />}
        {data && tab === 'moderation' && <ModerationTab base={base} notify={notify} />}
        {data && tab === 'community' && <CommunityLists base={base} notify={notify} />}
        {data && tab === 'streams' && <StreamsTab base={base} notify={notify} />}
        {data && tab === 'tournaments' && <TournamentsTab base={base} notify={notify} />}
        {data && tab === 'entitlements' && <EntitlementsTab base={base} notify={notify} />}
            {data && tab === 'tickers' && <Tickers rows={data} onChanged={load} notify={notify} base={base} />}
            {data && tab === 'overlays' && (
              <Overlays base={base} notify={notify} mode={overlayMode} onModeChange={setOverlayMode} />
            )}
            {data && tab === 'scoring' && <Scoring base={base} notify={notify} />}
            {data && tab === 'whatsapp' && (
          <div className="stack">
            <WhatsApp base={base} notify={notify} />
            <details>
              <summary className="muted small" style={{ cursor: 'pointer', padding: '8px 2px' }}>
                Advanced WhatsApp provider console (routing, Meta Cloud API, OTP policy, queue)
              </summary>
              <div style={{ marginTop: 12 }}>
                <WhatsAppV2 base={base} notify={notify} />
              </div>
            </details>
          </div>
        )}
            {data && tab === 'officials' && <Officials base={base} notify={notify} />}
            {data && tab === 'discovery' && <DiscoveryAnalytics base={base} notify={notify} />}
            {data && tab === 'badges' && <Badges base={base} notify={notify} />}
            {data && tab === 'matches' && <Matches rows={data} onChanged={load} notify={notify} base={base} />}
            {data && tab === 'users' && <Users rows={data} />}
            {data && tab === 'orders' && <Orders rows={data} />}
          </div>
        </main>
      </div>

      <div className={`toast${toast ? ' show' : ''}`} role="status" aria-live="polite">
        <span className="toast-dot" />
        <span>{toast}</span>
      </div>
    </div>
  );
}
