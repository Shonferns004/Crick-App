import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';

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
      style={{
        width: size,
        height: size,
        borderRadius: '50%',
        background: `radial-gradient(circle at 32% 26%, rgba(255,255,255,0.55), rgba(255,255,255,0.05) 42%), radial-gradient(circle at 50% 60%, ${colour}, #14171a 155%)`,
        boxShadow: `0 6px 16px rgba(0,0,0,0.45), inset 0 0 0 2px rgba(255,255,255,0.18), inset 0 -6px 14px rgba(0,0,0,0.35)`,
        display: 'grid',
        placeItems: 'center',
        fontSize: size * 0.4,
        position: 'relative',
        flex: '0 0 auto',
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

  if (loading && badges.length === 0) return <p className="muted">Loading badges…</p>;

  return (
    <>
      <div className="card" style={{ marginBottom: 16 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
          <div style={{ flex: 1 }}>
            <h3 style={{ margin: 0 }}>Achievement badges</h3>
            <p className="muted small" style={{ margin: '4px 0 0' }}>
              Create 3D medals with a rule. They are awarded automatically when a match finishes, and
              shown on the player's profile and the match summary.
            </p>
          </div>
          <button className="primary" onClick={() => editBadge(null)}>
            New badge
          </button>
          <button onClick={recalculate} disabled={busy}>
            {busy ? 'Working…' : 'Recalculate all'}
          </button>
        </div>
      </div>

      {editing && (
        <div className="card" style={{ marginBottom: 16 }}>
          <h3>{editing.id ? 'Edit badge' : 'New badge'}</h3>
          <div style={{ display: 'grid', gridTemplateColumns: 'minmax(0, 1fr) minmax(0, 1fr)', gap: 16 }}>
            <div>
              <label>
                Name
                <input
                  value={editing.name}
                  onChange={(e) => setEditing({ ...editing, name: e.target.value })}
                  placeholder="Fifty Up"
                />
              </label>
              <label>
                Description
                <input
                  value={editing.description}
                  onChange={(e) => setEditing({ ...editing, description: e.target.value })}
                  placeholder="Score 50 or more in an innings"
                />
              </label>
              <label>
                Icon (emoji)
                <input
                  value={editing.icon}
                  onChange={(e) => setEditing({ ...editing, icon: e.target.value })}
                  maxLength={4}
                />
              </label>
              <label>
                Image URL (optional, replaces the icon)
                <input
                  value={editing.imageUrl}
                  onChange={(e) => setEditing({ ...editing, imageUrl: e.target.value })}
                  placeholder="https://…"
                />
              </label>
              <label>
                Medal colour
                <input
                  type="color"
                  value={editing.color}
                  onChange={(e) => setEditing({ ...editing, color: e.target.value })}
                />
              </label>
            </div>
            <div>
              <label>
                When a player's…
                <select
                  value={editing.rule.metric}
                  onChange={(e) =>
                    setEditing({
                      ...editing,
                      rule: { ...editing.rule, metric: e.target.value },
                    })
                  }
                >
                  {METRICS.map(([value, label]) => (
                    <option key={value} value={value}>
                      {label}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                is…
                <select
                  value={editing.rule.op}
                  onChange={(e) =>
                    setEditing({ ...editing, rule: { ...editing.rule, op: e.target.value } })
                  }
                >
                  {OPS.map(([value, label]) => (
                    <option key={value} value={value}>
                      {label}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                this value
                <input
                  type="number"
                  value={editing.rule.value}
                  onChange={(e) =>
                    setEditing({
                      ...editing,
                      rule: { ...editing.rule, value: Number(e.target.value) },
                    })
                  }
                />
              </label>
              <label>
                Over…
                <select
                  value={editing.rule.scope}
                  onChange={(e) =>
                    setEditing({ ...editing, rule: { ...editing.rule, scope: e.target.value } })
                  }
                >
                  <option value="match">one match</option>
                  <option value="career">a career</option>
                </select>
              </label>
              <div style={{ display: 'flex', alignItems: 'center', gap: 16, marginTop: 12 }}>
                <BadgeMedal badge={editing} size={80} />
                <div>
                  <strong>{editing.name || 'Badge preview'}</strong>
                  <div className="muted small">
                    {editing.rule.metric} {editing.rule.op} {editing.rule.value} per{' '}
                    {editing.rule.scope}
                  </div>
                  {preview && (
                    <div className="muted small">
                      {preview.count} player{preview.count === 1 ? '' : 's'} would earn this now
                    </div>
                  )}
                </div>
              </div>
              <div style={{ display: 'flex', gap: 8, marginTop: 16, flexWrap: 'wrap' }}>
                <button className="primary" disabled={busy || !editing.name} onClick={() => saveBadge(editing)}>
                  {editing.id ? 'Save changes' : 'Create badge'}
                </button>
                {editing.rule.scope === 'career' && (
                  <button onClick={() => runPreview(editing)}>Preview</button>
                )}
                <button onClick={() => { setEditing(null); setPreview(null); }}>Cancel</button>
              </div>
            </div>
          </div>
        </div>
      )}

      <div className="card" style={{ marginBottom: 16 }}>
        <h3>Badges</h3>
        {badges.length === 0 && <p className="muted">No badges yet.</p>}
        <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          {badges.map((badge) => (
            <div
              key={badge.id}
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 14,
                padding: '10px 12px',
                borderRadius: 14,
                background: '#171a1f',
              }}
            >
              <BadgeMedal badge={badge} size={54} />
              <div style={{ flex: 1, minWidth: 0 }}>
                <strong>{badge.name}</strong>
                <div className="muted small">{badge.description}</div>
                <div className="muted small mono">
                  {badge.rule.metric} {badge.rule.op} {badge.rule.value} · {badge.rule.scope}
                </div>
              </div>
              <span className={`badge ${badge.active ? 'completed' : 'hiddenp'}`}>
                {badge.active ? 'active' : 'off'}
              </span>
              <span className="muted small">{badge.earned} earned</span>
              <button onClick={() => editBadge(badge)}>Edit</button>
              <button onClick={() => toggle(badge)}>{badge.active ? 'Turn off' : 'Turn on'}</button>
              <button className="danger" onClick={() => remove(badge)}>
                Delete
              </button>
            </div>
          ))}
        </div>
      </div>

      <div className="card">
        <h3>MVP weights</h3>
        <p className="muted small">
          These numbers drive Player of the Match, best batter, best bowler, fighter and the MVP
          leaderboard. Save, then run "Recalculate all" to apply to past matches.
        </p>
        <form onSubmit={saveWeights}>
          <div
            style={{
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fit, minmax(230px, 1fr))',
              gap: 12,
              marginBottom: 16,
            }}
          >
            {Object.keys(WEIGHT_LABELS).map((key) => (
              <label key={key} style={{ fontSize: 12 }}>
                {WEIGHT_LABELS[key]}
                <input
                  type="number"
                  step="0.01"
                  value={weights[key] ?? ''}
                  onChange={(e) => setWeights({ ...weights, [key]: e.target.value })}
                />
              </label>
            ))}
          </div>
          <button className="primary" disabled={busy}>
            {busy ? 'Saving…' : 'Save weights'}
          </button>
        </form>
      </div>
    </>
  );
}
