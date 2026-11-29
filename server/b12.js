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
  const key = (u) => crypto.createHash('sha1').update(u).digest('hex');
  const miss = new Map();          // key_s -> retry-after ms (upstream failed)
  const running = new Map();       // key_s -> Promise
  let cooldownUntil = 0;           // upstream said 429: stop asking for a while
  let active = 0; const waiters = [];
  const slot = () => new Promise((ok) => { if (active < 2) { active++; ok(); } else waiters.push(ok); });
  const free = () => { const n = waiters.shift(); if (n) n(); else active--; };

  function candidates(u, s) {
    const b = u.split('?')[0].replace('://thumb.wikimedia.org/', '://upload.wikimedia.org/');
    const w = WIDTH[s];
    const out = [];
    if (/\/thumb\//.test(b) && /\/\d+px-[^/]+$/.test(b)) out.push(b.replace(/\/\d+px-([^/]+)$/, `/${w}px-$1`));
    const m = b.match(/^(https:\/\/upload\.wikimedia\.org\/wikipedia\/[^/]+)\/([0-9a-f])\/([0-9a-f]{2})\/([^/]+)$/);
    if (m) { const f = m[4]; out.push(`${m[1]}/thumb/${m[2]}/${m[3]}/${f}/${w}px-${f}${/\.svg$/i.test(f) ? '.png' : ''}`); }
    out.push(b);
    return out;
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
        if (r.status === 429) { cooldownUntil = Date.now() + 120e3; log('img 429 upstream, cooling down'); return null; }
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
      const f = await ensure(u, s);
      if (f) return serve(res, f);
      // Small asked but only large exists (or the other way round): serve what we have rather than nothing.
      const alt = path.join(dir, key(u) + '_' + (s === 's' ? 'l' : 's'));
      if (fs.existsSync(alt)) return serve(res, alt);
      res.writeHead(404, { 'Cache-Control': 'max-age=300' }); res.end();
    },
    'GET /img/stats': async (req, res) => {
      let files = 0; try { files = fs.readdirSync(dir).length; } catch {}
      const body = JSON.stringify({ files, running: running.size, cooldown: Math.max(0, Math.round((cooldownUntil - Date.now()) / 1000)) });
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(body);
    },
  };
  return { routes, scan, key };
}

module.exports = { make };
