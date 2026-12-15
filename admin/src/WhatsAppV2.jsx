import { useCallback, useEffect, useMemo, useState } from 'react';
import { adminV1Api, fmtDate } from './api.js';
import { Icon } from './icons.jsx';

const CATEGORIES = [
  'AUTH_OTP',
  'ACCOUNT_VERIFICATION',
  'TEAM_INVITATION',
  'TOURNAMENT_REGISTRATION',
  'TOURNAMENT_NOTIFICATION',
  'MATCH_NOTIFICATION',
  'OFFICIAL_ASSIGNMENT',
  'CUSTOMER_SUPPORT',
];

const SECTIONS = [
  ['overview', 'Overview'],
  ['accounts', 'Accounts'],
  ['routing', 'Routing'],
  ['otp', 'OTP policy'],
  ['templates', 'Templates'],
  ['queue', 'Queue'],
  ['audit', 'Audit'],
];

const EMPTY_ACCOUNT = {
  name: '',
  provider: 'meta',
  phoneNumberId: '',
  wabaId: '',
  accessToken: '',
  appSecret: '',
  webhookVerifyToken: '',
  graphVersion: 'v21.0',
  otpTemplateName: '',
  templateLanguage: 'en',
};

const EMPTY_TEMPLATE = {
  templateKey: '',
  name: '',
  category: 'CUSTOM',
  body: '',
  enabled: true,
};

const EMPTY_MAPPING = {
  templateKey: '',
  provider: 'meta',
  providerTemplateName: '',
  language: 'en',
  componentsText: '[]',
};

const DEFAULT_POLICY = {
  ttlSeconds: 300,
  resendSeconds: 60,
  maxAttempts: 5,
  perPhonePerHour: 5,
  perIpHour: 15,
};

function statusTone(status) {
  if (status === 'accepted' || status === 'delivered' || status === 'read') return 'completed';
  if (status === 'failed' || status === 'dead_letter' || status === 'unknown') return 'hiddenp';
  return 'setup';
}

export default function WhatsAppV2({ base, notify }) {
  const [admin, setAdmin] = useState({ username: 'admin', role: 'admin' });
  const [busy, setBusy] = useState('');
  const [section, setSection] = useState('overview');
  const [overview, setOverview] = useState(null);
  const [accounts, setAccounts] = useState([]);
  const [routing, setRouting] = useState([]);
  const [routeDrafts, setRouteDrafts] = useState({});
  const [templates, setTemplates] = useState([]);
  const [mappings, setMappings] = useState([]);
  const [policy, setPolicy] = useState(DEFAULT_POLICY);
  const [jobs, setJobs] = useState([]);
  const [jobStatus, setJobStatus] = useState('');
  const [audit, setAudit] = useState([]);
  const [accountForm, setAccountForm] = useState(EMPTY_ACCOUNT);
  const [accountStatus, setAccountStatus] = useState({});
  const [templateForm, setTemplateForm] = useState(EMPTY_TEMPLATE);
  const [mappingForm, setMappingForm] = useState(EMPTY_MAPPING);

  // Shared admin-key shell: actions run directly, no extra TOTP prompt.
  const askStepUp = useCallback(async () => 'admin-key', []);

  const loadAll = useCallback(async () => {
    setBusy('loading');
    try {
      const [me, ov, acc, route, tpl, pol, msg, logs] = await Promise.all([
        adminV1Api(base, 'GET', '/auth/me'),
        adminV1Api(base, 'GET', '/whatsapp/overview'),
        adminV1Api(base, 'GET', '/whatsapp/accounts'),
        adminV1Api(base, 'GET', '/whatsapp/routing'),
        adminV1Api(base, 'GET', '/whatsapp/templates'),
        adminV1Api(base, 'GET', '/whatsapp/otp-settings'),
        adminV1Api(base, 'GET', `/whatsapp/messages?limit=100${jobStatus ? `&status=${jobStatus}` : ''}`),
        adminV1Api(base, 'GET', '/audit-logs?limit=60'),
      ]);
      setAdmin(me.admin);
      setOverview(ov);
      setAccounts(acc.items || []);
      setRouting(route.items || []);
      const nextDrafts = {};
      for (const item of route.items || []) {
        nextDrafts[item.category] = {
          providerAccountId: item.providerAccountId || '',
          templateKey: item.templateKey || '',
          enabled: item.enabled !== false,
        };
      }
      setRouteDrafts(nextDrafts);
      setTemplates(tpl.templates || []);
      setMappings(tpl.mappings || []);
      setPolicy({ ...DEFAULT_POLICY, ...(pol.policy || {}) });
      setJobs(msg.items || []);
      setAudit(logs.items || []);
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy('');
    }
  }, [base, jobStatus, notify]);

  useEffect(() => {
    loadAll();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [jobStatus]);

  async function sensitive(action, run, successMessage) {
    if (busy) return;
    const totp = await askStepUp();
    if (!totp) return;
    setBusy(action);
    try {
      await run(totp);
      if (successMessage) notify(successMessage);
      await loadAll();
    } catch (err) {
      if (err.code === 'STEP_UP_REQUIRED') notify('Invalid or expired authenticator code.');
      else if (err.code === 'OTP_NO_RETRY') notify('OTP messages are never retried — request a fresh code.');
      else notify(err.message);
    } finally {
      setBusy('');
    }
  }

  const metaAccounts = useMemo(() => accounts, [accounts]);

  /* --------------------------------------------------------------- console */

  const activeAccounts = metaAccounts.filter((a) => a.status !== 'disabled');

  const saveAccount = (event) => {
    event.preventDefault();
    const f = accountForm;
    if (!f.name.trim()) {
      notify('Account name is required');
      return;
    }
    let config = {};
    if (f.provider === 'meta') {
      config = {
        wabaId: f.wabaId.trim(),
        phoneNumberId: f.phoneNumberId.trim(),
        accessToken: f.accessToken.trim(),
        appSecret: f.appSecret.trim(),
        webhookVerifyToken: f.webhookVerifyToken.trim(),
        graphVersion: f.graphVersion.trim() || 'v21.0',
        templateLanguage: f.templateLanguage.trim() || 'en',
      };
      if (f.otpTemplateName.trim()) config.otpTemplateName = f.otpTemplateName.trim();
    }
    sensitive(
      'save-account',
      (totp) =>
        adminV1Api(base, 'POST', '/whatsapp/accounts', {
          stepUp: totp,
          body: { name: f.name.trim(), provider: f.provider, config },
        }),
      'Provider account saved',
    ).then(() => setAccountForm(EMPTY_ACCOUNT));
  };

  const runAccountAction = async (account, action) => {
    if (action === 'status') {
      try {
        const res = await adminV1Api(base, 'GET', `/whatsapp/accounts/${account.id}/status`);
        setAccountStatus((cur) => ({ ...cur, [account.id]: res.status }));
      } catch (err) {
        notify(err.message);
      }
      return;
    }
    if (action === 'delete') {
      await sensitive(
        `delete:${account.id}`,
        (totp) =>
          adminV1Api(base, 'DELETE', `/whatsapp/accounts/${account.id}`, { stepUp: totp }),
        'Provider account deleted',
      );
      return;
    }
    await sensitive(
      `${action}:${account.id}`,
      (totp) =>
        adminV1Api(base, 'POST', `/whatsapp/accounts/${account.id}/${action}`, { stepUp: totp }),
      `Account ${action} requested`,
    );
    if (action === 'connect' || action === 'restart') runAccountAction(account, 'status');
  };

  const saveRoute = (category) => {
    const draft = routeDrafts[category] || {};
    sensitive(
      `route:${category}`,
      (totp) =>
        adminV1Api(base, 'PATCH', `/whatsapp/routing/${category}`, {
          stepUp: totp,
          body: {
            providerAccountId: draft.providerAccountId || null,
            templateKey: draft.templateKey || '',
            enabled: draft.enabled !== false,
          },
        }),
      `Routing saved for ${category}`,
    );
  };

  const savePolicy = (event) => {
    event.preventDefault();
    sensitive(
      'save-policy',
      (totp) =>
        adminV1Api(base, 'PATCH', '/whatsapp/otp-settings', {
          stepUp: totp,
          body: {
            ttlSeconds: Number(policy.ttlSeconds),
            resendSeconds: Number(policy.resendSeconds),
            maxAttempts: Number(policy.maxAttempts),
            perPhonePerHour: Number(policy.perPhonePerHour),
            perIpHour: Number(policy.perIpHour),
          },
        }),
      'OTP policy updated',
    );
  };

  const saveTemplate = (event) => {
    event.preventDefault();
    const f = templateForm;
    if (!f.templateKey.trim() || !f.name.trim() || !f.body.trim()) {
      notify('Template key, name and body are required');
      return;
    }
    sensitive(
      'save-template',
      (totp) =>
        adminV1Api(base, 'POST', '/whatsapp/templates', {
          stepUp: totp,
          body: {
            templateKey: f.templateKey.trim().toUpperCase(),
            name: f.name.trim(),
            category: f.category,
            body: f.body,
            enabled: Boolean(f.enabled),
          },
        }),
      'Template saved',
    );
  };

  const deleteTemplate = (templateKey) => {
    sensitive(
      `delete-template:${templateKey}`,
      (totp) =>
        adminV1Api(base, 'DELETE', `/whatsapp/templates/${encodeURIComponent(templateKey)}`, {
          stepUp: totp,
        }),
      'Template deleted',
    );
  };

  const saveMapping = (event) => {
    event.preventDefault();
    const f = mappingForm;
    if (!f.templateKey.trim() || !f.providerTemplateName.trim()) {
      notify('Choose a template and enter the provider template name');
      return;
    }
    let components;
    try {
      components = JSON.parse(f.componentsText || '[]');
      if (!Array.isArray(components)) throw new Error('not array');
    } catch {
      notify('Components must be a JSON array, e.g. [{"variable":"name"}]');
      return;
    }
    sensitive(
      'save-mapping',
      (totp) =>
        adminV1Api(
          base,
          'PUT',
          `/whatsapp/templates/${encodeURIComponent(f.templateKey)}/mappings/${f.provider}`,
          {
            stepUp: totp,
            body: {
              providerTemplateName: f.providerTemplateName.trim(),
              language: f.language.trim() || 'en',
              components,
              status: 'active',
            },
          },
        ),
      'Template mapping saved',
    );
  };

  const deleteMapping = (id) => {
    sensitive(
      `delete-mapping:${id}`,
      (totp) => adminV1Api(base, 'DELETE', `/whatsapp/mappings/${id}`, { stepUp: totp }),
      'Template mapping deleted',
    );
  };

  const retryJob = (job) => {
    sensitive(
      `retry:${job.id}`,
      (totp) =>
        adminV1Api(base, 'POST', `/whatsapp/messages/${job.id}/retry`, { stepUp: totp }),
      'Message requeued',
    );
  };

  return (
    <div className="stack">
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">WhatsApp provider console (V2)</h2>
            <p className="panel-sub">
              Routed providers, OTP policy, templates, durable queue and audit. Secrets are write-only.
            </p>
          </div>
          <div className="panel-actions">
            <span className="count-chip">
              {admin?.username || 'admin'} · {admin?.role || 'admin'}
            </span>
            <button className="btn" onClick={loadAll} disabled={busy === 'loading'}>
              <Icon name="refresh" /> {busy === 'loading' ? 'Loading…' : 'Refresh'}
            </button>
          </div>
        </div>
        <div className="panel-body">
          <div className="page-actions" style={{ flexWrap: 'wrap' }}>
            {SECTIONS.map(([id, label]) => (
              <button
                key={id}
                className={`btn${section === id ? ' btn-primary' : ''}`}
                onClick={() => setSection(id)}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
      </section>

      {section === 'overview' && (
        <section className="panel">
          <div className="panel-head">
            <div>
              <h2 className="panel-title">Provider overview</h2>
              <p className="panel-sub">Real queue counts, accounts and routing at a glance.</p>
            </div>
          </div>
          <div className="panel-body stack">
            <div className="page-actions" style={{ flexWrap: 'wrap' }}>
              {Object.entries(overview?.jobs?.byStatus || {}).map(([status, count]) => (
                <span key={status} className={`badge ${statusTone(status)}`}>
                  {status}: {count}
                </span>
              ))}
              <span className="count-chip">
                Oldest queued age:{' '}
                {overview?.jobs?.oldestQueuedAgeMs
                  ? `${Math.round(overview.jobs.oldestQueuedAgeMs / 1000)}s`
                  : '0s'}
              </span>
              <span className="count-chip">{accounts.length} provider accounts</span>
              <span className="count-chip">OTP TTL {policy.ttlSeconds}s</span>
              <span className="count-chip">Resend {policy.resendSeconds}s</span>
            </div>
            <div className="page-actions" style={{ flexWrap: 'wrap' }}>
              {routing.length === 0 && (
                <span className="muted small">No routing rules yet — unconfigured categories use the dev mock outside production.</span>
              )}
              {routing.map((rule) => (
                <span key={rule.category} className="count-chip">
                  {rule.category} → {rule.providerAccountId || 'unset'}
                  {rule.enabled ? '' : ' (off)'} · v{rule.version}
                </span>
              ))}
            </div>
          </div>
        </section>
      )}

      {section === 'accounts' && (
        <>
          <section className="panel">
            <div className="panel-head">
              <div>
                <h2 className="panel-title">Provider accounts</h2>
                <p className="panel-sub">
                  Meta Cloud API (production) or Baileys (development). Mock accounts are rejected in production.
                </p>
              </div>
              <div className="panel-actions">
                <span className="count-chip">{accounts.length} accounts</span>
              </div>
            </div>
            <div className="panel-body stack">
              {accounts.length === 0 && (
                <div className="empty">
                  <span className="empty-icon"><Icon name="whatsapp" size={16} /></span>
                  <strong>No provider account</strong>
                  <p>Add Meta Cloud API credentials for production or a development account below.</p>
                </div>
              )}
              {accounts.length > 0 && (
                <div className="table-wrap">
                  <table className="table">
                    <thead>
                      <tr>
                        <th>Account</th>
                        <th>Provider</th>
                        <th>Status</th>
                        <th>Health</th>
                        <th>Actions</th>
                      </tr>
                    </thead>
                    <tbody>
                      {accounts.map((account) => {
                        const st = accountStatus[account.id];
                        return (
                          <tr key={account.id}>
                            <td>
                              <strong>{account.name}</strong>
                              <div className="muted small mono">{account.id}</div>
                              {st?.qrDataUrl && (
                                <div className="whatsapp-qr" style={{ marginTop: 8 }}>
                                  <img src={st.qrDataUrl} alt="WhatsApp QR" style={{ width: 180 }} />
                                  <span className="muted small">Scan with WhatsApp → Linked devices</span>
                                </div>
                              )}
                              {st && (
                                <div className="muted small">
                                  State: {st.state || (st.connected ? 'connected' : 'offline')}
                                  {st.phone ? ` · ${st.phone}` : ''}
                                  {st.error ? ` · ${st.error}` : ''}
                                </div>
                              )}
                            </td>
                            <td className="mono small">{account.provider}</td>
                            <td>
                              <span className={`badge ${account.status === 'active' ? 'completed' : 'setup'}`}>
                                {account.status}
                              </span>
                            </td>
                            <td className="muted small">
                              {account.lastHealthAt ? fmtDate(account.lastHealthAt) : 'never'}
                              {account.lastError ? <div className="error">{account.lastError}</div> : null}
                            </td>
                            <td>
                              <div className="page-actions" style={{ flexWrap: 'wrap' }}>
                                <button className="btn" onClick={() => runAccountAction(account, 'status')}>
                                  Status
                                </button>
                                <button className="btn" onClick={() => runAccountAction(account, 'test')}>
                                  Test
                                </button>
                                {account.provider === 'baileys' && (
                                  <>
                                    <button className="btn" onClick={() => runAccountAction(account, 'connect')}>
                                      Connect / QR
                                    </button>
                                    <button className="btn" onClick={() => runAccountAction(account, 'disconnect')}>
                                      Unlink
                                    </button>
                                  </>
                                )}
                                <button className="btn btn-danger" onClick={() => runAccountAction(account, 'delete')}>
                                  Delete
                                </button>
                              </div>
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          </section>

          <section className="panel">
            <div className="panel-head">
              <div>
                <h2 className="panel-title">Add provider account</h2>
                <p className="panel-sub">Credentials are encrypted at rest and never returned by the API.</p>
              </div>
            </div>
            <div className="panel-body">
              <form onSubmit={saveAccount} className="stack" style={{ maxWidth: 620 }}>
                <label className="field">
                  <span className="field-label">Account name</span>
                  <input
                    value={accountForm.name}
                    onChange={(e) => setAccountForm({ ...accountForm, name: e.target.value })}
                    placeholder="Meta main number"
                  />
                </label>
                <label className="field">
                  <span className="field-label">Provider</span>
                  <select
                    value={accountForm.provider}
                    onChange={(e) => setAccountForm({ ...accountForm, provider: e.target.value })}
                  >
                    <option value="meta">Meta Cloud API (official)</option>
                    <option value="baileys">Baileys (development)</option>
                    <option value="mock">Mock (development only)</option>
                  </select>
                </label>
                {accountForm.provider === 'meta' && (
                  <>
                    {[
                      ['wabaId', 'WhatsApp Business Account ID (WABA)'],
                      ['phoneNumberId', 'Phone number ID'],
                      ['accessToken', 'System user access token'],
                      ['appSecret', 'App secret (webhook signature)'],
                      ['webhookVerifyToken', 'Webhook verify token'],
                      ['graphVersion', 'Graph API version'],
                      ['otpTemplateName', 'Approved OTP template name (optional)'],
                      ['templateLanguage', 'Template language'],
                    ].map(([key, label]) => (
                      <label className="field" key={key}>
                        <span className="field-label">{label}</span>
                        <input
                          type={key === 'accessToken' || key === 'appSecret' ? 'password' : 'text'}
                          value={accountForm[key]}
                          autoComplete="off"
                          onChange={(e) => setAccountForm({ ...accountForm, [key]: e.target.value })}
                        />
                      </label>
                    ))}
                  </>
                )}
                {accountForm.provider === 'baileys' && (
                  <p className="hint muted small">
                    Uses the existing Baileys socket/QR session on the backend. Blocked in production by default
                    (<code>WHATSAPP_ALLOW_BAILEYS_IN_PRODUCTION</code>).
                  </p>
                )}
                <div className="page-actions">
                  <button className="btn btn-primary" type="submit" disabled={Boolean(busy)}>
                    Save account
                  </button>
                </div>
              </form>
            </div>
          </section>
        </>
      )}

      {section === 'routing' && (
        <section className="panel">
          <div className="panel-head">
            <div>
              <h2 className="panel-title">Category routing</h2>
              <p className="panel-sub">
                Each category maps to one provider account and logical template. Saving bumps the routing
                version; queued jobs stay pinned to their provider.
              </p>
            </div>
          </div>
          <div className="panel-body stack">
            {CATEGORIES.map((category) => {
              const draft = routeDrafts[category] || {
                providerAccountId: '',
                templateKey: '',
                enabled: true,
              };
              return (
                <div
                  key={category}
                  className="panel-body"
                  style={{ border: '1px solid var(--line, #2a2a2e)', borderRadius: 12, padding: 14 }}
                >
                  <div className="whatsapp-template-head">
                    <code>{category}</code>
                    <button
                      className="btn btn-primary"
                      disabled={Boolean(busy)}
                      onClick={() => saveRoute(category)}
                    >
                      Save
                    </button>
                  </div>
                  <div className="page-actions" style={{ flexWrap: 'wrap', marginTop: 10 }}>
                    <label className="field">
                      <span className="field-label">Provider account</span>
                      <select
                        value={draft.providerAccountId}
                        onChange={(e) =>
                          setRouteDrafts({
                            ...routeDrafts,
                            [category]: { ...draft, providerAccountId: e.target.value },
                          })
                        }
                      >
                        <option value="">— none —</option>
                        {activeAccounts.map((a) => (
                          <option key={a.id} value={a.id}>
                            {a.name} ({a.provider})
                          </option>
                        ))}
                      </select>
                    </label>
                    <label className="field">
                      <span className="field-label">Logical template key</span>
                      <input
                        value={draft.templateKey}
                        placeholder={category === 'AUTH_OTP' ? 'AUTH_LOGIN_OTP' : ''}
                        onChange={(e) =>
                          setRouteDrafts({
                            ...routeDrafts,
                            [category]: { ...draft, templateKey: e.target.value.toUpperCase() },
                          })
                        }
                      />
                    </label>
                    <label className="whatsapp-enabled">
                      <input
                        type="checkbox"
                        checked={draft.enabled !== false}
                        onChange={(e) =>
                          setRouteDrafts({
                            ...routeDrafts,
                            [category]: { ...draft, enabled: e.target.checked },
                          })
                        }
                      />
                      Enabled
                    </label>
                  </div>
                </div>
              );
            })}
          </div>
        </section>
      )}

      {section === 'otp' && (
        <section className="panel">
          <div className="panel-head">
            <div>
              <h2 className="panel-title">OTP policy</h2>
              <p className="panel-sub">
                Values are clamped server-side (TTL 60–600s, resend 30–300s, attempts 3–10).
              </p>
            </div>
          </div>
          <div className="panel-body">
            <form onSubmit={savePolicy} className="stack" style={{ maxWidth: 480 }}>
              {[
                ['ttlSeconds', 'Code lifetime (seconds)'],
                ['resendSeconds', 'Resend cooldown (seconds)'],
                ['maxAttempts', 'Maximum verification attempts'],
                ['perPhonePerHour', 'Max codes per phone per hour'],
                ['perIpHour', 'Max codes per IP per hour'],
              ].map(([key, label]) => (
                <label className="field" key={key}>
                  <span className="field-label">{label}</span>
                  <input
                    type="number"
                    value={policy[key]}
                    onChange={(e) => setPolicy({ ...policy, [key]: e.target.value })}
                  />
                </label>
              ))}
              <div className="page-actions">
                <button className="btn btn-primary" type="submit" disabled={Boolean(busy)}>
                  Save OTP policy
                </button>
              </div>
            </form>
          </div>
        </section>
      )}

      {section === 'templates' && (
        <>
          <section className="panel">
            <div className="panel-head">
              <div>
                <h2 className="panel-title">Message templates</h2>
                <p className="panel-sub">Logical templates (versioned) and their provider mappings.</p>
              </div>
              <div className="panel-actions">
                <span className="count-chip">{templates.length} templates</span>
              </div>
            </div>
            <div className="panel-body stack">
              {templates.map((t) => (
                <div key={t.templateKey} className="whatsapp-template">
                  <div className="whatsapp-template-head">
                    <code>{t.templateKey}</code>
                    <div className="panel-actions">
                      <span className="count-chip">v{t.version}</span>
                      <span className={`badge ${t.enabled ? 'completed' : 'hiddenp'}`}>
                        {t.enabled ? 'enabled' : 'disabled'}
                      </span>
                      <button
                        className="btn"
                        onClick={() =>
                          setTemplateForm({
                            templateKey: t.templateKey,
                            name: t.name,
                            category: t.category || 'CUSTOM',
                            body: t.body,
                            enabled: Boolean(t.enabled),
                          })
                        }
                      >
                        Edit
                      </button>
                      <button className="btn btn-danger" onClick={() => deleteTemplate(t.templateKey)}>
                        Delete
                      </button>
                    </div>
                  </div>
                  <div className="muted small">
                    {t.name} · {t.category}
                  </div>
                  <pre className="muted small" style={{ whiteSpace: 'pre-wrap', margin: '8px 0 0' }}>
                    {t.body}
                  </pre>
                </div>
              ))}
            </div>
          </section>

          <section className="panel">
            <div className="panel-head">
              <div>
                <h2 className="panel-title">Create / update template</h2>
                <p className="panel-sub">Keys are upper-case logical names such as AUTH_LOGIN_OTP.</p>
              </div>
            </div>
            <div className="panel-body">
              <form onSubmit={saveTemplate} className="stack" style={{ maxWidth: 620 }}>
                <div className="page-actions" style={{ flexWrap: 'wrap' }}>
                  <label className="field">
                    <span className="field-label">Template key</span>
                    <input
                      value={templateForm.templateKey}
                      placeholder="TOURNAMENT_FIXTURES_PUBLISHED"
                      onChange={(e) =>
                        setTemplateForm({ ...templateForm, templateKey: e.target.value.toUpperCase() })
                      }
                    />
                  </label>
                  <label className="field">
                    <span className="field-label">Category</span>
                    <select
                      value={templateForm.category}
                      onChange={(e) => setTemplateForm({ ...templateForm, category: e.target.value })}
                    >
                      {[...CATEGORIES, 'CUSTOM'].map((c) => (
                        <option key={c} value={c}>{c}</option>
                      ))}
                    </select>
                  </label>
                </div>
                <label className="field">
                  <span className="field-label">Name</span>
                  <input
                    value={templateForm.name}
                    onChange={(e) => setTemplateForm({ ...templateForm, name: e.target.value })}
                  />
                </label>
                <label className="field">
                  <span className="field-label">Body</span>
                  <textarea
                    rows={4}
                    value={templateForm.body}
                    onChange={(e) => setTemplateForm({ ...templateForm, body: e.target.value })}
                  />
                </label>
                <label className="whatsapp-enabled">
                  <input
                    type="checkbox"
                    checked={templateForm.enabled}
                    onChange={(e) => setTemplateForm({ ...templateForm, enabled: e.target.checked })}
                  />
                  Enabled
                </label>
                <div className="page-actions">
                  <button className="btn btn-primary" type="submit" disabled={Boolean(busy)}>
                    Save template
                  </button>
                </div>
              </form>
            </div>
          </section>

          <section className="panel">
            <div className="panel-head">
              <div>
                <h2 className="panel-title">Provider mappings</h2>
                <p className="panel-sub">Map logical templates to approved Meta template names/languages.</p>
              </div>
            </div>
            <div className="panel-body stack">
              {mappings.length > 0 && (
                <div className="table-wrap">
                  <table className="table">
                    <thead>
                      <tr>
                        <th>Template</th>
                        <th>Provider</th>
                        <th>Provider template</th>
                        <th>Language</th>
                        <th>Status</th>
                        <th />
                      </tr>
                    </thead>
                    <tbody>
                      {mappings.map((m) => (
                        <tr key={m.id}>
                          <td className="mono small">{m.templateKey}</td>
                          <td className="mono small">{m.provider}</td>
                          <td>{m.providerTemplateName}</td>
                          <td>{m.language}</td>
                          <td>{m.status}</td>
                          <td>
                            <button className="btn btn-danger" onClick={() => deleteMapping(m.id)}>
                              Delete
                            </button>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
              <form onSubmit={saveMapping} className="stack" style={{ maxWidth: 620 }}>
                <div className="page-actions" style={{ flexWrap: 'wrap' }}>
                  <label className="field">
                    <span className="field-label">Template key</span>
                    <select
                      value={mappingForm.templateKey}
                      onChange={(e) => setMappingForm({ ...mappingForm, templateKey: e.target.value })}
                    >
                      <option value="">— choose —</option>
                      {templates.map((t) => (
                        <option key={t.templateKey} value={t.templateKey}>{t.templateKey}</option>
                      ))}
                    </select>
                  </label>
                  <label className="field">
                    <span className="field-label">Provider</span>
                    <select
                      value={mappingForm.provider}
                      onChange={(e) => setMappingForm({ ...mappingForm, provider: e.target.value })}
                    >
                      <option value="meta">meta</option>
                      <option value="baileys">baileys</option>
                      <option value="mock">mock</option>
                    </select>
                  </label>
                </div>
                <div className="page-actions" style={{ flexWrap: 'wrap' }}>
                  <label className="field">
                    <span className="field-label">Provider template name</span>
                    <input
                      value={mappingForm.providerTemplateName}
                      onChange={(e) =>
                        setMappingForm({ ...mappingForm, providerTemplateName: e.target.value })
                      }
                    />
                  </label>
                  <label className="field">
                    <span className="field-label">Language</span>
                    <input
                      value={mappingForm.language}
                      onChange={(e) => setMappingForm({ ...mappingForm, language: e.target.value })}
                    />
                  </label>
                </div>
                <label className="field">
                  <span className="field-label">Component variables (JSON array)</span>
                  <input
                    value={mappingForm.componentsText}
                    placeholder='[{"variable":"name"},{"variable":"tournament"}]'
                    onChange={(e) => setMappingForm({ ...mappingForm, componentsText: e.target.value })}
                  />
                </label>
                <div className="page-actions">
                  <button className="btn btn-primary" type="submit" disabled={Boolean(busy)}>
                    Save mapping
                  </button>
                </div>
              </form>
            </div>
          </section>
        </>
      )}

      {section === 'queue' && (
        <section className="panel">
          <div className="panel-head">
            <div>
              <h2 className="panel-title">Delivery queue</h2>
              <p className="panel-sub">
                Recipients are masked. OTP jobs are never retried — request a fresh code instead.
              </p>
            </div>
            <div className="panel-actions">
              <select value={jobStatus} onChange={(e) => setJobStatus(e.target.value)}>
                <option value="">All statuses</option>
                {['queued', 'claimed', 'accepted', 'delivered', 'read', 'failed', 'unknown', 'cancelled', 'dead_letter'].map(
                  (s) => (
                    <option key={s} value={s}>{s}</option>
                  ),
                )}
              </select>
              <button className="btn" onClick={loadAll} disabled={busy === 'loading'}>
                <Icon name="refresh" /> Refresh
              </button>
            </div>
          </div>
          <div className="panel-body">
            {jobs.length === 0 ? (
              <div className="empty">
                <span className="empty-icon"><Icon name="whatsapp" size={16} /></span>
                <strong>No messages</strong>
                <p>OTP and notification jobs appear here as soon as they are queued.</p>
              </div>
            ) : (
              <div className="table-wrap">
                <table className="table">
                  <thead>
                    <tr>
                      <th>Created</th>
                      <th>Category</th>
                      <th>Template</th>
                      <th>Recipient</th>
                      <th>Status</th>
                      <th>Attempts</th>
                      <th>Error</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {jobs.map((job) => (
                      <tr key={job.id}>
                        <td className="muted small tabular">{fmtDate(job.createdAt)}</td>
                        <td className="mono small">{job.category}</td>
                        <td className="mono small">{job.templateKey || '—'}</td>
                        <td className="mono small">{job.recipientMasked}</td>
                        <td>
                          <span className={`badge ${statusTone(job.status)}`}>{job.status}</span>
                        </td>
                        <td className="tabular">{job.attempts}/{job.maxAttempts}</td>
                        <td className="muted small clamp" style={{ maxWidth: 220 }}>{job.error || '—'}</td>
                        <td>
                          {job.category !== 'AUTH_OTP' &&
                            ['failed', 'dead_letter', 'unknown'].includes(job.status) && (
                              <button className="btn" onClick={() => retryJob(job)} disabled={Boolean(busy)}>
                                Retry
                              </button>
                            )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </section>
      )}

      {section === 'audit' && (
        <section className="panel">
          <div className="panel-head">
            <div>
              <h2 className="panel-title">Audit log</h2>
              <p className="panel-sub">Admin and provider actions recorded with actor, action and time.</p>
            </div>
          </div>
          <div className="panel-body">
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Time</th>
                    <th>Actor</th>
                    <th>Action</th>
                    <th>Entity</th>
                    <th>Detail</th>
                  </tr>
                </thead>
                <tbody>
                  {audit.map((row) => (
                    <tr key={row.id}>
                      <td className="muted small tabular">{fmtDate(row.createdAt)}</td>
                      <td className="mono small">{row.actorUserId || 'system'}</td>
                      <td className="mono small">{row.action}</td>
                      <td className="muted small">
                        {row.entityType}:{row.entityId}
                      </td>
                      <td className="muted small mono clamp" style={{ maxWidth: 320 }}>
                        {JSON.stringify(row.detail || {})}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        </section>
      )}

    </div>
  );
}
