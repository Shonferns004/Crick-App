export default {
  async scheduled(_controller, env, ctx) {
    const base = String(env.BACKEND_URL || 'https://actiscore.onrender.com').replace(/\/+$/, '');
    const url = `${base}/api/ping?keepalive=${Date.now()}`;
    ctx.waitUntil(
      fetch(url, {
        headers: { 'cache-control': 'no-cache' },
        cf: { cacheTtl: 0, cacheEverything: false },
      })
        .then((response) => {
          console.log(`keepalive ${url} -> ${response.status}`);
        })
        .catch((error) => {
          console.error(`keepalive failed: ${error}`);
        }),
    );
  },

  async fetch() {
    return new Response('ActiScore keepalive worker. The cron trigger is the job.', {
      status: 200,
      headers: { 'content-type': 'text/plain; charset=utf-8' },
    });
  },
};
