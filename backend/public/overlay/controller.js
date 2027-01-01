(function () {
  const params = new URLSearchParams(location.search);
  let slug = String(params.get('slug') || '').trim();
  let matchId = String(params.get('match') || '').trim();
  const requestedBase = String(params.get('base') || 'scoreboard').trim();

  // Short link: /<slug>/<matchId> (no query string needed).
  if (!slug || !matchId) {
    const parts = location.pathname.split('/').filter(Boolean);
    if (parts.length === 2 && parts[0] !== 'overlay' && parts[0] !== 'output') {
      slug = slug || decodeURIComponent(parts[0]);
      matchId = matchId || decodeURIComponent(parts[1]);
    }
  }
  const preview = params.get('preview') === '1';

  const rendererFrame = document.getElementById('rendererFrame');
  const tickerFrame = document.getElementById('tickerFrame');

  let rendererKey = 'scoreboard';
  let tickerKey = 'ticker';
  let hasTicker = false;
  let baseKey = requestedBase || 'scoreboard';
  let currentKey = '';
  let revertTimer = null;
  let swapTimer = null;
  let tickerManuallyHidden = false;
  const behaviorByKey = new Map();
  const durationByKey = new Map();
  // The output starts transparent; the first score of the match brings the
  // package in. Both the score and the package may be the first to arrive.
  let packageReady = false;
  let scoreSeen = false;
  let replayRequest = null;
  let hasReplayGraphics = false;

  function postReplayControl(data) {
    if (!rendererFrame.contentWindow) return;
    try {
      rendererFrame.contentWindow.postMessage(
        {
          type: 'crikapp:replay',
          phase: data.phase,
          graphic: data.graphic,
          requestId: data.requestId,
          token: data.rendererToken,
          speed: data.speed,
          camera: data.camera,
          clipDurationMs: data.clipDurationMs,
          error: data.error,
        },
        '*',
      );
    } catch (_) {
      /* iframe not ready yet */
    }
  }

  function showReplayPhase(data) {
    document.body.classList.remove('overlay-off');
    clearTimeout(revertTimer);
    clearTimeout(swapTimer);
    rendererFrame.classList.remove('inactive');
    rendererFrame.classList.remove('switching');
    if (!hasReplayGraphics) {
      // Older packages only have the legacy replay watermark. Keep the video
      // engine working and show the watermark instead of a blank graphic.
      if (data.phase === 'in') {
        showKey('replay', { transient: true, duration: 6500 });
      }
      return;
    }
    currentKey = data.graphic || currentKey;
    postReplayControl(data);
  }

  function isTransient(key) {
    const behavior = behaviorByKey.get(String(key));
    if (behavior === 'persistent') return false;
    if (behavior === 'one-shot') return true;
    const value = String(key || '').toLowerCase();
    return (
      value === 'team-intro' ||
      value === 'player-intro' ||
      value === 'toss' ||
      value === 'replay' ||
      value === 'replay-in' ||
      value === 'replay-out' ||
      value.startsWith('event-') ||
      value.includes('intro') ||
      value.includes('result') ||
      value.includes('break') ||
      value.includes('timeout') ||
      value.includes('milestone') ||
      value.includes('four') ||
      value.includes('six') ||
      value.includes('boundary') ||
      value.includes('wicket') ||
      value.includes('wide') ||
      value.includes('no ball') ||
      value.includes('noball')
    );
  }

  function postGraphic(key) {
    if (!rendererFrame.contentWindow) return;
    try {
      // package-runtime keeps this as the active graphic so live score
      // updates do not reset it back to the URL default.
      rendererFrame.contentWindow.postMessage(
        { type: 'crikapp:graphic', graphic: key },
        '*',
      );
    } catch (_) {
      /* iframe not ready yet; the load listener retries */
    }
  }

  function showTicker() {
    tickerManuallyHidden = false;
    tickerFrame.classList.remove('hidden');
    clearTimeout(swapTimer);
    rendererFrame.classList.remove('switching');
    // Keep the renderer laid out (not display:none) so its 1920x1080 fit()
    // is correct when we switch back to a scoreboard later.
    rendererFrame.classList.add('inactive');
  }

  function showRenderer(key) {
    // The score ticker stays as the base layer; scoreboards and event
    // graphics render above it on the second iframe.
    if (hasTicker && !tickerManuallyHidden) {
      tickerFrame.classList.remove('hidden');
    }
    const wasInactive = rendererFrame.classList.contains('inactive');
    clearTimeout(swapTimer);
    rendererFrame.classList.remove('switching');
    rendererFrame.classList.remove('inactive');

    if (!wasInactive && currentKey && currentKey !== 'ticker' && currentKey !== key) {
      // Fade the old graphic out before showing the next one.
      rendererFrame.classList.add('switching');
      swapTimer = setTimeout(function () {
        postGraphic(key);
        rendererFrame.classList.remove('switching');
      }, 220);
    } else {
      postGraphic(key);
    }
  }

  function hideGraphic(key) {
    clearTimeout(revertTimer);
    clearTimeout(swapTimer);
    rendererFrame.classList.remove('switching');

    const value = String(key || '').trim();
    if (!value) {
      document.body.classList.add('overlay-off');
      return;
    }

    if (value === 'ticker' || value === tickerKey) {
      tickerManuallyHidden = true;
      tickerFrame.classList.add('hidden');
      if (baseKey === 'ticker' || baseKey === tickerKey) baseKey = rendererKey;
      return;
    }

    rendererFrame.classList.add('inactive');
    if (value === baseKey) baseKey = 'ticker';
  }

  function showKey(key, options) {
    const value = String(key || '').trim();
    if (!value) return;

    document.body.classList.remove('overlay-off');
    clearTimeout(revertTimer);
    const wantsTicker = value === 'ticker' || value === tickerKey;
    if (wantsTicker && hasTicker) {
      showTicker();
      currentKey = 'ticker';
    } else {
      const graphic = wantsTicker ? rendererKey : value;
      showRenderer(graphic);
      currentKey = graphic;
    }

    const behavior = behaviorByKey.get(value);
    const transient = behavior === 'one-shot'
      ? true
      : behavior === 'persistent'
        ? false
        : options && options.transient !== undefined
          ? Boolean(options.transient)
          : isTransient(value);
    const hold = Boolean(options && options.hold);
    const manifestDuration = durationByKey.get(value) || 0;
    const duration = Math.max(
      1500,
      Math.min(20000, Number(options && options.duration) || (manifestDuration ? manifestDuration * 1000 : 0) || 6500),
    );

    if (transient) {
      revertTimer = setTimeout(function () {
        showKey(baseKey, { transient: false });
      }, duration);
    } else if (!hold) {
      baseKey = currentKey;
    }
  }

  function setSources() {
    const match = new URLSearchParams();
    if (matchId) match.set('match', matchId);
    match.set('loop', '0');
    match.set('play', '1');

    rendererFrame.src =
      '/output/package/' +
      encodeURIComponent(slug) +
      '/' +
      encodeURIComponent(rendererKey) +
      '?' +
      match.toString();

    if (hasTicker) {
      const tickerQuery = new URLSearchParams();
      if (matchId) tickerQuery.set('match', matchId);
      tickerFrame.src =
        '/output/package/' +
        encodeURIComponent(slug) +
        '/' +
        encodeURIComponent(tickerKey) +
        '?' +
        tickerQuery.toString();
    } else {
      tickerFrame.classList.add('hidden');
    }
  }

  async function loadPackage() {
    if (!slug) {
      baseKey = 'ticker';
      return;
    }

    rendererFrame.addEventListener('load', function () {
      if (currentKey && currentKey !== 'ticker') postGraphic(currentKey);
    });

    try {
      const res = await fetch(
        '/api/packages/' + encodeURIComponent(slug),
        { cache: 'no-store' },
      );
      if (res.ok) {
        const pkg = await res.json();
        const graphics = Array.isArray(pkg && pkg.manifest && pkg.manifest.graphics)
          ? pkg.manifest.graphics
          : [];
        graphics.forEach(function (graphic) {
          behaviorByKey.set(String(graphic.key), graphic.behavior);
          durationByKey.set(String(graphic.key), Number(graphic.duration) || 0);
          if (graphic.key === 'replay-in') hasReplayGraphics = true;
        });
        const ticker =
          graphics.find(function (graphic) {
            return graphic.key === 'ticker' || /ticker/i.test(graphic.file || '');
          }) || null;
        const renderer =
          graphics.find(function (graphic) {
            return graphic.key === 'scoreboard';
          }) ||
          graphics.find(function (graphic) {
            return /scoreboard/i.test(`${graphic.key || ''} ${graphic.name || ''}`);
          }) ||
          graphics.find(function (graphic) {
            return graphic.behavior === 'persistent';
          }) ||
          graphics.find(function (graphic) {
            return /renderer\/index\.html/i.test(graphic.file || '');
          }) ||
          graphics[0];

        if (renderer && renderer.key) rendererKey = renderer.key;
        const persistent = graphics.find(function (graphic) {
          return graphic.behavior === 'persistent' && graphic.key !== 'ticker' && !/ticker/i.test(graphic.file || '');
        });
        if (persistent && persistent.key) rendererKey = persistent.key;
        if (ticker && ticker.key) {
          tickerKey = ticker.key;
          hasTicker = true;
        }
      }
    } catch (_) {
      /* Keep sensible defaults if the package lookup fails. */
    }

    setSources();
    const initial =
      requestedBase === 'ticker' && hasTicker ? 'ticker' : rendererKey;
    baseKey = initial;
    packageReady = true;
    if (preview || scoreSeen) {
      showKey(initial, { transient: false });
    } else {
      // OBS starts transparent. The first live match update or graphic cue
      // brings the constant graphic in.
      document.body.classList.add('overlay-off');
      currentKey = '';
    }
  }

  let stream = null;
  let heardAt = 0;
  let hasBeats = false;

  function openAgain() {
    if (stream) stream.close();
    subscribe();
  }

  // The server speaks every five seconds. After thirteen quiet ones the
  // connection is dead, even if the browser has not noticed: open a new one.
  function watchStream() {
    if (!matchId) return;
    setInterval(function () {
      if (hasBeats && Date.now() - heardAt > 13000) openAgain();
    }, 2000);
    window.addEventListener('online', openAgain);
  }

  function onScore(event) {
    heardAt = Date.now();
    if (scoreSeen) return;
    try {
      const view = JSON.parse(event.data);
      if (!view || !(view.teamA || view.teamB)) return;
    } catch (_) {
      return;
    }
    scoreSeen = true;
    if (packageReady && !currentKey) showKey(baseKey, { transient: false });
  }

  function subscribe() {
    if (!matchId) return;
    const source = new EventSource(
      '/api/matches/' + encodeURIComponent(matchId) + '/stream',
    );
    stream = source;
    heardAt = Date.now();
    source.addEventListener('hello', onScore);
    source.addEventListener('ball', onScore);
    source.addEventListener('beat', function () {
      heardAt = Date.now();
      hasBeats = true;
    });
    source.addEventListener('graphic-control', function (event) {
      try {
        const data = JSON.parse(event.data);
        if (data.hide) {
          hideGraphic(data.key);
          return;
        }
        if (data.unhide) {
          document.body.classList.remove('overlay-off');
          return;
        }
        showKey(data.key, {
          transient: data.transient,
          hold: data.hold,
          duration: data.duration,
        });
      } catch (_) {
        /* ignore malformed control messages */
      }
    });
    source.addEventListener('replay-control', function (event) {
      try {
        const data = JSON.parse(event.data);
        if (!data || !data.phase) return;
        replayRequest = {
          requestId: data.requestId,
          token: data.rendererToken,
          matchId,
          phase: data.phase,
        };
        if (data.phase === 'live') {
          showReplayPhase(data);
          replayRequest = null;
          return;
        }
        showReplayPhase(data);
      } catch (_) {
        /* ignore malformed replay messages */
      }
    });
    source.onerror = function () {
      // A dropped stream comes back by itself. After an error answer (the
      // server was restarting) the browser gives up, so open a new one.
      if (source.readyState !== EventSource.CLOSED || stream !== source) return;
      stream = null;
      setTimeout(function () {
        if (!stream) subscribe();
      }, 2000);
    };
  }

  // The renderer emits the exact cut point; relay it to the backend so the
  // local OBS/vMix bridge switches video while the transition covers.
  window.addEventListener('message', function (event) {
    const data = event.data || {};
    if (data.type !== 'cms:replay-switch' && data.type !== 'cms:live-switch') return;
    if (!replayRequest || !replayRequest.requestId) return;
    fetch('/api/replay/renderer', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        matchId,
        requestId: replayRequest.requestId,
        event: data.type,
        token: replayRequest.token,
        at: data.at,
      }),
      keepalive: true,
    }).catch(function () {
      /* the backend also has a scheduled cut-point fallback */
    });
  });

  loadPackage();
  subscribe();
  watchStream();
})();
