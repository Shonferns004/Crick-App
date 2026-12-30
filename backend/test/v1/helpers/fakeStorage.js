import { createServer } from 'node:http';

/** A small stand-in for Supabase Storage: signed uploads, reads, deletes and the bucket's own limits. */
export async function startFakeStorage({ delayMs = 0, serviceKey = 'service-key' } = {}) {
  const files = new Map();
  const state = { files, bucket: null, down: false, uploads: 0, requests: [] };
  const server = createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = Buffer.concat(chunks);
    if (delayMs) await new Promise((resolve) => setTimeout(resolve, delayMs));
    const url = new URL(req.url, 'http://x');
    const path = decodeURIComponent(url.pathname).replace('/storage/v1', '');
    state.requests.push(`${req.method} ${path}`);
    const send = (status, value, headers = {}) => {
      const data = Buffer.isBuffer(value) ? value : Buffer.from(JSON.stringify(value));
      res.writeHead(status, { 'content-type': 'application/json', 'content-length': data.length, ...headers }).end(data);
    };
    if (state.down) return send(503, { message: 'down' });
    const signed = /^\/object\/upload\/sign\/tournament-media\/(.+)$/.exec(path);
    if (signed && req.method === 'PUT') {
      if (url.searchParams.get('token') !== `t-${signed[1]}`) return send(400, { message: 'invalid token' });
      if (body.length > state.bucket.file_size_limit) return send(413, { message: 'too large' });
      if (!state.bucket.allowed_mime_types.includes(req.headers['content-type'])) return send(415, { message: 'mime type not supported' });
      files.set(signed[1], { body, type: req.headers['content-type'] });
      state.uploads += 1;
      return send(200, { Key: signed[1] });
    }
    const open = /^\/object\/public\/tournament-media\/(.+)$/.exec(path);
    if (!open && req.headers.authorization !== `Bearer ${serviceKey}`) return send(403, { message: 'not allowed' });
    if (signed && req.method === 'POST') return send(200, { url: `/object/upload/sign/tournament-media/${signed[1]}?token=t-${signed[1]}` });
    if (path.startsWith('/bucket')) {
      if (req.method === 'GET') return state.bucket ? send(200, state.bucket) : send(404, { message: 'Bucket not found' });
      state.bucket = { ...state.bucket, ...JSON.parse(body) };
      return send(200, { name: 'tournament-media', message: 'ok' });
    }
    if (path === '/object/tournament-media' && req.method === 'DELETE') {
      for (const name of JSON.parse(body).prefixes) files.delete(name);
      return send(200, []);
    }
    const file = files.get(open?.[1] ?? path.replace('/object/tournament-media/', ''));
    if (!file) return send(400, { message: 'Object not found' });
    const range = /^bytes=(\d+)-(\d+)$/.exec(req.headers.range || '');
    if (!range) return send(200, file.body, { 'content-type': file.type });
    const part = file.body.subarray(Number(range[1]), Number(range[2]) + 1);
    return send(206, part, { 'content-type': file.type, 'content-range': `bytes ${range[1]}-${Number(range[1]) + part.length - 1}/${file.body.length}` });
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  return {
    ...state,
    state,
    env: { SUPABASE_URL: `http://127.0.0.1:${server.address().port}`, SUPABASE_SERVICE_ROLE_KEY: serviceKey },
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}
