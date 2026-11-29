'use strict';
// Build 8 "Moments": one-tap preset reactions on key plays, preset chants, a live heat meter and the
// "Moment of the match" vote. No free text anywhere (only preset keys are accepted), one reaction per device
// per moment, everything rate-limited per device and per IP, and games older than 3 days are dropped.
//
//   GET  /m/state?game=<league:event>&device=     → reactions, mine, heat 0…100, chants, hottest, motm
//   POST /m/react {game, moment, label, r, device} (r = null clears)
//   POST /m/chant {game, chant, side, device}
//   POST /m/motm  {game, moment, device}

const REACTIONS = ['fire', 'goat', 'wow', 'clap', 'laugh', 'sad', 'angry', 'var'];
const CHANTS = ['vamos', 'yalla', 'defence', 'come_on', 'what_a_goal', 'referee', 'one_more', 'champions'];
const HEAT_WINDOW = 120000;

function make({ send, readBody, clean, allow, store }) {
  const db = store('moments', {});   // game -> { at, m: { id: { label, r: { device: key } } }, c: { key: n }, motm: { device: id }, recent: [ts] }
  const devOk = (d) => /^[A-Za-z0-9\-]{8,64}$/.test(d || '');
  const gameOk = (g) => /^[a-z\-]+\/[a-z0-9.\-]+:\d{1,14}$/.test(g || '');
  const momentOk = (m) => /^[A-Za-z0-9_\-:.]{1,40}$/.test(m || '');
  const labelClean = (s) => String(s || '').replace(/[^\p{L}\p{N} '’+.\-·:()]/gu, '').slice(0, 60);
  function game(g) {
    const all = db.get();
    if (!all[g]) all[g] = { at: Date.now(), m: {}, c: {}, motm: {}, recent: [] };
    all[g].at = Date.now();
    return all[g];
  }
  function prune() {
    const all = db.get(); const cut = Date.now() - 3 * 864e5; let n = 0;
    for (const [k, v] of Object.entries(all)) if ((v.at || 0) < cut) { delete all[k]; n++; }
    if (n) db.save();
  }
  setInterval(prune, 30 * 60000).unref?.();
  function bump(st) { const now = Date.now(); st.recent = (st.recent || []).filter((t) => now - t < HEAT_WINDOW); st.recent.push(now); if (st.recent.length > 2000) st.recent.splice(0, st.recent.length - 2000); }
  function heatOf(st) { const now = Date.now(); const n = (st.recent || []).filter((t) => now - t < HEAT_WINDOW).length; return Math.min(100, Math.round(100 * (1 - Math.exp(-n / 25)))); }
  function counts(m) { const c = {}; for (const r of Object.values(m.r || {})) c[r] = (c[r] || 0) + 1; return c; }
  function hottest(st) {
    let best = null, n = 0;
    for (const [id, m] of Object.entries(st.m || {})) { const t = Object.keys(m.r || {}).length; if (t > n) { n = t; best = { id, label: m.label || '', total: t }; } }
    return best;
  }
  function state(g, dev) {
    const st = db.get()[g];
    if (!st) return { reactions: {}, mine: {}, heat: 0, chants: {}, hottest: null, motm: { counts: {}, mine: null } };
    const reactions = {}, mine = {};
    for (const [id, m] of Object.entries(st.m || {})) { reactions[id] = counts(m); if (m.r?.[dev]) mine[id] = m.r[dev]; }
    const mc = {}; for (const id of Object.values(st.motm || {})) mc[id] = (mc[id] || 0) + 1;
    return { reactions, mine, heat: heatOf(st), chants: st.c || {}, hottest: hottest(st), motm: { counts: mc, mine: st.motm?.[dev] || null } };
  }
  const routes = {
    'GET /m/state': (req, res, url) => {
      const g = clean(url.searchParams.get('game'), 80), dev = clean(url.searchParams.get('device'), 64);
      if (!gameOk(g)) return send(res, 400, { error: 'bad' });
      send(res, 200, state(g, dev));
    },
    'POST /m/react': async (req, res) => {
      const b = await readBody(req); const g = clean(b.game, 80), dev = clean(b.device, 64), id = clean(b.moment, 40);
      const r = b.r === null ? null : clean(b.r, 10);
      if (!gameOk(g) || !devOk(dev) || !momentOk(id) || (r !== null && !REACTIONS.includes(r))) return send(res, 400, { error: 'bad' });
      if (!allow('mreact:' + dev, 12, 10000)) return send(res, 429, { error: 'slow down' });
      const st = game(g);
      const keys = Object.keys(st.m);
      if (!st.m[id] && keys.length >= 120) return send(res, 400, { error: 'too many moments' });
      st.m[id] = st.m[id] || { label: labelClean(b.label), r: {} };
      if (!st.m[id].label && b.label) st.m[id].label = labelClean(b.label);
      if (r === null) delete st.m[id].r[dev]; else { if (st.m[id].r[dev] !== r) bump(st); st.m[id].r[dev] = r; }
      db.save();
      send(res, 200, state(g, dev));
    },
    'POST /m/chant': async (req, res) => {
      const b = await readBody(req); const g = clean(b.game, 80), dev = clean(b.device, 64), k = clean(b.chant, 20);
      if (!gameOk(g) || !devOk(dev) || !CHANTS.includes(k)) return send(res, 400, { error: 'bad' });
      if (!allow('mchant:' + dev, 1, 4000)) return send(res, 429, { error: 'slow down' });
      const st = game(g); st.c[k] = (st.c[k] || 0) + 1; bump(st); db.save();
      send(res, 200, state(g, dev));
    },
    'POST /m/motm': async (req, res) => {
      const b = await readBody(req); const g = clean(b.game, 80), dev = clean(b.device, 64), id = clean(b.moment, 40);
      if (!gameOk(g) || !devOk(dev) || !momentOk(id)) return send(res, 400, { error: 'bad' });
      if (!allow('mmotm:' + dev, 6, 60000)) return send(res, 429, { error: 'slow down' });
      const st = game(g); if (!st.motm[dev]) { st.motm[dev] = id; db.save(); }   // one vote per device
      send(res, 200, state(g, dev));
    },
  };
  // Live Activity: the most-reacted moment of a game (shown once it has at least 3 reactions).
  function hotLabel(league, eventId) {
    const st = db.get()[league + ':' + eventId]; const h = st && hottest(st);
    return h && h.total >= 3 && h.label ? h.label : null;
  }
  return { routes, hotLabel, REACTIONS, CHANTS };
}

let inst = null;
module.exports = {
  routes(deps) { inst = make(deps); return inst.routes; },
  hotLabel(league, eventId) { return inst ? inst.hotLabel(league, eventId) : null; },
  make, REACTIONS, CHANTS,
};
