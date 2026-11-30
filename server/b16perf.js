'use strict';
// Build 16: on-device speed telemetry from TestFlight / internal builds (App/Services/PerfRecorder.swift).
//
//   POST /perf                 one batch (JSON, ≤ 1 MB) → one line appended to data/perf/<device>.jsonl
//                              (per-device file capped at 4 MB: the older half is dropped; at most 200 device files)
//   GET  /perf/summary?since=  ranked report over all devices (or ?device=): slowest routes (tap → first content),
//                              hangs (with stack samples), hitches per screen, slow requests, heavy spans, MetricKit.
//                              `since` = ISO time, epoch ms, or a span like 30m / 6h / 2d (default 24h).
//                              Owner tooling only: answered on the loopback (no nginx X-Real-IP header) or with
//                              ?k=<PERF_KEY|CRASH_KEY>.
const fs = require('fs');
const path = require('path');

function make({ dataDir, log, allow }) {
  const dir = path.join(dataDir, 'perf');
  try { fs.mkdirSync(dir, { recursive: true }); } catch {}
  const FILE_CAP = 4 * 1024 * 1024, MAX_FILES = 200, BODY_CAP = 1024 * 1024;

  const send = (res, code, obj) => {
    const b = JSON.stringify(obj);
    res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'Content-Length': Buffer.byteLength(b) });
    res.end(b);
  };
  const readBody = (req) => new Promise((ok, no) => {
    let n = 0; const parts = [];
    req.on('data', (c) => { n += c.length; if (n > BODY_CAP) { no(new Error('big')); req.destroy(); } else parts.push(c); });
    req.on('end', () => ok(Buffer.concat(parts).toString('utf8')));
    req.on('error', no);
  });
  const safeId = (s) => String(s || '').replace(/[^A-Za-z0-9_-]/g, '').slice(0, 64) || 'unknown';

  function capFile(f) {
    try {
      const st = fs.statSync(f);
      if (st.size <= FILE_CAP) return;
      const buf = fs.readFileSync(f, 'utf8');
      const cut = buf.indexOf('\n', Math.floor(buf.length / 2));
      fs.writeFileSync(f, cut > 0 ? buf.slice(cut + 1) : '');
    } catch {}
  }
  function capDir() {
    try {
      const fl = fs.readdirSync(dir).filter((x) => x.endsWith('.jsonl')).map((x) => ({ x, t: fs.statSync(path.join(dir, x)).mtimeMs })).sort((a, b) => a.t - b.t);
      while (fl.length > MAX_FILES) fs.unlinkSync(path.join(dir, fl.shift().x));
    } catch {}
  }

  function parseSince(s) {
    if (!s) return Date.now() - 864e5;
    const m = String(s).match(/^(\d+)\s*([mhd])$/);
    if (m) return Date.now() - Number(m[1]) * { m: 6e4, h: 36e5, d: 864e5 }[m[2]];
    if (/^\d{12,}$/.test(s)) return Number(s);
    const t = Date.parse(s); return Number.isFinite(t) ? t : Date.now() - 864e5;
  }

  const pct = (arr, p) => { if (!arr.length) return null; const a = [...arr].sort((x, y) => x - y); return a[Math.min(a.length - 1, Math.floor(p * (a.length - 1) + 0.5))]; };
  const r1 = (x) => Math.round(x * 10) / 10;
  const bump = (o, k, init) => (o[k] = o[k] || init());

  function summary(since, device, top) {
    const files = fs.readdirSync(dir).filter((x) => x.endsWith('.jsonl') && (!device || x === safeId(device) + '.jsonl'));
    const nav = {}, hang = {}, hitch = {}, net = {}, span = {}, devices = {}, hangList = [], mx = [], mxdiag = [], marks = [], cpus = {};
    let batches = 0;
    for (const f of files) {
      const st = fs.statSync(path.join(dir, f)); if (st.mtimeMs < since) continue;
      for (const line of fs.readFileSync(path.join(dir, f), 'utf8').split('\n')) {
        if (!line) continue;
        let b; try { b = JSON.parse(line); } catch { continue; }
        const at = Date.parse(b.at); if (!(at >= since)) continue;
        batches++;
        const d = bump(devices, b.device || f, () => ({ batches: 0 }));
        Object.assign(d, { build: b.build, app: b.app, os: b.os, model: b.model, last: b.at, thermal: b.thermal, low_power: b.low_power, mem_mb: b.mem_mb });
        d.batches++;
        d.cpu = d.cpu || []; if (typeof b.cpu_pct === 'number') d.cpu.push(b.cpu_pct);
        d.thermal_seen = d.thermal_seen || {}; d.thermal_seen[b.thermal] = (d.thermal_seen[b.thermal] || 0) + 1;
        for (const e of b.events || []) {
          if (e.t === 'nav') {
            const n = bump(nav, e.route, () => ({ n: 0, content: [], frame: [], appear: [], timeouts: 0, from: {} }));
            n.n++; if (e.timeout) n.timeouts++;
            if (typeof e.content_ms === 'number') n.content.push(e.content_ms);
            if (typeof e.frame_ms === 'number') n.frame.push(e.frame_ms);
            if (typeof e.appear_ms === 'number') n.appear.push(e.appear_ms);
            n.from[e.from] = (n.from[e.from] || 0) + 1;
          } else if (e.t === 'hang') {
            const h = bump(hang, e.route, () => ({ n: 0, total: 0, max: 0, over250: 0, over1s: 0, actions: {} }));
            h.n++; h.total += e.ms; h.max = Math.max(h.max, e.ms); if (e.ms > 250) h.over250++; if (e.ms > 1000) h.over1s++;
            const a = String(e.action || '').replace(/\d+,\d+/, 'x,y'); h.actions[a] = (h.actions[a] || 0) + 1;
            hangList.push({ ms: e.ms, route: e.route, action: e.action, action_age_ms: e.action_age_ms, at: e.at || b.at, build: b.build, stacks: e.stacks });
          } else if (e.t === 'net') {
            const k = e.host + e.path;
            const n = bump(net, k, () => ({ n: 0, ms: [], bytes: 0, via: {}, fails: 0, routes: {} }));
            n.n++; n.ms.push(e.ms); n.bytes += e.bytes || 0; n.via[e.via] = (n.via[e.via] || 0) + 1;
            if (!(e.status >= 200 && e.status < 400)) n.fails++;
            n.routes[e.route] = (n.routes[e.route] || 0) + 1;
          } else if (e.t === 'mx') mx.push({ at: b.at, build: b.build, raw: e.raw });
          else if (e.t === 'mxdiag') mxdiag.push({ at: b.at, build: b.build, raw: e.raw });
          else if (e.t === 'mark') marks.push({ at: b.at, build: b.build, device: b.device, route: e.route, action: e.action });
        }
        // Build 17: CPU per screen, idle vs in use (seconds-weighted).
        for (const [k, c] of Object.entries(b.cpu_split || {})) {
          const a = bump(cpus, k, () => ({ idle_cpu: 0, idle_s: 0, active_cpu: 0, active_s: 0 }));
          if (typeof c.idle_pct === 'number') { a.idle_cpu += c.idle_pct * c.idle_s; a.idle_s += c.idle_s; }
          if (typeof c.active_pct === 'number') { a.active_cpu += c.active_pct * c.active_s; a.active_s += c.active_s; }
        }
        for (const h of b.hitches || []) {
          const k = h.route + ' · ' + h.kind;
          const a = bump(hitch, k, () => ({ frames: 0, dropped: 0, hitches: 0, hitch_ms: 0, dur_ms: 0, worst_ms: 0, hz: 0 }));
          a.frames += h.frames; a.dropped += h.dropped; a.hitches += h.hitches || 0; a.hitch_ms += h.hitch_ms; a.dur_ms += h.dur_ms;
          a.worst_ms = Math.max(a.worst_ms, h.worst_ms); a.hz = Math.max(a.hz, h.hz);
        }
        for (const [k, s] of Object.entries(b.spans || {})) {
          const a = bump(span, k, () => ({ n: 0, ms: 0, max: 0, main_n: 0, main_ms: 0, over16: 0, evals: 0 }));
          a.n += s.n; a.ms += s.ms; a.max = Math.max(a.max, s.max); a.main_n += s.main_n; a.main_ms += s.main_ms; a.over16 += s.over16; a.evals += s.evals || 0;
        }
      }
    }
    const routes = Object.entries(nav).map(([route, n]) => ({ route, n: n.n, content_p50: pct(n.content, 0.5), content_p90: pct(n.content, 0.9), content_max: n.content.length ? Math.max(...n.content) : null,
      frame_p50: pct(n.frame, 0.5), frame_p90: pct(n.frame, 0.9), appear_p50: pct(n.appear, 0.5), timeouts: n.timeouts, from: n.from }))
      .sort((a, b) => (b.content_p90 ?? 0) - (a.content_p90 ?? 0));
    const hangs = Object.entries(hang).map(([route, h]) => ({ route, n: h.n, total_ms: h.total, max_ms: h.max, over250: h.over250, over1s: h.over1s, actions: h.actions })).sort((a, b) => b.total_ms - a.total_ms);
    const hitches = Object.entries(hitch).map(([k, h]) => ({ screen: k, ...h, dropped_pct: h.frames ? r1(h.dropped / (h.frames + h.dropped) * 100) : 0, hitch_ms_per_s: h.dur_ms ? r1(h.hitch_ms / (h.dur_ms / 1000)) : 0 }))
      .sort((a, b) => b.hitch_ms - a.hitch_ms);
    const requests = Object.entries(net).map(([k, n]) => ({ url: k, n: n.n, p50: pct(n.ms, 0.5), p90: pct(n.ms, 0.9), max: Math.max(...n.ms), kb: Math.round(n.bytes / 1024), via: n.via, fails: n.fails, routes: n.routes }))
      .sort((a, b) => (b.p90 * Math.log2(1 + b.n)) - (a.p90 * Math.log2(1 + a.n)));
    const spans = Object.entries(span).map(([k, s]) => ({ name: k, n: s.n, avg_ms: s.n ? r1(s.ms / s.n) : 0, max_ms: r1(s.max), total_ms: Math.round(s.ms), main_ms: Math.round(s.main_ms), main_pct: s.ms ? Math.round(s.main_ms / s.ms * 100) : 0, over16: s.over16, evals: s.evals }))
      .sort((a, b) => b.main_ms - a.main_ms);
    for (const d of Object.values(devices)) { d.cpu_p50 = pct(d.cpu, 0.5); d.cpu_p90 = pct(d.cpu, 0.9); delete d.cpu; }
    hangList.sort((a, b) => b.ms - a.ms);
    const cpu = Object.entries(cpus).map(([screen, a]) => ({ screen, idle_pct: a.idle_s ? r1(a.idle_cpu / a.idle_s) : null, idle_s: a.idle_s,
      active_pct: a.active_s ? r1(a.active_cpu / a.active_s) : null, active_s: a.active_s })).sort((a, b) => (b.idle_s + b.active_s) - (a.idle_s + a.active_s));
    return { since: new Date(since).toISOString(), batches, devices, routes: routes.slice(0, top), hangs: hangs.slice(0, top), worst_hangs: hangList.slice(0, Math.min(top, 15)),
      hitches: hitches.slice(0, top), requests: requests.slice(0, top), spans: spans.slice(0, top), metrickit: mx.slice(-3), diagnostics: mxdiag.slice(-5), marks: marks.slice(-10), cpu: cpu.slice(0, top) };
  }

  const routes = {
    'POST /perf': async (req, res) => {
      const ip = req.headers['x-real-ip'] || req.socket.remoteAddress;
      if (allow && !allow('perf:' + ip, 60, 600e3)) return send(res, 429, { error: 'rate limited' });
      let b; try { b = JSON.parse(await readBody(req)); } catch { return send(res, 400, { error: 'bad body' }); }
      if (!b || typeof b !== 'object' || !Array.isArray(b.events || [])) return send(res, 400, { error: 'bad body' });
      const rec = { at: new Date().toISOString(), ...b };
      const f = path.join(dir, safeId(b.device) + '.jsonl');
      try { fs.appendFileSync(f, JSON.stringify(rec) + '\n'); capFile(f); if (Math.random() < 0.05) capDir(); }
      catch (e) { return send(res, 500, { error: 'store' }); }
      const ev = (b.events || []).length;
      if ((b.events || []).some((e) => e.t === 'mark' || e.t === 'mx' || e.t === 'mxdiag') || Math.random() < 0.02) log('perf', b.build, b.model, 'events', ev);
      send(res, 200, { ok: true, events: ev });
    },
    'GET /perf/summary': (req, res, url) => {
      const k = process.env.PERF_KEY || process.env.CRASH_KEY;
      const loopback = !req.headers['x-real-ip'] && !req.headers['x-forwarded-for'];
      if (!loopback && !(k && url.searchParams.get('k') === k)) return send(res, 404, { error: 'not found' });
      try {
        const top = Math.max(5, Math.min(100, Number(url.searchParams.get('top')) || 25));
        send(res, 200, summary(parseSince(url.searchParams.get('since')), url.searchParams.get('device'), top));
      } catch (e) { send(res, 500, { error: e.message }); }
    },
  };
  return { routes, summary };
}

module.exports = { make };
