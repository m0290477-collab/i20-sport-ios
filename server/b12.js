'use strict';
// Build 12: our own photo mirror. Every legend, trophy, stadium, referee and coach photo (and any other
// Wikimedia-hosted image the app shows) is served from here at two sizes, so the app never waits on (or gets
// rate-limited by) the upstream host on first load.
//
//   GET /img?u=<original url>&s=s|l  → image bytes, Cache-Control: 1 year, immutable
//        s = small (≤480 px, faces / rows), l = large (≤1280 px, hero portraits)
//   Files live in DATA_DIR/img/<sha1(original url)>_<s|l>. Pre-mirrored files were resized offline (JPEG/PNG);
//   a URL not mirrored yet is fetched once from upstream at the matching standard width, stored, then served.
//   GET /img/stats → { files, queued, cooldown }

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

function make({ dataDir, log, UA }) {
  const dir = path.join(dataDir, 'img');
  try { fs.mkdirSync(dir, { recursive: true }); } catch (e) { log('img dir', e.message); }
  const ALLOW = /^https:\/\/(upload|thumb)\.wikimedia\.org\//;
  const WIDTH = { s: 500, l: 1280 };
  const STD = [250, 330, 500, 960, 1280];
  // Build 27: sized copies at the app's draw buckets (longest side), resized here (face sidecar, OpenCV, JPEG q78).
  const WB = [120, 160, 250, 330, 500, 640, 960];
  const FACE = process.env.FACE_URL || 'http://face:8791';
  const key = (u) => crypto.createHash('sha1').update(u).digest('hex');
  const miss = new Map();          // key_s -> retry-after ms (upstream failed)
  const running = new Map();       // key_s -> Promise
  let cooldownUntil = 0;           // upstream said 429: stop asking for a while
  let active = 0; const waiters = [];
  const slot = () => new Promise((ok) => { if (active < 2) { active++; ok(); } else waiters.push(ok); });
  const free = () => { const n = waiters.shift(); if (n) n(); else active--; };

  /// Upstream candidates, best first. `s` = 's' | 'l' (500 / 1280 px) or a pixel width (Build 27 size buckets: the
  /// next Wikimedia standard width at or above it). Build 27: multi-page thumbs ("/lossy-page1-1920px-x.tif.jpg",
  /// Puskás) keep their page prefix — they used to fall through to the 1920 px original of a 317 px scan.
  function candidates(u, s) {
    const b = u.split('?')[0].replace('://thumb.wikimedia.org/', '://upload.wikimedia.org/');
    const w = typeof s === 'number' ? (STD.find((x) => x >= s) || 1280) : WIDTH[s];
    const out = [];
    const tm = b.match(/\/((?:lossy-)?page\d+-)?\d+px-([^/]+)$/);
    if (/\/thumb\//.test(b) && tm) out.push(b.replace(/\/((?:lossy-)?page\d+-)?\d+px-([^/]+)$/, `/$1${w}px-$2`));
    const m = b.match(/^(https:\/\/upload\.wikimedia\.org\/wikipedia\/[^/]+)\/([0-9a-f])\/([0-9a-f]{2})\/([^/]+)$/);
    if (m) { const f = m[4]; out.push(`${m[1]}/thumb/${m[2]}/${m[3]}/${f}/${/\.tiff?$/i.test(f) ? 'lossy-page1-' : ''}${w}px-${f}${/\.svg$/i.test(f) ? '.png' : /\.tiff?$/i.test(f) ? '.jpg' : ''}`); }
    // A thumb wider than the file answers 4xx: the original's own thumb path at its listed width, then the original.
    out.push(b);
    if (/\/thumb\//.test(b)) { const o = b.replace(/\/thumb\//, '/').replace(/\/[^/]+$/, ''); if (!/\.tiff?$/i.test(o)) out.push(o); }
    return [...new Set(out)];
  }

  function sniff(buf) {
    if (buf[0] === 0xff && buf[1] === 0xd8) return 'image/jpeg';
    if (buf[0] === 0x89 && buf[1] === 0x50) return 'image/png';
    if (buf.slice(0, 4).toString() === 'RIFF' && buf.slice(8, 12).toString() === 'WEBP') return 'image/webp';
    if (buf.slice(0, 3).toString() === 'GIF') return 'image/gif';
    return null;
  }

  async function fetchUp(u, s) {
    for (const c of candidates(u, s)) {
      if (Date.now() < cooldownUntil) return null;
      await slot();
      try {
        const r = await fetch(c, { headers: { 'User-Agent': UA }, signal: AbortSignal.timeout(10000) });
        if (r.status === 429) { const ra = parseInt(r.headers.get('retry-after'), 10); cooldownUntil = Date.now() + (Number.isFinite(ra) && ra > 0 ? Math.min(ra, 600) * 1000 : 120e3); log('img 429 upstream, cooling down'); return null; }
        if (!r.ok) continue;
        const buf = Buffer.from(await r.arrayBuffer());
        if (buf.length > 200 && sniff(buf) && buf.length < 6e6) return buf;
      } catch (e) { /* next candidate */ } finally { free(); }
    }
    return null;
  }

  async function ensure(u, s) {
    const k = key(u) + '_' + s, f = path.join(dir, k);
    if (fs.existsSync(f)) return f;
    if ((miss.get(k) || 0) > Date.now()) return null;
    if (!running.has(k)) {
      running.set(k, (async () => {
        const buf = await fetchUp(u, s);
        if (!buf) { miss.set(k, Date.now() + 30 * 60e3); return null; }
        const tmp = f + '.tmp' + process.pid; fs.writeFileSync(tmp, buf); fs.renameSync(tmp, f);
        return f;
      })().finally(() => running.delete(k)));
    }
    return running.get(k);
  }

  /// Build 27: resize bytes to a longest side of `w` px (no crop). Null when the sidecar is down or the bytes are bad.
  let rActive = 0; const rWait = [];
  const rslot = () => new Promise((ok) => { if (rActive < 2) { rActive++; ok(); } else rWait.push(ok); });
  const rfree = () => { const n = rWait.shift(); if (n) n(); else rActive--; };
  async function shrink(buf, w) {
    await rslot();
    try {
      const r = await fetch(`${FACE}/resize?fit=${w}`, { method: 'POST', body: buf, signal: AbortSignal.timeout(8000) });
      if (!r.ok) return null;
      const b = Buffer.from(await r.arrayBuffer()); return b.length > 200 && sniff(b) ? b : null;
    } catch { return null; } finally { rfree(); }
  }
  const wstats = { made: 0, fromLocal: 0, upstream: 0, shrinkFail: 0, served: 0, prewarmed: 0, prewarmLeft: 0 };
  /// The photo at a size bucket: from disk, else resized from a copy we already hold (no upstream), else fetched
  /// once upstream at the next standard width and resized.
  async function ensureW(u, w) {
    const k = key(u) + '_w' + w, f = path.join(dir, k);
    if (fs.existsSync(f)) return f;
    if ((miss.get(k) || 0) > Date.now()) return null;
    if (!running.has(k)) {
      running.set(k, (async () => {
        let src = null;
        // a held copy at least this big (l = 1280, s = 500, or a bigger bucket)
        const local = [...WB.filter((x) => x > w).map((x) => key(u) + '_w' + x), key(u) + '_' + (w <= 500 ? 's' : 'l'), key(u) + '_l', key(u) + '_s']
          .map((n) => path.join(dir, n)).find((p) => fs.existsSync(p));
        if (local) { src = fs.readFileSync(local); wstats.fromLocal++; }
        if (!src) { src = await fetchUp(u, w); if (src) wstats.upstream++; }
        if (!src) { miss.set(k, Date.now() + (Date.now() < cooldownUntil ? 3 * 60e3 : 30 * 60e3)); return null; }
        let out = await shrink(src, w);
        if (!out) { wstats.shrinkFail++; out = src; }
        const tmp = f + '.tmp' + process.pid; fs.writeFileSync(tmp, out); fs.renameSync(tmp, f); wstats.made++;
        return f;
      })().finally(() => running.delete(k)));
    }
    return running.get(k);
  }
  /// Build 27: every Legends photo made ahead at the sizes the app draws (list faces 120, rail covers 500, story /
  /// profile 960), slowly (one upstream read at a time, paused while Wikimedia says 429). The list is
  /// DATA_DIR/legend-photos.json (["https://…", …]) — written at deploy from the app's legends.json.
  async function prewarm() {
    let list = [];
    try { list = JSON.parse(fs.readFileSync(path.join(dataDir, 'legend-photos.json'), 'utf8')).filter((x) => ALLOW.test(x)); } catch { return; }
    const jobs = []; for (const u of list) for (const w of [500, 120, 960]) if (!fs.existsSync(path.join(dir, key(u) + '_w' + w))) jobs.push([u, w]);
    wstats.prewarmLeft = jobs.length;
    for (const [u, w] of jobs) {
      while (Date.now() < cooldownUntil) await new Promise((r) => setTimeout(r, 15000));
      const had = fs.existsSync(path.join(dir, key(u) + '_l')) || fs.existsSync(path.join(dir, key(u) + '_s'));
      await ensureW(u, w).catch(() => null); wstats.prewarmed++; wstats.prewarmLeft--;
      await new Promise((r) => setTimeout(r, had ? 150 : 1200));
    }
  }
  setTimeout(() => { prewarm().catch((e) => log('img prewarm', e.message)); }, 20000).unref();
  setInterval(() => { prewarm().catch(() => {}); }, 864e5).unref();

  function serve(res, f) {
    const buf = fs.readFileSync(f);
    res.writeHead(200, { 'Content-Type': sniff(buf) || 'application/octet-stream', 'Content-Length': buf.length,
      'Cache-Control': 'public, max-age=31536000, immutable', 'Access-Control-Allow-Origin': '*' });
    res.end(buf);
  }

  /** Fire-and-forget: mirror every allowed image URL found in a JSON payload (people / place pages). */
  function scan(obj, depth = 0) {
    if (!obj || depth > 6) return;
    if (typeof obj === 'string') { if (ALLOW.test(obj)) { ensure(obj, 's').catch(() => {}); ensure(obj, 'l').catch(() => {}); } return; }
    if (Array.isArray(obj)) { for (const x of obj.slice(0, 80)) scan(x, depth + 1); return; }
    if (typeof obj === 'object') for (const v of Object.values(obj)) scan(v, depth + 1);
  }

  const routes = {
    'GET /img': async (req, res, url) => {
      const u = url.searchParams.get('u') || '';
      const s = url.searchParams.get('s') === 'l' ? 'l' : 's';
      if (!ALLOW.test(u) || u.length > 600) { res.writeHead(400, { 'Cache-Control': 'max-age=3600' }); return res.end(); }
      // Build 27: ?w=<bucket> = a resized copy (longest side w px); falls back to the s / l copy when it can't be made.
      const w = parseInt(url.searchParams.get('w'), 10);
      if (WB.includes(w)) {
        const fw = await ensureW(u, w);
        if (fw) { wstats.served++; return serve(res, fw); }
      }
      const f = await ensure(u, s);
      if (f) return serve(res, f);
      // Small asked but only large exists (or the other way round): serve what we have rather than nothing.
      const alt = path.join(dir, key(u) + '_' + (s === 's' ? 'l' : 's'));
      if (fs.existsSync(alt)) return serve(res, alt);
      res.writeHead(404, { 'Cache-Control': 'max-age=300' }); res.end();
    },
    'GET /img/stats': async (req, res) => {
      let files = 0; try { files = fs.readdirSync(dir).length; } catch {}
      const body = JSON.stringify({ files, running: running.size, cooldown: Math.max(0, Math.round((cooldownUntil - Date.now()) / 1000)), sized: wstats });
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(body);
    },
  };
  return { routes, scan, key };
}

module.exports = { make };
