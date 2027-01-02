import { useCallback, useEffect, useState } from 'react';
import { adminV1Api, fmtDate } from './api.js';
import { Icon } from './icons.jsx';

const ROLE = { scorer: 'Scorer', umpire: 'Umpire', commentator: 'Commentator', streamer: 'Streamer' };
const KIND = { academy: 'Academy', box_cricket: 'Box cricket & nets', club: 'Club', association: 'Association' };
const VIEWS = {
  places: { label: 'Academies, clubs, box cricket and associations', states: ['pending', 'approved', 'rejected'], first: 'pending' },
  people: { label: 'Scorers, umpires and others', states: ['listed', 'suspended'], first: '' },
};

/** Who and what the app shows under Community: places wait here for approval, people can be verified or suspended. */
export default function CommunityLists({ base, notify }) {
  const [view, setView] = useState('places');
  const [status, setStatus] = useState(VIEWS.places.first);
  const [query, setQuery] = useState('');
  const [items, setItems] = useState(null);
  const [busy, setBusy] = useState('');

  const load = useCallback(async () => {
    try {
      const params = new URLSearchParams({ ...(status && { status }), ...(query.trim() && { q: query.trim() }) });
      setItems((await adminV1Api(base, 'GET', `/community/${view}?${params}`)).items || []);
    } catch (err) {
      setItems([]);
      notify(err?.message || 'Could not load the lists');
    }
  }, [base, view, status, query, notify]);

  // Waits until the typing stops.
  useEffect(() => {
    const timer = window.setTimeout(load, 300);
    return () => window.clearTimeout(timer);
  }, [load]);

  const show = (next) => {
    setItems(null);
    setView(next);
    setStatus(VIEWS[next].first);
  };

  const change = async (item, body, done) => {
    if (busy) return;
    setBusy(item.id);
    try {
      await adminV1Api(base, 'PATCH', `/community/${view}/${encodeURIComponent(item.id)}`, { body });
      notify(done);
      await load();
    } catch (err) {
      notify(err?.message || 'Could not save');
    } finally {
      setBusy('');
    }
  };

  const button = (item, label, body, done, danger) => (
    <button key={label} className={`btn${danger ? ' btn-danger' : ''}`} disabled={busy === item.id} onClick={() => change(item, body, done)}>
      {label}
    </button>
  );

  const actions = (item) =>
    view === 'places'
      ? [
          item.status !== 'approved' && button(item, 'Approve', { status: 'approved' }, `${item.name} is now shown in the app`),
          item.status !== 'rejected' && button(item, 'Reject', { status: 'rejected' }, `${item.name} is not shown`, true),
        ]
      : [
          button(item, item.verified ? 'Remove tick' : 'Verify', { verified: !item.verified }, item.verified ? 'Tick removed' : `${item.name} is verified`),
          item.status === 'listed'
            ? button(item, 'Suspend', { status: 'suspended' }, `${item.name} is hidden`, true)
            : button(item, 'Show again', { status: 'listed' }, `${item.name} is shown again`),
        ];

  return (
    <div className="stack">
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Community lists</h2>
            <p className="panel-sub">Academies, clubs and other places are shown after approval. People are shown at once; the tick means you checked them.</p>
          </div>
          <div className="panel-actions">
            <button className="btn" onClick={load}><Icon name="refresh" /> Refresh</button>
          </div>
        </div>
        <div className="panel-body">
          <div className="page-actions" style={{ flexWrap: 'wrap' }}>
            <select aria-label="List" value={view} onChange={(e) => show(e.target.value)}>
              {Object.entries(VIEWS).map(([id, v]) => <option key={id} value={id}>{v.label}</option>)}
            </select>
            <select aria-label="Status" value={status} onChange={(e) => setStatus(e.target.value)}>
              <option value="">All</option>
              {VIEWS[view].states.map((s) => <option key={s} value={s}>{s[0].toUpperCase() + s.slice(1)}</option>)}
            </select>
            <input aria-label="Search" placeholder="Name or city" value={query} onChange={(e) => setQuery(e.target.value)} />
            {items && <span className="count-chip">{items.length}{items.length === 100 ? '+' : ''} found</span>}
          </div>
        </div>
      </section>
      <section className="panel">
        <div className="panel-body">
          {!items ? (
            <p className="muted">Loading…</p>
          ) : items.length === 0 ? (
            <div className="empty">
              <span className="empty-icon"><Icon name="users" size={16} /></span>
              <strong>Nothing here</strong>
              <p>{status === 'pending' ? 'No place is waiting for approval.' : 'Listings from the app appear here.'}</p>
            </div>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr><th>Name</th><th>What</th><th>City</th><th>About</th><th>Status</th><th>Changed</th><th>Actions</th></tr>
                </thead>
                <tbody>
                  {items.map((item) => (
                    <tr key={item.id}>
                      <td>
                        <strong>{item.name}</strong>
                        {item.verified && <span className="badge completed" style={{ marginLeft: 6 }}>verified</span>}
                        {item.sameName > 0 && <div className="small muted">Same name in this city: {item.sameName}</div>}
                        {item.owner && <div className="small muted">By {item.owner.name}</div>}
                        {item.photoUrl && (
                          <a href={item.photoUrl} target="_blank" rel="noreferrer">
                            <img src={item.photoUrl} alt={`Photo of ${item.name}`} style={{ display: 'block', width: 120, height: 52, objectFit: 'cover', borderRadius: 6, marginTop: 6 }} />
                          </a>
                        )}
                      </td>
                      <td className="small">
                        {view === 'places'
                          ? KIND[item.kind]
                          : item.roles.map((r) => `${ROLE[r]}${item.matches[r] ? ` (${item.matches[r]} matches)` : ''}`).join(', ')}
                      </td>
                      <td className="small">{item.city}{item.address && <div className="muted">{item.address}</div>}</td>
                      <td className="small" style={{ maxWidth: 280, overflowWrap: 'anywhere' }}>
                        {item.about || '—'}{item.phone && <div className="muted">{item.phone}</div>}
                      </td>
                      <td>
                        <span className={`badge ${['approved', 'listed'].includes(item.status) ? 'completed' : item.status === 'pending' ? 'setup' : 'hiddenp'}`}>{item.status}</span>
                        {item.visible === false && <div className="small muted">hidden by the person</div>}
                      </td>
                      <td className="muted small tabular">{fmtDate(item.updatedAt)}</td>
                      <td><div className="page-actions" style={{ flexWrap: 'wrap' }}>{actions(item)}</div></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>
    </div>
  );
}
