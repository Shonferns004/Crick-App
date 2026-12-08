import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';
import { Icon } from './icons.jsx';

const METRICS = [
  ['runs', 'Runs'],
  ['balls', 'Balls faced'],
  ['sr', 'Strike rate'],
  ['fours', 'Fours'],
  ['sixes', 'Sixes'],
  ['wickets', 'Wickets'],
  ['economy', 'Economy'],
  ['dots', 'Dot balls'],
  ['maidens', 'Maidens'],
  ['catches', 'Catches'],
  ['mvp', 'MVP points'],
  ['potm', 'Player of the Match awards'],
  ['fifties', 'Fifties'],
  ['hundreds', 'Hundreds'],
  ['wins', 'Wins'],
  ['matches', 'Matches'],
];

const OPS = [
  ['>=', 'at least'],
  ['>', 'more than'],
  ['<=', 'at most'],
  ['<', 'less than'],
  ['==', 'exactly'],
];

const WEIGHT_LABELS = {
  batting_run: 'Runs (per run)',
  batting_four: 'Four bonus',
  batting_six: 'Six bonus',
  batting_sr_pct: 'Strike-rate weight',
  batting_sr_cap: 'Strike-rate cap (fraction of batting)',
  batting_not_out: 'Not-out bonus',
  bowling_wicket: 'Wicket points',
  bowling_dot: 'Dot-ball points',
  bowling_maiden: 'Maiden points',
  bowling_economy_cap: 'Economy cap (points)',
  bowling_w3: '3-wicket bonus',
  bowling_w5: '5-wicket bonus',
  bowling_w10: '10-wicket bonus',
  fielding_catch: 'Catch points',
  fielding_runout: 'Run-out points',
  fielding_stumping: 'Stumping points',
  pressure_weight: 'Pressure Index weight',
};

const emptyRule = { metric: 'runs', op: '>=', value: 50, scope: 'match' };

function BadgeMedal({ badge, size = 64 }) {
  const colour = badge.color || '#E8A317';
  return (
    <div
      className="medal"
      style={{
        width: size,
        height: size,
        background: `radial-gradient(circle at 32% 26%, rgba(255,255,255,0.55), rgba(255,255,255,0.05) 42%), radial-gradient(circle at 50% 60%, ${colour}, #14171a 155%)`,
        boxShadow: `0 4px 12px rgba(20,24,33,0.22), inset 0 0 0 2px rgba(255,255,255,0.18), inset 0 -6px 14px rgba(0,0,0,0.35)`,
        fontSize: size * 0.4,
      }}
      title={badge.name}
    >
      {badge.imageUrl ? (
        <img
          src={badge.imageUrl}
          alt={badge.name}
          style={{ width: size * 0.62, height: size * 0.62, borderRadius: '50%', objectFit: 'cover' }}
        />
      ) : (
        <span>{badge.icon || '🏅'}</span>
      )}
    </div>
  );
}

export default function Badges({ base, notify }) {
  const [badges, setBadges] = useState([]);
  const [weights, setWeights] = useState({});
  const [loading, setLoading] = useState(true);
  const [editing, setEditing] = useState(null);
  const [preview, setPreview] = useState(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [badgeData, weightData] = await Promise.all([
        api(base, '/admin/badges'),
        api(base, '/admin/mvp/weights'),
      ]);
      setBadges(badgeData.items || []);
      setWeights(weightData.weights || {});
    } catch (err) {
      notify(err.message);
    } finally {
      setLoading(false);
    }
  }, [base, notify]);

  useEffect(() => {
    load();
  }, [load]);

  async function saveBadge(draft) {
    setBusy(true);
    try {
      if (draft.id) {
        await api(base, `/admin/badges/${draft.id}`, {
          method: 'PATCH',
          body: JSON.stringify({
            name: draft.name,
            description: draft.description,
            icon: draft.icon,
            imageUrl: draft.imageUrl,
            color: draft.color,
            rule: draft.rule,
          }),
        });
        notify('Badge updated');
      } else {
        await api(base, '/admin/badges', { method: 'POST', body: JSON.stringify(draft) });
        notify('Badge created');
      }
      setEditing(null);
      setPreview(null);
      load();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }

  async function toggle(badge) {
    try {
      await api(base, `/admin/badges/${badge.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ active: !badge.active }),
      });
      load();
    } catch (err) {
      notify(err.message);
    }
  }

  async function remove(badge) {
    if (!window.confirm(`Delete "${badge.name}"? Players keep no record of it.`)) return;
    try {
      await api(base, `/admin/badges/${badge.id}`, { method: 'DELETE' });
      notify('Badge deleted');
      load();
    } catch (err) {
      notify(err.message);
    }
  }

  async function runPreview(draft) {
    try {
      const result = await api(base, '/admin/badges/preview', {
        method: 'POST',
        body: JSON.stringify({ rule: draft.rule }),
      });
      setPreview(result);
    } catch (err) {
      notify(err.message);
    }
  }

  async function recalculate() {
    setBusy(true);
    try {
      const result = await api(base, '/admin/mvp/recalculate', { method: 'POST' });
      notify(`Recomputed ${result.matches} matches · ${result.awards} awards · ${result.badges} badges`);
      load();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }

  async function saveWeights(event) {
    event.preventDefault();
    setBusy(true);
    try {
      const payload = Object.fromEntries(
        Object.entries(weights).map(([key, value]) => [key, Number(value)]),
      );
      const result = await api(base, '/admin/mvp/weights', {
        method: 'PUT',
        body: JSON.stringify({ weights: payload }),
      });
      setWeights(result.weights || payload);
      notify('MVP weights saved — recalculate to apply');
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }

  function editBadge(badge) {
    setPreview(null);
    setEditing({
      id: badge?.id,
      name: badge?.name || '',
      description: badge?.description || '',
      icon: badge?.icon || '🏅',
      imageUrl: badge?.imageUrl || '',
      color: badge?.color || '#E8A317',
      rule: badge?.rule || { ...emptyRule },
    });
  }

  if (loading && badges.length === 0) {
    return (
      <div className="panel">
        <div className="skeleton" aria-label="Loading badges">
          <div className="skeleton-line w-40" />
          <div className="skeleton-line h-28" />
          <div className="skeleton-line h-28" />
        </div>
      </div>
    );
  }

  return (
    <div className="stack">
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Achievement badges</h2>
            <p className="panel-sub">
              Create 3D medals with a rule. They are awarded automatically when a match finishes and
              shown on the player profile and the match summary.
            </p>
          </div>
          <div className="panel-actions">
            <button className="btn btn-sm btn-primary" onClick={() => editBadge(null)}>
              <Icon name="plus" />
              New badge
            </button>
            <button className="btn btn-sm" onClick={recalculate} disabled={busy}>
              <Icon name="refresh" />
              {busy ? 'Working…' : 'Recalculate all'}
            </button>
          </div>
        </div>
      </section>

      {editing && (
        <section className="panel">
          <div className="panel-head">
            <div>
              <h2 className="panel-title">{editing.id ? 'Edit badge' : 'New badge'}</h2>
              <p className="panel-sub">The rule decides who earns the medal; the medal is shown on profiles and match summaries.</p>
            </div>
            <div className="panel-actions">
              <button className="btn btn-sm btn-ghost" onClick={() => { setEditing(null); setPreview(null); }}>
                Close
              </button>
            </div>
          </div>
          <div className="panel-body">
            <div className="editor-grid">
              <div className="stack" style={{ gap: 12 }}>
                <label className="field">
                  <span className="field-label">Name</span>
                  <input
                    value={editing.name}
                    onChange={(e) => setEditing({ ...editing, name: e.target.value })}
                    placeholder="Fifty Up"
                  />
                </label>
                <label className="field">
                  <span className="field-label">Description</span>
                  <input
                    value={editing.description}
                    onChange={(e) => setEditing({ ...editing, description: e.target.value })}
                    placeholder="Score 50 or more in an innings"
                  />
                </label>
                <div className="form-grid">
                  <label className="field">
                    <span className="field-label">Icon (emoji)</span>
                    <input
                      value={editing.icon}
                      onChange={(e) => setEditing({ ...editing, icon: e.target.value })}
                      maxLength={4}
                    />
                  </label>
                  <label className="field">
                    <span className="field-label">Medal colour</span>
                    <input
                      type="color"
                      value={editing.color}
                      onChange={(e) => setEditing({ ...editing, color: e.target.value })}
                    />
                  </label>
                </div>
                <label className="field">
                  <span className="field-label">Image URL (optional, replaces the icon)</span>
                  <input
                    value={editing.imageUrl}
                    onChange={(e) => setEditing({ ...editing, imageUrl: e.target.value })}
                    placeholder="https://…"
                  />
                </label>
              </div>

              <div>
                <div className="form-grid">
                  <label className="field">
                    <span className="field-label">When a player's…</span>
                    <select
                      value={editing.rule.metric}
                      onChange={(e) => setEditing({ ...editing, rule: { ...editing.rule, metric: e.target.value } })}
                    >
                      {METRICS.map(([value, label]) => (
                        <option key={value} value={value}>{label}</option>
                      ))}
                    </select>
                  </label>
                  <label className="field">
                    <span className="field-label">is…</span>
                    <select
                      value={editing.rule.op}
                      onChange={(e) => setEditing({ ...editing, rule: { ...editing.rule, op: e.target.value } })}
                    >
                      {OPS.map(([value, label]) => (
                        <option key={value} value={value}>{label}</option>
                      ))}
                    </select>
                  </label>
                  <label className="field">
                    <span className="field-label">this value</span>
                    <input
                      type="number"
                      value={editing.rule.value}
                      onChange={(e) => setEditing({ ...editing, rule: { ...editing.rule, value: Number(e.target.value) } })}
                    />
                  </label>
                  <label className="field">
                    <span className="field-label">Over…</span>
                    <select
                      value={editing.rule.scope}
                      onChange={(e) => setEditing({ ...editing, rule: { ...editing.rule, scope: e.target.value } })}
                    >
                      <option value="match">one match</option>
                      <option value="career">a career</option>
                    </select>
                  </label>
                </div>

                <div className="editor-preview">
                  <BadgeMedal badge={editing} size={72} />
                  <div style={{ minWidth: 0 }}>
                    <strong>{editing.name || 'Badge preview'}</strong>
                    <span className="mono">{editing.rule.metric} {editing.rule.op} {editing.rule.value} per {editing.rule.scope}</span>
                    {preview && (
                      <span className="mono">
                        {preview.count} player{preview.count === 1 ? '' : 's'} would earn this now
                      </span>
                    )}
                  </div>
                </div>

                <div className="form-actions" style={{ marginTop: 14 }}>
                  <button className="btn btn-primary" disabled={busy || !editing.name} onClick={() => saveBadge(editing)}>
                    {editing.id ? 'Save changes' : 'Create badge'}
                  </button>
                  {editing.rule.scope === 'career' && (
                    <button className="btn" onClick={() => runPreview(editing)}>Preview</button>
                  )}
                  <button className="btn btn-ghost" onClick={() => { setEditing(null); setPreview(null); }}>
                    Cancel
                  </button>
                </div>
              </div>
            </div>
          </div>
        </section>
      )}

      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Badge catalogue</h2>
            <p className="panel-sub">Turn a badge off to stop awarding it without deleting the rule.</p>
          </div>
          <div className="panel-actions">
            <span className="count-chip">{badges.length} badges</span>
          </div>
        </div>
        {badges.length === 0 ? (
          <div className="empty">
            <span className="empty-icon"><Icon name="badges" size={16} /></span>
            <strong>No badges yet</strong>
            <p>Create a rule above. Badges award automatically when the matching performance lands.</p>
          </div>
        ) : (
          <div className="badge-list">
            {badges.map((badge) => (
              <div className="badge-row" key={badge.id}>
                <BadgeMedal badge={badge} size={50} />
                <div className="badge-row-main">
                  <strong>{badge.name}</strong>
                  <p>{badge.description}</p>
                  <span className="mono">{badge.rule.metric} {badge.rule.op} {badge.rule.value} · {badge.rule.scope}</span>
                </div>
                <div className="badge-row-meta">
                  <span className={`badge ${badge.active ? 'completed' : 'hiddenp'}`}>
                    {badge.active ? 'active' : 'off'}
                  </span>
                  <span className="earned">{badge.earned} earned</span>
                  <button className="btn btn-sm" onClick={() => editBadge(badge)}>
                    <Icon name="edit" />
                    Edit
                  </button>
                  <button className="btn btn-sm" onClick={() => toggle(badge)}>
                    {badge.active ? 'Turn off' : 'Turn on'}
                  </button>
                  <button className="btn btn-sm btn-danger" onClick={() => remove(badge)}>
                    <Icon name="trash" />
                    Delete
                  </button>
                </div>
              </div>
            ))}
          </div>
        )}
      </section>

      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">MVP weights</h2>
            <p className="panel-sub">
              These numbers drive Player of the Match, best batter, best bowler, fighter and the MVP leaderboard.
            </p>
          </div>
        </div>
        <form onSubmit={saveWeights}>
          <div className="panel-body">
            <div className="weights-grid">
              {Object.keys(WEIGHT_LABELS).map((key) => (
                <label className="field" key={key}>
                  <span className="field-label">{WEIGHT_LABELS[key]}</span>
                  <input
                    type="number"
                    step="0.01"
                    value={weights[key] ?? ''}
                    onChange={(e) => setWeights({ ...weights, [key]: e.target.value })}
                  />
                </label>
              ))}
            </div>
          </div>
          <div className="panel-foot">
            <button className="btn btn-primary btn-sm" disabled={busy}>
              {busy ? 'Saving…' : 'Save weights'}
            </button>
            <span>Save, then run “Recalculate all” to apply to past matches.</span>
          </div>
        </form>
      </section>
    </div>
  );
}
