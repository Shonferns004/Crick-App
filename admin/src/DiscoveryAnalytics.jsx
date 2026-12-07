import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';

const percent = (value) => `${Number(value || 0).toFixed(1)}%`;

export default function DiscoveryAnalytics({ base, notify }) {
  const [days, setDays] = useState(30);
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const result = await api(base, `/admin/discovery/analytics?days=${days}`);
      setData(result);
    } catch (err) {
      notify(err.message);
    } finally {
      setLoading(false);
    }
  }, [base, days, notify]);

  useEffect(() => {
    load();
  }, [load]);

  if (loading && !data) return <p className="muted">Loading discovery analytics…</p>;
  if (!data) return <p className="muted">No analytics data.</p>;

  const total = data.totals || {};
  const rates = data.rates || {};
  const categories = data.categories || [];
  const topSuggested = data.topSuggested || [];
  const topFollowed = data.topFollowed || [];
  const maxCategory = Math.max(1, ...categories.map((item) => item.impressions));

  return (
    <div>
      <div className="card" style={{ marginBottom: 16 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10, justifyContent: 'space-between', flexWrap: 'wrap' }}>
          <div>
            <h3 style={{ margin: 0 }}>Discovery analytics</h3>
            <p className="muted small" style={{ margin: '4px 0 0' }}>
              Recommendation impressions and follow conversion for the last {data.days} days.
            </p>
          </div>
          <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
            <select value={days} onChange={(e) => setDays(Number(e.target.value))}>
              {[7, 14, 30, 90].map((value) => (
                <option key={value} value={value}>{value} days</option>
              ))}
            </select>
            <button onClick={load} disabled={loading}>{loading ? 'Refreshing…' : 'Refresh'}</button>
          </div>
        </div>
      </div>

      <div className="stats" style={{ marginBottom: 16 }}>
        {[
          ['Impressions', total.impressions],
          ['Unique viewers', total.uniqueViewers],
          ['Profile opens', total.profileOpens],
          ['Follow clicks', total.followClicks],
          ['Follows completed', total.followCompleted],
          ['Dismissals', total.dismissals],
          ['Unfollows', total.unfollows],
          ['Follows in period', total.followsCreated],
        ].map(([label, value]) => (
          <div className="stat" key={label}>
            <div className="v">{value ?? 0}</div>
            <div className="l">{label}</div>
          </div>
        ))}
      </div>

      <div className="stats" style={{ marginBottom: 16 }}>
        {[
          ['Profile CTR', percent(rates.profileCtr)],
          ['Follow conversion', percent(rates.followConversion)],
          ['Dismissal rate', percent(rates.dismissalRate)],
        ].map(([label, value]) => (
          <div className="stat" key={label}>
            <div className="v">{value}</div>
            <div className="l">{label}</div>
          </div>
        ))}
      </div>

      <div style={{ display: 'grid', gridTemplateColumns: 'minmax(0, 1fr) minmax(0, 1fr)', gap: 16 }}>
        <div className="card">
          <h3>Impressions by category</h3>
          {categories.length === 0 && <p className="muted small">No impressions yet.</p>}
          {categories.map((item) => (
            <div key={item.category} style={{ marginBottom: 10 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 11, marginBottom: 4 }}>
                <span>{item.category}</span>
                <span className="mono">{item.impressions}</span>
              </div>
              <div style={{ height: 6, borderRadius: 999, background: '#222a33', overflow: 'hidden' }}>
                <div
                  style={{
                    width: `${Math.max(3, (item.impressions / maxCategory) * 100)}%`,
                    height: '100%',
                    background: 'var(--lime)',
                  }}
                />
              </div>
            </div>
          ))}
        </div>

        <div className="card">
          <h3>Top suggested accounts</h3>
          {topSuggested.length === 0 && <p className="muted small">No suggestions served yet.</p>}
          {topSuggested.map((item, index) => (
            <div className="list-row" key={item.id}>
              <span className="mono">{index + 1}</span>
              <strong>{item.name}</strong>
              <span className="muted small">@{item.username}</span>
              <span style={{ marginLeft: 'auto' }}>{item.impressions}</span>
            </div>
          ))}
        </div>

        <div className="card">
          <h3>Most followed from discovery</h3>
          {topFollowed.length === 0 && <p className="muted small">No discovery follows yet.</p>}
          {topFollowed.map((item, index) => (
            <div className="list-row" key={item.id}>
              <span className="mono">{index + 1}</span>
              <strong>{item.name}</strong>
              <span className="muted small">@{item.username}</span>
              <span style={{ marginLeft: 'auto' }}>{item.follows}</span>
            </div>
          ))}
        </div>

        <div className="card">
          <h3>How to read this</h3>
          <p className="muted small" style={{ lineHeight: 1.6 }}>
            CTR is profile opens divided by impressions. Follow conversion is completed follows divided by follow clicks.
            Dismissal rate is dismissals divided by impressions. These are product diagnostics, not scientific
            probabilities. Use them to improve relevance and diversity, not just maximize follow count.
          </p>
          <p className="muted small">
            Period starts {new Date(Number(data.since)).toLocaleString()}.
          </p>
        </div>
      </div>
    </div>
  );
}
