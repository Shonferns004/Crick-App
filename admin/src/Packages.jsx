import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { api, fmtDate } from './api.js';

const kindOf = (path) => {
  const ext = path.split('.').pop()?.toLowerCase();
  return { html: 'HTML', css: 'CSS', js: 'JS', json: 'JSON', svg: 'SVG', png: 'IMG', jpg: 'IMG', jpeg: 'IMG', webp: 'IMG', woff2: 'FONT', woff: 'FONT' }[ext] || 'TXT';
};

const starterManifest = (name) => ({
  name,
  version: '1.0.0',
  canvas: { width: 1920, height: 1080 },
  graphics: [{ key: 'scoreboard', name: 'Scoreboard', file: 'scoreboard/index.html', width: 1920, height: 1080 }],
});

function FilesPanel({ files, selected, onSelect, onAdd, onDelete }) {
  return (
    <div className="pkg-files">
      <div className="pkg-files-head">
        <strong>Files</strong>
        <button onClick={onAdd}>+ File</button>
      </div>
      {files.map((file) => (
        <div key={file.path} className={`pkg-file ${selected === file.path ? 'active' : ''}`} onClick={() => onSelect(file.path)}>
          <span className="pkg-file-type">{kindOf(file.path)}</span>
          <span>{file.path}</span>
          <button onClick={(e) => { e.stopPropagation(); onDelete(file.path); }}>×</button>
        </div>
      ))}
      {!files.length && <p className="muted small">No files yet.</p>}
    </div>
  );
}

function PackageEditor({ base, pkg, onBack, notify }) {
  const [name, setName] = useState(pkg.name);
  const [slug, setSlug] = useState(pkg.slug);
  const [version, setVersion] = useState(pkg.version);
  const [status, setStatus] = useState(pkg.status);
  const [manifest, setManifest] = useState(JSON.stringify(pkg.manifest || {}, null, 2));
  const [files, setFiles] = useState(pkg.files || []);
  const [assets, setAssets] = useState(pkg.assets || []);
  const [selected, setSelected] = useState(pkg.files?.[0]?.path || '');
  const [content, setContent] = useState(pkg.files?.[0]?.content || '');
  const [matches, setMatches] = useState([]);
  const [matchId, setMatchId] = useState('');
  const [previewKey, setPreviewKey] = useState('');
  const [previewTick, setPreviewTick] = useState(0);
  const [previewScale, setPreviewScale] = useState(0.22);
  const [largePreview, setLargePreview] = useState(false);
  const [saving, setSaving] = useState(false);
  const dirty = useRef(false);
  const previewRef = useRef(null);

  useEffect(() => {
    const el = previewRef.current;
    if (!el) return;
    const measure = () => setPreviewScale(Math.max(0.05, el.clientWidth / 1920));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  const graphics = useMemo(() => {
    try {
      const parsed = JSON.parse(manifest);
      return Array.isArray(parsed.graphics) ? parsed.graphics : [];
    } catch {
      return [];
    }
  }, [manifest]);

  useEffect(() => {
    let cancelled = false;
    const loadMatches = async () => {
      try {
        const rows = await api(base, '/matches');
        if (cancelled) return;
        setMatches(rows || []);
        const live = rows?.find((m) => m.status === 'live') || rows?.[0];
        if (live) setMatchId((prev) => prev || live.matchId || live.id);
      } catch {
        // retry below
      }
    };
    loadMatches();
    const timer = setInterval(loadMatches, 4000);
    return () => { cancelled = true; clearInterval(timer); };
  }, [base]);

  useEffect(() => {
    if (!previewKey && graphics.length) setPreviewKey(graphics[0].key);
  }, [graphics, previewKey]);

  const selectFile = (path) => {
    const file = files.find((f) => f.path === path);
    setSelected(path);
    setContent(file?.content || '');
    dirty.current = false;
  };

  const saveFile = async () => {
    if (!selected) return;
    setSaving(true);
    try {
      const kind = kindOf(selected).toLowerCase();
      await api(base, `/admin/packages/${pkg.id}/files`, {
        method: 'POST',
        body: JSON.stringify({ path: selected, kind, content }),
      });
      dirty.current = false;
      notify('File saved');
      setFiles((prev) => prev.map((f) => (f.path === selected ? { ...f, content } : f)));
    } catch (err) {
      notify(err.message);
    } finally {
      setSaving(false);
    }
  };

  const addFile = async () => {
    const path = window.prompt('File path (e.g. scoreboard/extra.css)');
    if (!path) return;
    try {
      const fresh = await api(base, `/admin/packages/${pkg.id}/files`, {
        method: 'POST',
        body: JSON.stringify({ path, kind: kindOf(path).toLowerCase(), content: '' }),
      });
      setFiles(fresh.files || []);
      selectFile(path);
    } catch (err) {
      notify(err.message);
    }
  };

  const deleteFile = async (path) => {
    if (!window.confirm(`Delete ${path}?`)) return;
    try {
      await api(base, `/admin/packages/${pkg.id}/files?path=${encodeURIComponent(path)}`, { method: 'DELETE' });
      const next = files.filter((f) => f.path !== path);
      setFiles(next);
      if (selected === path) {
        setSelected(next[0]?.path || '');
        setContent(next[0]?.content || '');
      }
    } catch (err) {
      notify(err.message);
    }
  };

  const saveMeta = async (overrideStatus) => {
    let parsed;
    try {
      parsed = JSON.parse(manifest);
    } catch (err) {
      notify('Manifest is not valid JSON');
      return;
    }
    setSaving(true);
    try {
      const nextStatus = overrideStatus || status;
      const fresh = await api(base, `/admin/packages/${pkg.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ name, slug, version, status: nextStatus, manifest: parsed }),
      });
      setStatus(fresh.status);
      setSlug(fresh.slug);
      notify(overrideStatus ? `Package ${overrideStatus}` : 'Package saved');
    } catch (err) {
      notify(err.message);
    } finally {
      setSaving(false);
    }
  };

  const publish = async () => {
    await saveMeta('published');
  };

  const exportPkg = async () => {
    try {
      const data = await api(base, `/admin/packages/${pkg.id}/export`);
      const blob = new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `${slug}.crikapp-package.json`;
      a.click();
      URL.revokeObjectURL(url);
    } catch (err) {
      notify(err.message);
    }
  };

  const uploadAsset = (event) => {
    const file = event.target.files?.[0];
    if (!file) return;
    if (file.size > 2_000_000) { notify('Asset must be under 2 MB'); return; }
    const reader = new FileReader();
    reader.onload = async () => {
      try {
        await api(base, `/admin/packages/${pkg.id}/assets`, {
          method: 'POST',
          body: JSON.stringify({ path: `assets/${file.name}`, name: file.name, mime: file.type, size: file.size, dataUrl: String(reader.result) }),
        });
        const fresh = await api(base, `/admin/packages/${pkg.id}`);
        setAssets(fresh.assets || []);
        notify('Asset uploaded');
      } catch (err) {
        notify(err.message);
      }
    };
    reader.readAsDataURL(file);
  };

  const deleteAsset = async (asset) => {
    try {
      await api(base, `/admin/packages/${pkg.id}/assets/${asset.id}`, { method: 'DELETE' });
      setAssets((prev) => prev.filter((a) => a.id !== asset.id));
    } catch (err) {
      notify(err.message);
    }
  };

  const previewUrl = previewKey
    ? `${base}/output/package/${encodeURIComponent(slug)}/${encodeURIComponent(previewKey)}${
        matchId
          ? `?match=${encodeURIComponent(matchId)}&v=${previewTick}`
          : `?v=${previewTick}`
      }`
    : '';

  return (
    <div className="pkg-editor">
      <div className="pkg-topbar">
        <button onClick={onBack}>← Packages</button>
        <input className="pkg-name" value={name} onChange={(e) => setName(e.target.value)} />
        <input className="pkg-slug" value={slug} onChange={(e) => setSlug(e.target.value)} />
        <input className="pkg-version" value={version} onChange={(e) => setVersion(e.target.value)} />
        <span className={`badge ${status}`}>{status}</span>
        <div style={{ marginLeft: 'auto', display: 'flex', gap: 6 }}>
          <button onClick={exportPkg}>Export</button>
          <button onClick={saveMeta} disabled={saving}>{saving ? 'Saving…' : 'Save package'}</button>
          <button className="primary" onClick={publish} disabled={saving}>Publish</button>
        </div>
      </div>

      <div className="pkg-body">
        <aside className="pkg-left">
          <FilesPanel files={files} selected={selected} onSelect={selectFile} onAdd={addFile} onDelete={deleteFile} />
          <div className="pkg-assets">
            <div className="pkg-files-head"><strong>Assets</strong><label className="pkg-upload">+<input type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" onChange={uploadAsset} /></label></div>
            {assets.map((asset) => (
              <div className="pkg-asset" key={asset.id}>
                {asset.mime?.startsWith('image/') ? <img src={asset.data_url} alt="" /> : <span>SVG</span>}
                <span>{asset.path}</span>
                <button onClick={() => deleteAsset(asset)}>×</button>
              </div>
            ))}
          </div>
        </aside>

        <main className="pkg-main">
          <div className="pkg-code-head">
            <strong>{selected || 'Select a file'}</strong>
            <span className="muted small">{selected ? kindOf(selected) : ''}</span>
            <button onClick={saveFile} disabled={!selected || saving}>Save file</button>
          </div>
          <textarea
            className="pkg-code"
            value={content}
            onChange={(e) => { setContent(e.target.value); dirty.current = true; }}
            spellCheck={false}
            disabled={!selected}
          />
          <div className="pkg-code-foot">
            <span className="muted small">Edit HTML, CSS and JS directly. The preview reloads from the package files.</span>
            <button onClick={() => setPreviewTick((t) => t + 1)}>Reload preview</button>
          </div>
        </main>

        <aside className="pkg-right">
          <div className="pkg-preview-head">
            <strong>Live package preview</strong>
            <select value={previewKey} onChange={(e) => setPreviewKey(e.target.value)}>
              {graphics.map((g) => <option key={g.key} value={g.key}>{g.name || g.key}</option>)}
            </select>
            <button onClick={() => setLargePreview(true)} disabled={!previewUrl}>Open</button>
          </div>
          <select value={matchId} onChange={(e) => setMatchId(e.target.value)}>
            {matches.map((m) => <option key={m.matchId || m.id} value={m.matchId || m.id}>{m.teamA?.shortName} v {m.teamB?.shortName} · {m.status}</option>)}
          </select>
          <div className="pkg-preview" ref={previewRef}>
            {previewUrl ? (
              <iframe
                key={previewUrl}
                title="Package preview"
                src={previewUrl}
                style={{
                  width: 1920,
                  height: 1080,
                  border: 0,
                  transform: `scale(${previewScale})`,
                  transformOrigin: 'top left',
                }}
              />
            ) : (
              <p className="muted small">Add a graphic to the manifest and select a match.</p>
            )}
          </div>
          <div className="pkg-manifest">
            <strong>Manifest</strong>
            <textarea value={manifest} onChange={(e) => setManifest(e.target.value)} spellCheck={false} />
          </div>
        </aside>
      </div>

      {largePreview && previewUrl && (
        <div className="v-modal" onClick={() => setLargePreview(false)}>
          <div className="v-preview" onClick={(e) => e.stopPropagation()}>
            <div className="v-preview-head">
              <strong>{graphics.find((g) => g.key === previewKey)?.name || previewKey}</strong>
              <button onClick={() => setLargePreview(false)}>Close</button>
            </div>
            <div style={{ width: 960, height: 540, overflow: 'hidden', background: '#060807', borderRadius: 10 }}>
              <iframe
                title="Large package preview"
                src={previewUrl}
                style={{ width: 1920, height: 1080, border: 0, transform: 'scale(0.5)', transformOrigin: 'top left' }}
              />
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

export default function Packages({ base, notify }) {
  const [packages, setPackages] = useState([]);
  const [themes, setThemes] = useState([]);
  const [editing, setEditing] = useState(null);
  const [name, setName] = useState('');
  const [themeId, setThemeId] = useState('');
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    setBusy(true);
    try {
      const rows = await api(base, '/admin/packages');
      setPackages(rows || []);
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }, [base, notify]);

  useEffect(() => { load(); }, [load]);
  useEffect(() => {
    api(base, '/admin/themes').then((rows) => { setThemes(rows || []); if (rows?.[0]) setThemeId(rows[0].id); }).catch(() => {});
  }, [base]);

  const open = async (pkg) => {
    try {
      const full = await api(base, `/admin/packages/${pkg.id}`);
      setEditing(full);
    } catch (err) {
      notify(err.message);
    }
  };

  const create = async () => {
    if (!name.trim()) return;
    setBusy(true);
    try {
      const pkg = await api(base, '/admin/packages', { method: 'POST', body: JSON.stringify({ name: name.trim() }) });
      setName('');
      setEditing(pkg);
      notify('Package created');
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const importPackage = (event) => {
    const file = event.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = async () => {
      try {
        const data = JSON.parse(String(reader.result));
        const pkg = await api(base, '/admin/packages/import', { method: 'POST', body: JSON.stringify(data) });
        setEditing(pkg);
        notify('Package imported');
      } catch (err) {
        notify(err.message);
      }
    };
    reader.readAsText(file);
  };

  const fromTheme = async () => {
    if (!themeId) return;
    setBusy(true);
    try {
      const pkg = await api(base, '/admin/packages/from-theme', { method: 'POST', body: JSON.stringify({ themeId }) });
      setEditing(pkg);
      notify('Package generated from theme');
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const duplicate = async (pkg) => {
    try {
      const copy = await api(base, `/admin/packages/${pkg.id}/duplicate`, { method: 'POST' });
      setEditing(copy);
      notify('Package duplicated');
    } catch (err) {
      notify(err.message);
    }
  };

  const remove = async (pkg) => {
    if (!window.confirm(`Delete ${pkg.name}?`)) return;
    try {
      await api(base, `/admin/packages/${pkg.id}`, { method: 'DELETE' });
      load();
    } catch (err) {
      notify(err.message);
    }
  };

  if (editing) {
    return <PackageEditor base={base} pkg={editing} notify={notify} onBack={() => { setEditing(null); load(); }} />;
  }

  return (
    <div className="card">
      <div className="pkg-dash-head">
        <div>
          <h3>Graphics Packages</h3>
          <p className="muted small">Portable HTML/CSS/JS packages. Edit code directly, preview live data, and run in OBS / browser.</p>
        </div>
        <div className="pkg-create">
          <input placeholder="Package name" value={name} onChange={(e) => setName(e.target.value)} />
          <button className="primary" onClick={create} disabled={busy}>Create package</button>
          <label className="button">
            Import JSON
            <input type="file" accept="application/json,.json" onChange={importPackage} />
          </label>
        </div>
      </div>

      <div className="pkg-from-theme">
        <span className="muted small">Generate a package from an existing HTML theme:</span>
        <select value={themeId} onChange={(e) => setThemeId(e.target.value)}>
          {themes.map((t) => <option key={t.id} value={t.id}>{t.name}</option>)}
        </select>
        <button onClick={fromTheme} disabled={busy || !themeId}>Create from theme</button>
      </div>

      <div className="pkg-grid">
        {packages.map((pkg) => (
          <div className="pkg-card" key={pkg.id}>
            <div className="pkg-card-head">
              <strong>{pkg.name}</strong>
              <span className={`badge ${pkg.status}`}>{pkg.status}</span>
            </div>
            <div className="muted small">{pkg.description || 'HTML/CSS/JS broadcast package'}</div>
            <div className="pkg-meta">
              <span>{pkg.slug}</span>
              <span>v{pkg.version}</span>
              <span>{pkg.fileCount} files</span>
              <span>{pkg.manifest?.graphics?.length ?? 0} graphics</span>
            </div>
            <div className="pkg-actions">
              <button className="primary" onClick={() => open(pkg)}>Open editor</button>
              <button onClick={() => duplicate(pkg)}>Duplicate</button>
              <button className="danger" onClick={() => remove(pkg)}>Delete</button>
            </div>
          </div>
        ))}
      </div>
      {!busy && packages.length === 0 && <p className="muted">No packages yet. Create one above.</p>}
    </div>
  );
}
