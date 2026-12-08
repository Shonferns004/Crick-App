import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';
import { Icon } from './icons.jsx';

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

  if (loading && !data) {
    return (
      <div className="panel">
        <div className="skeleton" aria-label="Loading discovery analytics">
          <div className="skeleton-line w-40" />
          <div className="skeleton-line h-28" />
          <div className="skeleton-line w-70" />
          <div className="skeleton-line h-28" />
        </div>
      </div>
    );
  }
  if (!data) {
    return (
      <div className="panel">
        <div className="empty">
          <span className="empty-icon"><Icon name="discovery" size={16} /></span>
          <strong>No analytics data</strong>
          <p>The API returned no discovery metrics for this period. Refresh, or widen the range.</p>
        </div>
      </div>
    );
  }

  const total = data.totals || {};
  const rates = data.rates || {};
  const categories = data.categories || [];
  const topSuggested = data.topSuggested || [];
  const topFollowed = data.topFollowed || [];
  const maxCategory = Math.max(1, ...categories.map((item) => item.impressions));

  const totals = [
    ['Impressions', total.impressions],
    ['Unique viewers', total.uniqueViewers],
    ['Profile opens', total.profileOpens],
    ['Follow clicks', total.followClicks],
    ['Follows completed', total.followCompleted],
    ['Dismissals', total.dismissals],
    ['Unfollows', total.unfollows],
    ['Follows in period', total.followsCreated],
  ];

  return (
    <div className="stack">
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Reporting period</h2>
            <p className="panel-sub">Recommendation impressions and follow conversion for the last {data.days} days.</p>
          </div>
          <div className="panel-actions">
            <label className="field" style={{ minWidth: 120 }}>
              <span className="field-label">Range</span>
              <select value={days} onChange={(e) => setDays(Number(e.target.value))}>
                {[7, 14, 30, 90].map((value) => (
                  <option key={value} value={value}>{value} days</option>
                ))}
              </select>
            </label>
            <button className="btn btn-sm" onClick={load} disabled={loading}>
              <Icon name="refresh" />
              {loading ? 'Refreshing…' : 'Refresh'}
            </button>
          </div>
        </div>
      </section>

      <div className="readout cols-4">
        {totals.map(([label, value]) => (
          <div className="readout-cell" key={label}>
            <span className="readout-label">{label}</span>
            <div className="readout-value">{value ?? 0}</div>
          </div>
        ))}
      </div>

      <div className="rate-grid">
        {[
          ['Profile CTR', percent(rates.profileCtr), 'profile opens ÷ impressions'],
          ['Follow conversion', percent(rates.followConversion), 'follows ÷ follow clicks'],
          ['Dismissal rate', percent(rates.dismissalRate), 'dismissals ÷ impressions'],
        ].map(([label, value, note]) => (
          <div className="rate" key={label}>
            <div className="rate-value">{value}</div>
            <span className="rate-label">{label}</span>
            <span className="readout-note">{note}</span>
          </div>
        ))}
      </div>

      <div className="layout-two">
        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">Impressions by category</h2>
            <div className="panel-actions">
              <span className="count-chip">{categories.length} categories</span>
            </div>
          </div>
          <div className="panel-body">
            {categories.length === 0 && <p className="hint">No impressions recorded in this period.</p>}
            {categories.map((item) => (
              <div className="bar-row" key={item.category}>
                <div className="bar-meta">
                  <span>{item.category}</span>
                  <span className="mono">{item.impressions}</span>
                </div>
                <div className="bar-track">
                  <div
                    className="bar-fill"
                    style={{ width: `${Math.max(2, (item.impressions / maxCategory) * 100)}%` }}
                  />
                </div>
              </div>
            ))}
          </div>
        </section>

        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">Top suggested accounts</h2>
            <div className="panel-actions">
              <span className="count-chip">{topSuggested.length}</span>
            </div>
          </div>
          {topSuggested.length === 0 && <div className="empty"><strong>No suggestions served</strong><p>Recommendation rows will appear here once the app starts serving them.</p></div>}
          {topSuggested.map((item, index) => (
            <div className="rank-row" key={item.id}>
              <span className="rank-index">{String(index + 1).padStart(2, '0')}</span>
              <strong>{item.name}</strong>
              <span className="muted small mono">@{item.username}</span>
              <span className="rank-value">{item.impressions}</span>
            </div>
          ))}
        </section>

        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">Most followed from discovery</h2>
            <div className="panel-actions">
              <span className="count-chip">{topFollowed.length}</span>
            </div>
          </div>
          {topFollowed.length === 0 && <div className="empty"><strong>No discovery follows yet</strong><p>Follows that start from a recommendation will be ranked here.</p></div>}
          {topFollowed.map((item, index) => (
            <div className="rank-row" key={item.id}>
              <span className="rank-index">{String(index + 1).padStart(2, '0')}</span>
              <strong>{item.name}</strong>
              <span className="muted small mono">@{item.username}</span>
              <span className="rank-value">{item.follows}</span>
            </div>
          ))}
        </section>

        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">How to read this</h2>
          </div>
          <div className="panel-body">
            <p className="prose">
              CTR is profile opens divided by impressions. Follow conversion is completed follows divided by follow clicks.
              Dismissal rate is dismissals divided by impressions. These are product diagnostics, not scientific
              probabilities — use them to improve relevance and diversity, not just to maximise follow count.
            </p>
            <p className="prose">Period starts {new Date(Number(data.since)).toLocaleString()}.</p>
          </div>
        </section>
      </div>
    </div>
  );
}
