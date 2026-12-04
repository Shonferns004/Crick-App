import { many, newId, now, one, pool, q } from './db.js';
import { COMPONENT_LIBRARY, THEME_PRESETS, componentConfig } from './theme_templates.js';
import { WORLD_CUP_THEME } from './world_cup_theme.js';

export const exposeTheme = (row) => ({
  id: row.id,
  name: row.name,
  description: row.description,
  category: row.category,
  thumbnailUrl: row.thumbnail_url,
  status: row.status,
  canvas: {
    width: row.canvas_width,
    height: row.canvas_height,
    background: row.background,
  },
  tokens: row.global_tokens || {},
  config: row.config || {},
  publishedVersionId: row.published_version_id,
  version: row.version,
  createdBy: row.created_by,
  createdAt: row.created_at,
  updatedAt: row.updated_at,
});

export const exposeComponent = (row) => ({
  id: row.id,
  key: row.component_key,
  name: row.name,
  type: row.type,
  config: row.config || {},
  sortOrder: row.sort_order,
  createdAt: row.created_at,
  updatedAt: row.updated_at,
});

export const themeRow = (id) => one('SELECT * FROM broadcast_themes WHERE id = $1', [id]);

export const componentsOf = (themeId) =>
  many('SELECT * FROM theme_components WHERE theme_id = $1 ORDER BY sort_order, created_at', [themeId]);

export async function themeBundle(id) {
  const theme = await themeRow(id);
  if (!theme) return null;
  return { ...exposeTheme(theme), components: (await componentsOf(id)).map(exposeComponent) };
}

export function snapshotOf(theme, components) {
  const exposed = exposeTheme(theme);
  return {
    theme: exposed,
    canvas: exposed.canvas,
    tokens: exposed.tokens,
    components: components.map(exposeComponent),
    publishedAt: now(),
  };
}

export async function publishTheme(themeId, createdBy) {
  const theme = await themeRow(themeId);
  if (!theme) throw Object.assign(new Error('theme not found'), { status: 404 });
  const components = await componentsOf(themeId);
  if (!components.length) throw Object.assign(new Error('theme has no components'), { status: 400 });

  const next = await one(
    'SELECT COALESCE(MAX(version), 0) + 1 AS v FROM theme_versions WHERE theme_id = $1',
    [themeId],
  );
  const version = Number(next.v);
  const id = newId('tv_');
  const snapshot = snapshotOf(theme, components);

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query(
      `INSERT INTO theme_versions (id, theme_id, version, snapshot, status, created_by, created_at)
       VALUES ($1,$2,$3,$4,'published',$5,$6)`,
      [id, themeId, version, JSON.stringify(snapshot), createdBy ?? null, now()],
    );
    await client.query(
      `UPDATE broadcast_themes
       SET status='published', published_version_id=$1, version=$2, updated_at=$3
       WHERE id=$4`,
      [id, version, now(), themeId],
    );
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
  return { id, version, snapshot };
}

export async function createTheme({ name, description = '', category = 'custom', tokens = {}, background = 'transparent', components = COMPONENT_LIBRARY }, createdBy = null) {
  const id = newId('th_');
  const createdAt = now();
  await q(
    `INSERT INTO broadcast_themes
       (id, name, description, category, thumbnail_url, status, canvas_width, canvas_height,
        background, global_tokens, config, version, created_by, created_at, updated_at)
     VALUES ($1,$2,$3,$4,'','draft',1920,1080,$5,$6,'{}',0,$7,$8,$8)`,
    [id, name, description, category, background, JSON.stringify(tokens), createdBy, createdAt],
  );
  let order = 0;
  for (const component of components) {
    const key = component.key || component.component_key;
    const type = component.type || 'custom';
    const config = component.config || componentConfig(component);
    await q(
      `INSERT INTO theme_components
         (id, theme_id, component_key, name, type, config, sort_order, created_at, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8)`,
      [
        newId('tc_'),
        id,
        key,
        component.name || key,
        type,
        JSON.stringify(config),
        order++,
        createdAt,
      ],
    );
  }
  return themeRow(id);
}

export async function duplicateTheme(themeId, createdBy) {
  const bundle = await themeBundle(themeId);
  if (!bundle) throw Object.assign(new Error('theme not found'), { status: 404 });
  const created = await createTheme(
    {
      name: `${bundle.name} copy`,
      description: bundle.description,
      category: bundle.category,
      tokens: bundle.tokens,
      background: bundle.canvas.background,
      components: bundle.components.map((c) => ({ ...c, config: c.config, key: c.key })),
    },
    createdBy,
  );
  return created;
}

export async function seedDefaultThemes() {
  if (!(await one('SELECT id FROM broadcast_themes LIMIT 1'))) {
    for (const preset of THEME_PRESETS) {
      const theme = await createTheme(
        {
          name: preset.name,
          description: preset.description,
          category: preset.category,
          tokens: preset.tokens,
          background: preset.background,
          components: COMPONENT_LIBRARY,
        },
        null,
      );
      await publishTheme(theme.id, null);
      console.log('theme   ', preset.name);
    }
  }

  const existingWorldCup = await one('SELECT id FROM broadcast_themes WHERE name = $1', [
    WORLD_CUP_THEME.name,
  ]);
  if (!existingWorldCup) {
    const theme = await createTheme(
      {
        name: WORLD_CUP_THEME.name,
        description: WORLD_CUP_THEME.description,
        category: WORLD_CUP_THEME.category,
        tokens: WORLD_CUP_THEME.tokens,
        background: WORLD_CUP_THEME.background,
        components: WORLD_CUP_THEME.components,
      },
      null,
    );
    await publishTheme(theme.id, null);
    console.log('theme   ', WORLD_CUP_THEME.name);
  }
}
