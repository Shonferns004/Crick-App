import { useEffect, useState } from 'react';
import { api } from './api.js';
import { Icon } from './icons.jsx';

const COUNTS = [
  ['people', 'people'], ['teams', 'teams'], ['tournaments', 'tournaments'], ['matches', 'matches'],
  ['places', 'grounds, clubs and academies'], ['posts', 'posts'],
];

/** Made-up people, teams and matches, to see every page of the app filled. They go again with one button. */
export default function DemoData({ base, notify, onChanged }) {
  const [state, setState] = useState(null);
  const [busy, setBusy] = useState('');

  useEffect(() => {
    let here = true;
    api(base, '/admin/demo-data').then((next) => here && setState(next)).catch(() => {});
    return () => { here = false; };
  }, [base]);

  const run = async (method, question, done) => {
    if (busy || !window.confirm(question)) return;
    setBusy(method);
    try {
      setState(await api(base, '/admin/demo-data', { method }));
      notify(done);
      onChanged();
    } catch (err) {
      notify(err?.message || 'Could not change the demo data');
    } finally {
      setBusy('');
    }
  };
  const add = () =>
    run(
      'POST',
      state.added
        ? 'Put the demo data back as it was on the first day? What was changed in it since then is lost.'
        : 'Add the demo data? Everybody who uses the app can see these people, teams and matches until you remove them.',
      'The demo data is in the app',
    );
  const remove = () =>
    run(
      'DELETE',
      'Remove all demo data? Matches that real teams played against a demo team are deleted too, and so is everything made while signed in as a demo person. This cannot be undone.',
      'The demo data is gone',
    );

  if (!state) return null;
  return (
    <section className="panel">
      <div className="panel-head">
        <div>
          <h2 className="panel-title">Demo data</h2>
          <p className="panel-sub">Made-up people, teams, tournaments and matches for testing. Every name of a team or tournament begins with “Demo”.</p>
        </div>
        <div className="panel-actions">
          <button className="btn" disabled={busy !== ''} onClick={add}>
            <Icon name={state.added ? 'refresh' : 'users'} /> {busy === 'POST' ? 'Adding…' : state.added ? 'Start again' : 'Add demo data'}
          </button>
          {state.added && (
            <button className="btn btn-danger" disabled={busy !== ''} onClick={remove}>
              {busy === 'DELETE' ? 'Removing…' : 'Remove demo data'}
            </button>
          )}
        </div>
      </div>
      <div className="panel-body">
        {state.added ? (
          <div className="page-actions" style={{ flexWrap: 'wrap' }}>
            {COUNTS.map(([key, label]) => <span className="count-chip" key={key}>{state[key]} {label}</span>)}
          </div>
        ) : (
          <p className="muted">There is no demo data in the app now.</p>
        )}
      </div>
    </section>
  );
}
