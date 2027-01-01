import { useCallback, useEffect, useState } from 'react';
import { adminV1Api, fmtDate } from './api.js';
import { Icon } from './icons.jsx';

/**
 * Shared v2 tab shell. The control-room admin key from the outer sign-in is
 * sent automatically, so tabs load and act directly — no second login or
 * authenticator prompt.
 */
function useAdminV2(base, notify) {
  const [admin, setAdmin] = useState({ username: 'admin', role: 'admin' });
  const guard = useCallback(
    (err) => {
      notify(err?.message || 'Request failed');
      return false;
    },
    [notify],
  );
  const askStepUp = useCallback(async () => 'admin-key', []);
  const signOut = () => {};
  return {
    token: 'admin-key',
    admin,
    setAdmin,
    askStepUp,
    guard,
    signOut,
    loginCard: null,
    stepModal: null,
  };
}

function PanelHeader({ title, sub, admin, onRefresh, onSignOut, loading }) {
  return (
    <div className="panel-head">
      <div>
        <h2 className="panel-title">{title}</h2>
        <p className="panel-sub">{sub}</p>
      </div>
      <div className="panel-actions">
        {admin && <span className="count-chip">{admin.username} · {admin.role}</span>}
        <button className="btn" onClick={onRefresh} disabled={loading}>
          <Icon name="refresh" /> {loading ? 'Loading…' : 'Refresh'}
        </button>
      </div>
    </div>
  );
}

/* ------------------------------------------------------------ moderation */

const REPORT_LABEL = { conversation: 'Chat', media: 'Photo', review: 'Organiser review', story: 'Story' };
const CAN_HIDE = new Set(['post', 'comment', 'media', 'review', 'story']);

/** What was reported: the last chat messages, the photo or the review. */
function ReportContext({ context }) {
  if (!context) return null;
  const about = [context.tournament, context.reportedName && `Reported: ${context.reportedName}`].filter(Boolean).join(' · ');
  const image = context.thumbUrl || context.url;
  return (
    <div className="small" style={{ marginTop: 6, maxWidth: 360, overflowWrap: 'anywhere' }}>
      {about && <div className="muted">{about}</div>}
      {/^https?:\/\//.test(image || '') && (
        <a href={context.url || image} target="_blank" rel="noreferrer">
          <img src={image} alt="Reported" loading="lazy" style={{ width: 120, height: 90, objectFit: 'cover', borderRadius: 8, marginTop: 4 }} />
        </a>
      )}
      {context.caption && <div>{context.caption}</div>}
      {context.rating && <div>{context.rating} / 5</div>}
      {context.text && <div>{context.text}</div>}
      {context.messages?.length > 0 && (
        <details>
          <summary>Last {context.messages.length} messages</summary>
          {context.messages.map((m, i) => (
            <div key={i}><strong>{m.from === 'reported' ? context.reportedName || 'Reported' : 'Reporter'}:</strong> {m.text}</div>
          ))}
        </details>
      )}
    </div>
  );
}

export function ModerationTab({ base, notify }) {
  const ui = useAdminV2(base, notify);
  const [status, setStatus] = useState('open');
  const [items, setItems] = useState([]);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [me, reports] = await Promise.all([
        adminV1Api(base, 'GET', '/auth/me'),
        adminV1Api(base, 'GET', `/moderation/reports${status ? `?status=${status}` : ''}`),
      ]);
      ui.setAdmin(me.admin);
      setItems(reports.items || []);
    } catch (err) {
      ui.guard(err);
    } finally {
      setLoading(false);
    }
  }, [base, status, ui]);

  useEffect(() => {
    load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ui.token, status]);

  const act = async (report, nextStatus, hideContent) => {
    if (busy) return;
    setBusy(report.id);
    try {
      await adminV1Api(base, 'PATCH', `/moderation/reports/${report.id}`, {
        body: { status: nextStatus, hideContent: Boolean(hideContent) },
      });
      notify(hideContent ? 'Content hidden and report resolved' : `Report ${nextStatus}`);
      await load();
    } catch (err) {
      ui.guard(err);
    } finally {
      setBusy('');
    }
  };

  if (ui.loginCard) return ui.loginCard;

  return (
    <div className="stack">
      <section className="panel">
        <PanelHeader
          title="Community moderation"
          sub="Review user reports on posts, comments, photos, reviews and chats."
          admin={ui.admin}
          onRefresh={load}
          onSignOut={ui.signOut}
          loading={loading}
        />
        <div className="panel-body">
          <div className="page-actions" style={{ flexWrap: 'wrap' }}>
            <select value={status} onChange={(e) => setStatus(e.target.value)}>
              <option value="open">Open</option>
              <option value="resolved">Resolved</option>
              <option value="dismissed">Dismissed</option>
              <option value="">All</option>
            </select>
            <span className="count-chip">{items.length} reports</span>
          </div>
        </div>
      </section>
      <section className="panel">
        <div className="panel-body">
          {items.length === 0 ? (
            <div className="empty">
              <span className="empty-icon"><Icon name="posts" size={16} /></span>
              <strong>No reports</strong>
              <p>Reports submitted from the app appear here for review.</p>
            </div>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Created</th>
                    <th>Content</th>
                    <th>Reason</th>
                    <th>Status</th>
                    <th>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {items.map((r) => (
                    <tr key={r.id}>
                      <td className="muted small tabular">{fmtDate(r.createdAt)}</td>
                      <td className="small">
                        {REPORT_LABEL[r.entityType] || <span className="mono">{r.entityType}:{r.entityId}</span>}
                        <ReportContext context={r.context} />
                      </td>
                      <td className="small">{r.reason || '—'}</td>
                      <td><span className={`badge ${r.status === 'open' ? 'setup' : 'completed'}`}>{r.status}</span></td>
                      <td>
                        <div className="page-actions" style={{ flexWrap: 'wrap' }}>
                          <button className="btn" disabled={busy === r.id} onClick={() => act(r, 'resolved', false)}>Resolve</button>
                          {CAN_HIDE.has(r.entityType) && (
                            <button className="btn btn-danger" disabled={busy === r.id} onClick={() => act(r, 'resolved', true)}>Resolve &amp; hide</button>
                          )}
                          <button className="btn" disabled={busy === r.id} onClick={() => act(r, 'dismissed', false)}>Dismiss</button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>
      {ui.stepModal}
    </div>
  );
}

/* ------------------------------------------------------------ tournaments */

const REG_TONE = { approved: 'completed', rejected: 'hiddenp', waitlisted: 'setup', submitted: 'setup', withdrawn: 'hiddenp' };

export function TournamentsTab({ base, notify }) {
  const ui = useAdminV2(base, notify);
  const [tournaments, setTournaments] = useState([]);
  const [selectedId, setSelectedId] = useState('');
  const [detail, setDetail] = useState(null);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState('');

  const loadTournaments = useCallback(async () => {
    setLoading(true);
    try {
      const [me, list] = await Promise.all([
        adminV1Api(base, 'GET', '/auth/me'),
        adminV1Api(base, 'GET', '/tournaments'),
      ]);
      ui.setAdmin(me.admin);
      const items = list.items || [];
      setTournaments(items);
      setSelectedId((current) => current || (items[0]?.id ?? ''));
    } catch (err) {
      ui.guard(err);
    } finally {
      setLoading(false);
    }
  }, [base, ui]);

  const loadRegistrations = useCallback(
    async (id) => {
      if (!id) return;
      setLoading(true);
      try {
        const data = await adminV1Api(base, 'GET', `/tournaments/${id}/registrations`);
        setDetail(data);
      } catch (err) {
        ui.guard(err);
      } finally {
        setLoading(false);
      }
    },
    [base, ui],
  );

  useEffect(() => {
    loadTournaments();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ui.token]);

  useEffect(() => {
    if (selectedId) loadRegistrations(selectedId);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectedId, ui.token]);

  const review = async (reg, status) => {
    if (busy) return;
    setBusy(reg.id);
    try {
      await adminV1Api(base, 'PATCH', `/tournaments/${selectedId}/registrations/${reg.id}`, {
        body: { status },
      });
      notify(`Registration ${status}`);
      await loadRegistrations(selectedId);
    } catch (err) {
      if (err.code === 'CAPACITY_FULL') notify('Tournament capacity is full — waitlist or reject instead.');
      else if (err.code === 'NOT_REVIEWABLE') notify(err.message);
      else ui.guard(err);
    } finally {
      setBusy('');
    }
  };

  if (ui.loginCard) return ui.loginCard;

  return (
    <div className="stack">
      <section className="panel">
        <PanelHeader
          title="Tournaments &amp; registrations"
          sub="Platform view of every tournament. Review submitted squads (server enforces capacity)."
          admin={ui.admin}
          onRefresh={() => {
            loadTournaments();
            if (selectedId) loadRegistrations(selectedId);
          }}
          onSignOut={ui.signOut}
          loading={loading}
        />
        <div className="panel-body">
          <div className="page-actions" style={{ flexWrap: 'wrap' }}>
            <select value={selectedId} onChange={(e) => setSelectedId(e.target.value)} style={{ minWidth: 260 }}>
              {tournaments.length === 0 && <option value="">No tournaments</option>}
              {tournaments.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.name} — {t.state} / reg {t.registrationState}
                </option>
              ))}
            </select>
            <span className="count-chip">{tournaments.length} tournaments</span>
            {detail?.tournament && (
              <span className="count-chip">
                {detail.tournament.name} · {detail.items.length} registrations
              </span>
            )}
          </div>
        </div>
      </section>

      <section className="panel">
        <div className="panel-body">
          {!detail || detail.items.length === 0 ? (
            <div className="empty">
              <span className="empty-icon"><Icon name="matches" size={16} /></span>
              <strong>No registrations</strong>
              <p>Pick a tournament above to review team entries once captains submit them.</p>
            </div>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Team</th>
                    <th>Status</th>
                    <th>Squad</th>
                    <th>Submitted</th>
                    <th>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {detail.items.map((r) => (
                    <tr key={r.id}>
                      <td>
                        <strong>{r.teamName || r.teamShortName || r.teamId}</strong>
                        <div className="muted small mono">{r.teamId}</div>
                      </td>
                      <td><span className={`badge ${REG_TONE[r.status] || 'setup'}`}>{r.status}</span></td>
                      <td className="small">
                        {r.roster.length ? r.roster.map((p) => p.name).join(', ') : '—'}
                      </td>
                      <td className="muted small tabular">{fmtDate(r.createdAt)}</td>
                      <td>
                        <div className="page-actions" style={{ flexWrap: 'wrap' }}>
                          {['submitted', 'waitlisted'].includes(r.status) && (
                            <button className="btn btn-primary" disabled={busy === r.id} onClick={() => review(r, 'approved')}>Approve</button>
                          )}
                          {['submitted', 'waitlisted'].includes(r.status) && (
                            <button className="btn" disabled={busy === r.id} onClick={() => review(r, 'waitlisted')}>Waitlist</button>
                          )}
                          {!['rejected', 'withdrawn'].includes(r.status) && (
                            <button className="btn btn-danger" disabled={busy === r.id} onClick={() => review(r, 'rejected')}>Reject</button>
                          )}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>
      {ui.stepModal}
    </div>
  );
}

/* ----------------------------------------------------------- entitlements */

export function EntitlementsTab({ base, notify }) {
  const ui = useAdminV2(base, notify);
  const [form, setForm] = useState({ userId: '', entitlementKey: 'pro_pass', source: 'admin' });
  const [grants, setGrants] = useState([]);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    adminV1Api(base, 'GET', '/auth/me')
      .then((me) => ui.setAdmin(me.admin))
      .catch(() => {});
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ui.token]);

  const submit = async (event) => {
    event.preventDefault();
    if (busy) return;
    const totp = await ui.askStepUp();
    if (!totp) return;
    setBusy(true);
    try {
      const res = await adminV1Api(base, 'POST', '/entitlements/grant', {
        stepUp: totp,
        body: {
          userId: form.userId.trim(),
          entitlementKey: form.entitlementKey.trim(),
          source: form.source.trim() || 'admin',
        },
      });
      setGrants((cur) => [res.entitlement, ...cur].slice(0, 10));
      notify(`Granted ${res.entitlement.key} to ${res.entitlement.userId}`);
      setForm({ ...form, userId: '' });
    } catch (err) {
      if (err.code === 'STEP_UP_REQUIRED') notify('Invalid or expired authenticator code.');
      else ui.guard(err);
    } finally {
      setBusy(false);
    }
  };

  if (ui.loginCard) return ui.loginCard;

  return (
    <div className="stack">
      <section className="panel">
        <PanelHeader
          title="Entitlements"
          sub="Manually grant a paid entitlement to a user. Demo store checkout never grants paid access automatically."
          admin={ui.admin}
          onRefresh={() => {}}
          onSignOut={ui.signOut}
          loading={false}
        />
        <div className="panel-body stack">
          <form onSubmit={submit} className="stack" style={{ maxWidth: 520 }}>
            <label className="field">
              <span className="field-label">User ID</span>
              <input value={form.userId} onChange={(e) => setForm({ ...form, userId: e.target.value })} placeholder="u_..." />
            </label>
            <label className="field">
              <span className="field-label">Entitlement key</span>
              <input value={form.entitlementKey} onChange={(e) => setForm({ ...form, entitlementKey: e.target.value })} placeholder="pro_pass" />
            </label>
            <label className="field">
              <span className="field-label">Source note</span>
              <input value={form.source} onChange={(e) => setForm({ ...form, source: e.target.value })} placeholder="manual / upi / cash" />
            </label>
            <div className="page-actions">
              <button className="btn btn-primary" type="submit" disabled={busy || !form.userId.trim() || !form.entitlementKey.trim()}>
                {busy ? 'Granting…' : 'Grant entitlement'}
              </button>
            </div>
          </form>
          {grants.length > 0 && (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr><th>User</th><th>Key</th><th>Source</th><th>Status</th><th>Granted</th></tr>
                </thead>
                <tbody>
                  {grants.map((g, index) => (
                    <tr key={`${g.userId}-${g.key}-${index}`}>
                      <td className="mono small">{g.userId}</td>
                      <td className="mono small">{g.key}</td>
                      <td>{g.source}</td>
                      <td>{g.status}</td>
                      <td className="muted small tabular">{fmtDate(g.grantedAt)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>
      {ui.stepModal}
    </div>
  );
}

/* ---------------------------------------------------------------- streams */

const EMPTY_STREAM = { title: '', playbackUrl: '', posterUrl: '', provider: 'hls', status: 'offline', matchId: '', ingestKey: '' };

export function StreamsTab({ base, notify }) {
  const ui = useAdminV2(base, notify);
  const [items, setItems] = useState([]);
  const [form, setForm] = useState(EMPTY_STREAM);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [me, streams] = await Promise.all([
        adminV1Api(base, 'GET', '/auth/me'),
        adminV1Api(base, 'GET', '/streams'),
      ]);
      ui.setAdmin(me.admin);
      setItems(streams.items || []);
    } catch (err) {
      ui.guard(err);
    } finally {
      setLoading(false);
    }
  }, [base, ui]);

  useEffect(() => {
    load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ui.token]);

  const createStream = async (event) => {
    event.preventDefault();
    const totp = await ui.askStepUp();
    if (!totp) return;
    setBusy('create');
    try {
      await adminV1Api(base, 'POST', '/streams', {
        stepUp: totp,
        body: {
          title: form.title.trim(),
          playbackUrl: form.playbackUrl.trim(),
          posterUrl: form.posterUrl.trim() || undefined,
          provider: form.provider,
          status: form.status,
          matchId: form.matchId.trim() || undefined,
          ingestKey: form.ingestKey.trim() || undefined,
        },
      });
      notify('Stream created');
      setForm(EMPTY_STREAM);
      await load();
    } catch (err) {
      if (err.code === 'STEP_UP_REQUIRED') notify('Invalid or expired authenticator code.');
      else ui.guard(err);
    } finally {
      setBusy('');
    }
  };

  const patchStream = async (stream, patch) => {
    const totp = await ui.askStepUp();
    if (!totp) return;
    setBusy(stream.id);
    try {
      await adminV1Api(base, 'PATCH', `/streams/${stream.id}`, { stepUp: totp, body: patch });
      notify('Stream updated');
      await load();
    } catch (err) {
      ui.guard(err);
    } finally {
      setBusy('');
    }
  };

  const removeStream = async (stream) => {
    const totp = await ui.askStepUp();
    if (!totp) return;
    setBusy(stream.id);
    try {
      await adminV1Api(base, 'DELETE', `/streams/${stream.id}`, { stepUp: totp });
      notify('Stream deleted');
      await load();
    } catch (err) {
      ui.guard(err);
    } finally {
      setBusy('');
    }
  };

  if (ui.loginCard) return ui.loginCard;

  return (
    <div className="stack">
      <section className="panel">
        <PanelHeader
          title="Watch streams"
          sub="Configure external / HLS / MediaMTX playback URLs. Only streams marked live appear in the app. Ingest keys are write-only."
          admin={ui.admin}
          onRefresh={load}
          onSignOut={ui.signOut}
          loading={loading}
        />
        <div className="panel-body">
          {items.length === 0 ? (
            <div className="empty">
              <span className="empty-icon"><Icon name="overlays" size={16} /></span>
              <strong>No streams configured</strong>
              <p>Add a playback URL below, then switch the status to live when the broadcast starts.</p>
            </div>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Stream</th>
                    <th>Provider</th>
                    <th>Status</th>
                    <th>Playback URL</th>
                    <th>Updated</th>
                    <th>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {items.map((s) => (
                    <tr key={s.id}>
                      <td>
                        <strong>{s.title}</strong>
                        <div className="muted small mono">{s.id}{s.matchId ? ` · match ${s.matchId}` : ''}</div>
                      </td>
                      <td className="mono small">{s.provider}</td>
                      <td><span className={`badge ${s.status === 'live' ? 'completed' : 'setup'}`}>{s.status}</span></td>
                      <td className="muted small mono clamp" style={{ maxWidth: 260 }}>{s.playbackUrl}</td>
                      <td className="muted small tabular">{fmtDate(s.updatedAt)}</td>
                      <td>
                        <div className="page-actions" style={{ flexWrap: 'wrap' }}>
                          {s.status !== 'live' ? (
                            <button className="btn btn-primary" disabled={busy === s.id} onClick={() => patchStream(s, { status: 'live' })}>Go live</button>
                          ) : (
                            <button className="btn" disabled={busy === s.id} onClick={() => patchStream(s, { status: 'ended' })}>Mark ended</button>
                          )}
                          <button className="btn btn-danger" disabled={busy === s.id} onClick={() => removeStream(s)}>Delete</button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Add stream</h2>
            <p className="panel-sub">Playback URLs must be http(s). Changes go live immediately.</p>
          </div>
        </div>
        <div className="panel-body">
          <form onSubmit={createStream} className="stack" style={{ maxWidth: 620 }}>
            <label className="field">
              <span className="field-label">Title</span>
              <input value={form.title} onChange={(e) => setForm({ ...form, title: e.target.value })} placeholder="Final — Alpha vs Bravo" />
            </label>
            <label className="field">
              <span className="field-label">Playback URL (HLS m3u8 / external page)</span>
              <input value={form.playbackUrl} onChange={(e) => setForm({ ...form, playbackUrl: e.target.value })} placeholder="https://cdn.example.com/live/index.m3u8" />
            </label>
            <div className="page-actions" style={{ flexWrap: 'wrap' }}>
              <label className="field">
                <span className="field-label">Provider</span>
                <select value={form.provider} onChange={(e) => setForm({ ...form, provider: e.target.value })}>
                  <option value="hls">hls</option>
                  <option value="external">external</option>
                  <option value="youtube">youtube</option>
                  <option value="mediamtx">mediamtx</option>
                  <option value="custom">custom</option>
                </select>
              </label>
              <label className="field">
                <span className="field-label">Status</span>
                <select value={form.status} onChange={(e) => setForm({ ...form, status: e.target.value })}>
                  <option value="offline">offline</option>
                  <option value="live">live</option>
                  <option value="ended">ended</option>
                </select>
              </label>
              <label className="field">
                <span className="field-label">Match ID (optional)</span>
                <input value={form.matchId} onChange={(e) => setForm({ ...form, matchId: e.target.value })} placeholder="4821937" />
              </label>
            </div>
            <label className="field">
              <span className="field-label">Poster URL (optional)</span>
              <input value={form.posterUrl} onChange={(e) => setForm({ ...form, posterUrl: e.target.value })} />
            </label>
            <label className="field">
              <span className="field-label">Ingest key (optional, write-only)</span>
              <input type="password" value={form.ingestKey} autoComplete="off" onChange={(e) => setForm({ ...form, ingestKey: e.target.value })} />
            </label>
            <div className="page-actions">
              <button className="btn btn-primary" type="submit" disabled={Boolean(busy)}>Create stream</button>
            </div>
          </form>
        </div>
      </section>
      {ui.stepModal}
    </div>
  );
}
