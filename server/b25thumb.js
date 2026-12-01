'use strict';
// Build 25 (owner IMG_9052: news pictures appear late): small news thumbnails from our own server.
//   GET /x/thumb?u=<publisher image url>&w=160|240|320  → JPEG, w px wide, 3:2 cover crop, Cache-Control 30 days
// Only pictures our own news lists handed out are served (b19media notes every thumb it publishes), so this is not
// an open image proxy. The resize runs in the face sidecar (OpenCV, POST /resize); if it is down the original bytes
// are served (still from our disk cache). Thumbnails of every new headline are made ahead, 2 at a time.
const fs = require('fs'); const path = require('path'); const crypto = require('crypto');

function make({ dataDir, log, isKnown, FACE = process.env.FACE_URL || 'http://face:8791', UA = 'Mozilla/5.0 i24-relay' }) {
  const dir = path.join(dataDir, 'thumb');
  try { fs.mkdirSync(dir, { recursive: true }); } catch (e) { log('thumb dir', e.message); }
  const W = new Set([160, 240, 320]);
  const key = (u, w) => crypto.createHash('sha1').update(u).digest('hex') + '_' + w;
  const running = new Map(); const miss = new Map();
  const stats = { served: 0, made: 0, fromDisk: 0, resizeFail: 0, upFail: 0, prewarmed: 0 };
  let active = 0; const q = [];
  const slot = () => new Promise((ok) => { if (active < 3) { active++; ok(); } else q.push(ok); });
  const free = () => { const n = q.shift(); if (n) n(); else active--; };
  const sniff = (b) => (b[0] === 0xff && b[1] === 0xd8) || (b[0] === 0x89 && b[1] === 0x50) || (b.slice(0, 4).toString() === 'RIFF' && b.slice(8, 12).toString() === 'WEBP') || b.slice(0, 3).toString() === 'GIF';

  async function make1(u, w) {
    const f = path.join(dir, key(u, w));
    if (fs.existsSync(f)) { stats.fromDisk++; return f; }
    if ((miss.get(u) || 0) > Date.now()) return null;
    const k = key(u, w);
    if (!running.has(k)) running.set(k, (async () => {
      await slot();
      try {
        const r = await fetch(u, { headers: { 'User-Agent': UA, Accept: 'image/*' }, signal: AbortSignal.timeout(9000) });
        if (!r.ok) throw new Error('HTTP ' + r.status);
        const buf = Buffer.from(await r.arrayBuffer());
        if (buf.length < 200 || buf.length > 8e6 || !sniff(buf)) throw new Error('not an image');
        let out = buf;
        try {
          const rr = await fetch(`${FACE}/resize?w=${w}&h=${Math.round(w * 2 / 3)}`, { method: 'POST', body: buf, signal: AbortSignal.timeout(6000) });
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
      if (!/^https:\/\//.test(u) || u.length > 900 || !W.has(w) || !isKnown(u)) { res.writeHead(400, { 'Cache-Control': 'max-age=600' }); return res.end(); }
      const f = await make1(u, w);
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
