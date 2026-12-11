import { useCallback, useEffect, useMemo, useState } from 'react';
import { api, fmtDate } from './api.js';
import { Icon } from './icons.jsx';

const STATUS_LABELS = {
  offline: 'Offline',
  starting: 'Starting…',
  awaiting_scan: 'Waiting for QR scan',
  connecting: 'Connecting…',
  connected: 'Connected',
  disconnected: 'Disconnected',
  logged_out: 'Logged out',
  error: 'Error',
  disabled: 'Disabled',
};

function statusTone(status) {
  if (status === 'connected') return 'completed';
  if (status === 'awaiting_scan' || status === 'starting' || status === 'connecting') {
    return 'setup';
  }
  if (status === 'error' || status === 'logged_out') return 'hiddenp';
  return 'setup';
}

export default function WhatsApp({ base, notify }) {
  const [status, setStatus] = useState(null);
  const [templates, setTemplates] = useState([]);
  const [messages, setMessages] = useState([]);
  const [drafts, setDrafts] = useState({});
  const [busy, setBusy] = useState('');
  const [testPhone, setTestPhone] = useState('');
  const [testText, setTestText] = useState(
    'ActiScore test message — officials notifications are working.',
  );

  const loadStatus = useCallback(async () => {
    try {
      const next = await api(base, '/admin/whatsapp/status');
      setStatus(next);
    } catch {
      // The status poll is best-effort; the action buttons surface real errors.
    }
  }, [base]);

  const loadTemplates = useCallback(async () => {
    try {
      const rows = await api(base, '/admin/whatsapp/templates');
      setTemplates(rows || []);
      setDrafts(
        Object.fromEntries(
          (rows || []).map((row) => [
            row.template_key,
            {
              name: row.name,
              body: row.body,
              enabled: Boolean(row.enabled),
            },
          ]),
        ),
      );
    } catch (err) {
      notify(err.message);
    }
  }, [base, notify]);

  const loadMessages = useCallback(async () => {
    try {
      const rows = await api(base, '/admin/whatsapp/messages?limit=60');
      setMessages(rows || []);
    } catch (err) {
      notify(err.message);
    }
  }, [base, notify]);

  useEffect(() => {
    loadStatus();
    loadTemplates();
    loadMessages();
  }, [loadStatus, loadTemplates, loadMessages]);

  useEffect(() => {
    const timer = setInterval(loadStatus, 2000);
    return () => clearInterval(timer);
  }, [loadStatus]);

  const connected = status?.state === 'connected';

  const action = async (label, path, body) => {
    setBusy(label);
    try {
      await api(base, path, {
        method: 'POST',
        body: body ? JSON.stringify(body) : undefined,
      });
      await loadStatus();
      await loadMessages();
      notify(`${label} done`);
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy('');
    }
  };

  const saveTemplate = async (key) => {
    const draft = drafts[key];
    if (!draft) return;
    setBusy(`template:${key}`);
    try {
      await api(base, `/admin/whatsapp/templates/${encodeURIComponent(key)}`, {
        method: 'PUT',
        body: JSON.stringify(draft),
      });
      notify(`${draft.name || key} saved`);
      await loadTemplates();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy('');
    }
  };

  const updateDraft = (key, patch) => {
    setDrafts((current) => ({
      ...current,
      [key]: { ...current[key], ...patch },
    }));
  };

  const retryMessage = async (message) => {
    setBusy(`retry:${message.id}`);
    try {
      await api(base, `/admin/whatsapp/messages/${message.id}/retry`, {
        method: 'POST',
      });
      notify('Message queued again');
      await loadMessages();
      await loadStatus();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy('');
    }
  };

  const sendTest = async (event) => {
    event.preventDefault();
    if (!testPhone.trim() || !testText.trim()) return;
    setBusy('test');
    try {
      const result = await api(base, '/admin/whatsapp/send-test', {
        method: 'POST',
        body: JSON.stringify({ phone: testPhone, text: testText }),
      });
      notify(`Test message sent to ${result.phone || testPhone}`);
      await loadMessages();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy('');
    }
  };

  const orderedTemplates = useMemo(
    () =>
      [...templates].sort((a, b) => {
        const order = ['officials_assignment', 'match_reminder', 'match_result', 'custom'];
        return order.indexOf(a.template_key) - order.indexOf(b.template_key);
      }),
    [templates],
  );

  return (
    <div className="stack">
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">WhatsApp connection</h2>
            <p className="panel-sub">
              Link one dedicated WhatsApp number. Officials receive match details after they are selected during match creation.
            </p>
          </div>
          <div className="panel-actions">
            <span className={`badge ${statusTone(status?.state)}`}>
              {STATUS_LABELS[status?.state] || 'Loading…'}
            </span>
            {status?.phone && <span className="count-chip">{status.phone}</span>}
          </div>
        </div>

        <div className="panel-body">
          {status?.state === 'disabled' ? (
            <div className="empty" style={{ padding: 24 }}>
              <span className="empty-icon"><Icon name="alert" size={16} /></span>
              <strong>WhatsApp is disabled</strong>
              <p>Set WHATSAPP_ENABLED=1 on the backend and restart it.</p>
            </div>
          ) : (
            <>
              {status?.qrDataUrl && (
                <div className="whatsapp-qr">
                  <img src={status.qrDataUrl} alt="WhatsApp QR code" />
                  <div>
                    <strong>Scan with WhatsApp</strong>
                    <p className="muted small">
                      Open WhatsApp → Linked devices → Link a device, then scan this QR.
                      The code refreshes automatically.
                    </p>
                  </div>
                </div>
              )}

              {connected && (
                <div className="signal-row" style={{ marginBottom: 14 }}>
                  <span className="signal-dot" />
                  <span className="signal-label">Linked number</span>
                  <span className="signal-value mono">{status.phone || 'Connected'}</span>
                </div>
              )}

              {status?.error && <p className="error">{status.error}</p>}

              <div className="page-actions">
                <button
                  className="btn btn-primary"
                  disabled={Boolean(busy) || connected}
                  onClick={() => action('Connect', '/admin/whatsapp/connect', {})}
                >
                  <Icon name="whatsapp" />
                  {busy === 'Connect' ? 'Starting…' : 'Connect / show QR'}
                </button>
                <button
                  className="btn"
                  disabled={Boolean(busy) || !connected}
                  onClick={() => action('Restart', '/admin/whatsapp/restart')}
                >
                  <Icon name="refresh" />
                  Restart
                </button>
                <button
                  className="btn btn-danger"
                  disabled={Boolean(busy) || status?.state === 'offline'}
                  onClick={() => action('Logout', '/admin/whatsapp/logout')}
                >
                  <Icon name="logout" />
                  Unlink WhatsApp
                </button>
                <button
                  className="btn"
                  disabled={Boolean(busy)}
                  onClick={async () => {
                    await loadStatus();
                    await loadMessages();
                  }}
                >
                  <Icon name="refresh" />
                  Refresh
                </button>
              </div>

              <p className="hint muted small" style={{ marginTop: 12 }}>
                One WhatsApp number only. Baileys uses WhatsApp Web automation, so use a dedicated number and only message people who have opted in.
              </p>
            </>
          )}
        </div>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Message options</h2>
            <p className="panel-sub">
              These are the options used when an official is assigned. Placeholders are replaced with the match details.
            </p>
          </div>
          <div className="panel-actions">
            <span className="count-chip">{templates.length} templates</span>
          </div>
        </div>
        <div className="panel-body stack">
          <p className="muted small">
            Placeholders: <code>{'{{officialName}}'}</code> <code>{'{{role}}'}</code>{' '}
            <code>{'{{matchId}}'}</code> <code>{'{{teamA}}'}</code>{' '}
            <code>{'{{teamB}}'}</code> <code>{'{{tournament}}'}</code>{' '}
            <code>{'{{venue}}'}</code> <code>{'{{date}}'}</code>{' '}
            <code>{'{{assigner}}'}</code> <code>{'{{resultText}}'}</code>{' '}
            <code>{'{{customMessage}}'}</code>
          </p>
          {orderedTemplates.map((template) => {
            const draft = drafts[template.template_key] || {
              name: template.name,
              body: template.body,
              enabled: Boolean(template.enabled),
            };
            return (
              <div className="whatsapp-template" key={template.template_key}>
                <div className="whatsapp-template-head">
                  <code>{template.template_key}</code>
                  <label className="whatsapp-enabled">
                    <input
                      type="checkbox"
                      checked={Boolean(draft.enabled)}
                      onChange={(event) =>
                        updateDraft(template.template_key, {
                          enabled: event.target.checked,
                        })
                      }
                    />
                    Enabled
                  </label>
                </div>
                <label className="field">
                  <span className="field-label">Name</span>
                  <input
                    value={draft.name || ''}
                    onChange={(event) =>
                      updateDraft(template.template_key, {
                        name: event.target.value,
                      })
                    }
                  />
                </label>
                <label className="field">
                  <span className="field-label">Message</span>
                  <textarea
                    rows={5}
                    value={draft.body || ''}
                    onChange={(event) =>
                      updateDraft(template.template_key, {
                        body: event.target.value,
                      })
                    }
                  />
                </label>
                <div className="page-actions">
                  <button
                    className="btn btn-sm"
                    disabled={busy === `template:${template.template_key}`}
                    onClick={() => saveTemplate(template.template_key)}
                  >
                    <Icon name="check" />
                    {busy === `template:${template.template_key}` ? 'Saving…' : 'Save'}
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Test message</h2>
            <p className="panel-sub">Send one WhatsApp message to check the connection.</p>
          </div>
          <div className="panel-actions">
            <span className={`badge ${connected ? 'completed' : 'hiddenp'}`}>
              {connected ? 'ready' : 'connect first'}
            </span>
          </div>
        </div>
        <form className="panel-body" onSubmit={sendTest}>
          <div className="officials-form-grid">
            <label className="field">
              <span className="field-label">Number</span>
              <input
                value={testPhone}
                onChange={(event) => setTestPhone(event.target.value)}
                placeholder="919876543210"
                inputMode="tel"
              />
            </label>
            <label className="field" style={{ gridColumn: 'span 2' }}>
              <span className="field-label">Message</span>
              <input
                value={testText}
                onChange={(event) => setTestText(event.target.value)}
              />
            </label>
          </div>
          <div className="page-actions" style={{ marginTop: 14 }}>
            <button className="btn btn-primary" disabled={!connected || Boolean(busy)}>
              <Icon name="whatsapp" />
              {busy === 'test' ? 'Sending…' : 'Send test message'}
            </button>
          </div>
        </form>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Message log</h2>
            <p className="panel-sub">Latest official messages and their delivery status.</p>
          </div>
          <div className="panel-actions">
            <button className="btn btn-sm" onClick={loadMessages}>
              <Icon name="refresh" />
              Refresh
            </button>
          </div>
        </div>
        {messages.length === 0 ? (
          <div className="empty">
            <span className="empty-icon"><Icon name="whatsapp" size={16} /></span>
            <strong>No messages yet</strong>
            <p>Messages appear here after an official is assigned to a match.</p>
          </div>
        ) : (
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>Number</th>
                  <th>Match</th>
                  <th>Template</th>
                  <th>Status</th>
                  <th>Error</th>
                  <th>Created</th>
                  <th className="right">Actions</th>
                </tr>
              </thead>
              <tbody>
                {messages.map((message) => (
                  <tr key={message.id}>
                    <td className="tabular">{message.phone}</td>
                    <td className="mono small">{message.match_id || '—'}</td>
                    <td><span className="badge setup">{message.template_key || 'custom'}</span></td>
                    <td>
                      <span
                        className={`badge ${
                          message.status === 'sent'
                            ? 'completed'
                            : message.status === 'failed'
                              ? 'hiddenp'
                              : 'setup'
                        }`}
                      >
                        {message.status}
                      </span>
                    </td>
                    <td className="muted small" style={{ maxWidth: 180 }}>{message.error || '—'}</td>
                    <td className="muted small tabular">{fmtDate(message.created_at)}</td>
                    <td>
                      {message.status !== 'sent' && (
                        <button
                          className="btn btn-sm"
                          disabled={busy === `retry:${message.id}`}
                          onClick={() => retryMessage(message)}
                        >
                          <Icon name="refresh" />
                          {busy === `retry:${message.id}` ? 'Queued…' : 'Retry'}
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
}
