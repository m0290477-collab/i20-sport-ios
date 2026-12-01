'use strict';
// Build 25 (owner IMG_9052: news pictures appear late): small news thumbnails from our own server.
//   GET /x/thumb?u=<publisher image url>&w=160|240|320|480|640[&ar=16x9]  → JPEG, w px wide, 3:2 (or 16:9) cover crop,
//   Cache-Control 30 days.
// Build 25c (owner: light media app-wide): YouTube video thumbnails too — only https://i.ytimg.com/vi/<11-char id>/…
// (any of YouTube's own sizes; the best source for the asked width is picked: mqdefault 320 px for small rows,
// sddefault 640 px for the player slot, hqdefault as the fallback; the 4:3 letterbox bars are cropped by the 16:9 crop).
// Only pictures our own news lists handed out are served (b19media notes every thumb it publishes), so this is not
// an open image proxy. The resize runs in the face sidecar (OpenCV, POST /resize); if it is down the original bytes
// are served (still from our disk cache). Thumbnails of every new headline are made ahead, 2 at a time.
const fs = require('fs'); const path = require('path'); const crypto = require('crypto');

function make({ dataDir, log, isKnown, FACE = process.env.FACE_URL || 'http://face:8791', UA = 'Mozilla/5.0 i24-relay' }) {
  const dir = path.join(dataDir, 'thumb');
  try { fs.mkdirSync(dir, { recursive: true }); } catch (e) { log('thumb dir', e.message); }
  const W = new Set([160, 240, 320, 480, 640]);
  const YT = /^https:\/\/i\.ytimg\.com\/vi(?:_webp)?\/([A-Za-z0-9_-]{11})\/[a-z0-9]+\.(?:jpg|webp)$/;
  /// YouTube sources for a width, best first (each one tried until one answers).
  const ytSources = (id, w) => (w <= 320 ? ['mqdefault', 'hqdefault'] : ['sddefault', 'hqdefault']).map((n) => `https://i.ytimg.com/vi/${id}/${n}.jpg`);
  const key = (u, w, ar = '') => crypto.createHash('sha1').update(u).digest('hex') + '_' + w + (ar ? '_' + ar : '');
  const running = new Map(); const miss = new Map();
  const stats = { served: 0, made: 0, fromDisk: 0, resizeFail: 0, upFail: 0, prewarmed: 0, yt: 0 };
  let active = 0; const q = [];
  const slot = () => new Promise((ok) => { if (active < 3) { active++; ok(); } else q.push(ok); });
  const free = () => { const n = q.shift(); if (n) n(); else active--; };
  const sniff = (b) => (b[0] === 0xff && b[1] === 0xd8) || (b[0] === 0x89 && b[1] === 0x50) || (b.slice(0, 4).toString() === 'RIFF' && b.slice(8, 12).toString() === 'WEBP') || b.slice(0, 3).toString() === 'GIF';

  async function make1(u, w, ar = '') {
    const k = key(u, w, ar);
    const f = path.join(dir, k);
    if (fs.existsSync(f)) { stats.fromDisk++; return f; }
    if ((miss.get(u) || 0) > Date.now()) return null;
    const h = ar === '16x9' ? Math.round(w * 9 / 16) : Math.round(w * 2 / 3);
    const ym = u.match(YT);
    if (!running.has(k)) running.set(k, (async () => {
      await slot();
      try {
        let buf = null;
        for (const src of ym ? ytSources(ym[1], w) : [u]) {
          const r = await fetch(src, { headers: { 'User-Agent': UA, Accept: 'image/*' }, signal: AbortSignal.timeout(ym ? 5000 : 9000) }).catch(() => null);
          if (!r || !r.ok) continue;
          const b = Buffer.from(await r.arrayBuffer());
          if (b.length < 200 || b.length > 8e6 || !sniff(b)) continue;
          buf = b; break;
        }
        if (!buf) throw new Error('no image');
        if (ym) stats.yt++;
        let out = buf;
        try {
          const rr = await fetch(`${FACE}/resize?w=${w}&h=${h}`, { method: 'POST', body: buf, signal: AbortSignal.timeout(6000) });
          if (rr.ok) { const b = Buffer.from(await rr.arrayBuffer()); if (b.length > 200) out = b; } else stats.resizeFail++;
        } catch { stats.resizeFail++; }
        const tmp = f + '.tmp' + process.pid; fs.writeFileSync(tmp, out); fs.renameSync(tmp, f); stats.made++;
        return f;
      } catch (e) { stats.upFail++; miss.set(u, Date.now() + 20 * 60e3); return null; }
      finally { free(); running.delete(k); }
    })());
    return running.get(k);
  }
  /// Called for every thumb a news list publishes: the 240 px copy is made ahead.
  const pre = new Set();
  function prewarm(u) {
    if (!u || pre.has(u) || !/^https:\/\//.test(u)) return;
    pre.add(u); if (pre.size > 20000) pre.clear();
    stats.prewarmed++; make1(u, 240).catch(() => {});
  }
  // keep the folder under ~300 MB (oldest first), every 6 h
  setInterval(() => {
    try {
      const fsz = fs.readdirSync(dir).map((n) => { const p = path.join(dir, n); const s = fs.statSync(p); return { p, t: s.mtimeMs, z: s.size }; }).sort((a, b) => a.t - b.t);
      let tot = fsz.reduce((a, x) => a + x.z, 0); for (const x of fsz) { if (tot < 240e6) break; try { fs.unlinkSync(x.p); tot -= x.z; } catch {} }
    } catch {}
  }, 6 * 3600e3).unref();

  const routes = {
    'GET /x/thumb': async (req, res, url) => {
      const u = url.searchParams.get('u') || ''; const w = parseInt(url.searchParams.get('w'), 10) || 240;
      const ar = url.searchParams.get('ar') === '16x9' ? '16x9' : '';
      // publisher pictures: only ones our news lists handed out; YouTube: only i.ytimg.com/vi/<id>/… (not an open proxy)
      if (!/^https:\/\//.test(u) || u.length > 900 || !W.has(w) || !(YT.test(u) || isKnown(u))) { res.writeHead(400, { 'Cache-Control': 'max-age=600' }); return res.end(); }
      const f = await make1(u, w, ar);
      if (!f) { res.writeHead(404, { 'Cache-Control': 'max-age=300' }); return res.end(); }
      const b = fs.readFileSync(f); stats.served++;
      const jpg = b[0] === 0xff && b[1] === 0xd8;
      res.writeHead(200, { 'Content-Type': jpg ? 'image/jpeg' : 'application/octet-stream', 'Content-Length': b.length, 'Cache-Control': 'public, max-age=2592000, immutable', 'Access-Control-Allow-Origin': '*' });
      res.end(b);
    },
    'GET /x/thumb/stats': (req, res) => { res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(JSON.stringify({ ...stats, active, queued: q.length })); },
  };
  return { routes, prewarm };
}
module.exports = { make };
