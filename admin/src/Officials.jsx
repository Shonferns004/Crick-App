import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';
import { Icon } from './icons.jsx';

const ROLES = [
  ['scorer', 'Scorer'],
  ['umpire', 'Umpire'],
  ['referee', 'Referee'],
  ['commentator', 'Commentator'],
  ['stream_operator', 'Stream operator'],
];

const roleLabel = (code) =>
  ROLES.find(([value]) => value === code)?.[1] || 'Official';

export default function Officials({ base, notify }) {
  const [rows, setRows] = useState([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [editingId, setEditingId] = useState('');
  const [name, setName] = useState('');
  const [phone, setPhone] = useState('');
  const [role, setRole] = useState('umpire');
  const [notes, setNotes] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const result = await api(base, '/admin/officials');
      setRows(result || []);
    } catch (err) {
      notify(err.message);
    } finally {
      setLoading(false);
    }
  }, [base, notify]);

  useEffect(() => {
    load();
  }, [load]);

  const reset = () => {
    setEditingId('');
    setName('');
    setPhone('');
    setRole('umpire');
    setNotes('');
  };

  const save = async (event) => {
    event.preventDefault();
    if (!name.trim() || !phone.trim()) {
      notify('Name and phone number are required');
      return;
    }
    setSaving(true);
    try {
      await api(
        base,
        editingId ? `/admin/officials/${editingId}` : '/admin/officials',
        {
          method: editingId ? 'PATCH' : 'POST',
          body: JSON.stringify({ name, phone, role, notes }),
        },
      );
      notify(editingId ? 'Official updated' : 'Official added');
      reset();
      load();
    } catch (err) {
      notify(err.message);
    } finally {
      setSaving(false);
    }
  };

  const edit = (official) => {
    setEditingId(official.id);
    setName(official.name);
    setPhone(official.phone);
    setRole(official.role);
    setNotes(official.notes || '');
  };

  const toggle = async (official) => {
    try {
      await api(base, `/admin/officials/${official.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ active: !official.active }),
      });
      load();
    } catch (err) {
      notify(err.message);
    }
  };

  const remove = async (official) => {
    if (!window.confirm(`Delete ${official.name}?`)) return;
    try {
      await api(base, `/admin/officials/${official.id}`, { method: 'DELETE' });
      notify('Official deleted');
      if (editingId === official.id) reset();
      load();
    } catch (err) {
      notify(err.message);
    }
  };

  return (
    <div className="stack">
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">{editingId ? 'Edit official' : 'Add an official'}</h2>
            <p className="panel-sub">
              Saved officials are available while creating a match in the app. Assigning one sends the WhatsApp match message.
            </p>
          </div>
        </div>
        <form className="panel-body officials-form" onSubmit={save}>
          <div className="officials-form-grid">
            <label className="field">
              <span className="field-label">Name</span>
              <input
                value={name}
                onChange={(event) => setName(event.target.value)}
                placeholder="Official name"
              />
            </label>
            <label className="field">
              <span className="field-label">WhatsApp number</span>
              <input
                value={phone}
                onChange={(event) => setPhone(event.target.value)}
                placeholder="919876543210"
                inputMode="tel"
              />
            </label>
            <label className="field">
              <span className="field-label">Role</span>
              <select value={role} onChange={(event) => setRole(event.target.value)}>
                {ROLES.map(([value, label]) => (
                  <option key={value} value={value}>{label}</option>
                ))}
              </select>
            </label>
          </div>
          <label className="field">
            <span className="field-label">Notes (optional)</span>
            <input
              value={notes}
              onChange={(event) => setNotes(event.target.value)}
              placeholder="Association, city or availability"
            />
          </label>
          <div className="page-actions" style={{ marginTop: 14 }}>
            <button className="btn btn-primary" disabled={saving}>
              <Icon name={editingId ? 'check' : 'plus'} />
              {saving ? 'Saving…' : editingId ? 'Save official' : 'Add official'}
            </button>
            {editingId && (
              <button type="button" className="btn" onClick={reset}>
                Cancel
              </button>
            )}
          </div>
        </form>
      </section>

      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Officials directory</h2>
            <p className="panel-sub">Active officials can be selected when creating a match.</p>
          </div>
          <div className="panel-actions">
            <span className="count-chip">{rows.filter((row) => row.active).length} active</span>
            <span className="count-chip">{rows.length} total</span>
          </div>
        </div>
        {loading ? (
          <div className="panel-body">
            <div className="skeleton" aria-label="Loading officials">
              <div className="skeleton-line h-28" />
              <div className="skeleton-line h-28" />
              <div className="skeleton-line w-70" />
            </div>
          </div>
        ) : rows.length === 0 ? (
          <div className="empty">
            <span className="empty-icon"><Icon name="officials" size={16} /></span>
            <strong>No officials yet</strong>
            <p>Add a scorer, umpire or referee above. They will appear in the match creation screen.</p>
          </div>
        ) : (
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>Official</th>
                  <th>Role</th>
                  <th>WhatsApp</th>
                  <th>Notes</th>
                  <th>Status</th>
                  <th className="right">Actions</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((official) => (
                  <tr key={official.id}>
                    <td><strong>{official.name}</strong></td>
                    <td><span className="badge setup">{roleLabel(official.role)}</span></td>
                    <td className="tabular">{official.phone}</td>
                    <td className="muted small">{official.notes || '—'}</td>
                    <td>
                      {official.active
                        ? <span className="badge completed">active</span>
                        : <span className="badge hiddenp">off</span>}
                    </td>
                    <td>
                      <div className="cell-actions">
                        <button className="btn btn-sm" onClick={() => edit(official)}>
                          <Icon name="edit" />
                          Edit
                        </button>
                        <button className="btn btn-sm" onClick={() => toggle(official)}>
                          <Icon name={official.active ? 'eyeOff' : 'eye'} />
                          {official.active ? 'Turn off' : 'Turn on'}
                        </button>
                        <button className="btn btn-sm btn-danger" onClick={() => remove(official)}>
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
    </div>
  );
}
