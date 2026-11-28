'use strict';
// i20 relay — zero-dependency Node 20 service.
//  • polls the public scoreboard feed ONCE centrally (≈1.5 s for leagues with live games, 30 s otherwise)
//  • diffs every event and pushes {type:"changed"} over Server-Sent Events to open apps (near-instant foreground updates)
//  • optional APNs: Live Activity push-to-update + goal alerts (disabled until APNS_* env vars are set)
//  • anonymous "Who will win?" votes (one per device), watch-party emoji reactions
//  • match-centre proxy (ratings, xG, shot map, momentum, unavailable players) with caching + rate limit
// Binds to 127.0.0.1 by default; expose through nginx.

const http = require('http');
const http2 = require('http2');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { URL } = require('url');

const PORT = parseInt(process.env.PORT || '8787', 10);
const HOST = process.env.HOST || '127.0.0.1';
const DATA = process.env.DATA_DIR || path.join(__dirname, 'data');
const LIVE_MS = parseInt(process.env.LIVE_POLL_MS || '1500', 10);
const IDLE_MS = parseInt(process.env.IDLE_POLL_MS || '30000', 10);
const DEFAULT_LEAGUES = (process.env.DEFAULT_LEAGUES || 'soccer/eng.1,soccer/esp.1,soccer/uefa.champions,soccer/ksa.1,basketball/nba,football/nfl,hockey/nhl').split(',').filter(Boolean);
const UA = 'i20-relay/1.0';   // scoreboard feed rejects some browser-like UAs
const UA_MC = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';
const SITE = 'https://site.api.espn.com/apis/site/v2/sports';
fs.mkdirSync(DATA, { recursive: true });

const log = (...a) => console.log(new Date().toISOString(), ...a);

// ---------------------------------------------------------------- tiny JSON store
function store(name, init) {
  const file = path.join(DATA, name + '.json');
  let v = init;
  try { v = JSON.parse(fs.readFileSync(file, 'utf8')); } catch {}
  let t = null;
  return {
    get: () => v,
    save() { clearTimeout(t); t = setTimeout(() => fs.writeFile(file + '.tmp', JSON.stringify(v), () => fs.rename(file + '.tmp', file, () => {})), 500); },
  };
}
const votes = store('votes', {});            // game -> { device: pick }
const tokens = store('tokens', { activities: {}, devices: {} });

// ---------------------------------------------------------------- HTTP helpers
async function fetchJSON(url, timeoutMs = 8000, ua = UA) {
  const ac = new AbortController();
  const to = setTimeout(() => ac.abort(), timeoutMs);
  try {
    const r = await fetch(url, { headers: { 'User-Agent': ua, Accept: 'application/json' }, signal: ac.signal });
    if (!r.ok) { const e = new Error('HTTP ' + r.status); e.status = r.status; throw e; }
    return await r.json();
  } finally { clearTimeout(to); }
}
function send(res, code, obj, extra = {}) {
  const body = JSON.stringify(obj);
  res.writeHead(code, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...extra });
  res.end(body);
}
function readBody(req, limit = 16 * 1024) {
  return new Promise((resolve) => {
    let b = '';
    req.on('data', (c) => { b += c; if (b.length > limit) req.destroy(); });
    req.on('end', () => { try { resolve(JSON.parse(b || '{}')); } catch { resolve({}); } });
  });
}
const rate = new Map(); // key -> [timestamps]
function allow(key, n, perMs) {
  const now = Date.now(); const a = (rate.get(key) || []).filter((t) => now - t < perMs);
  if (a.length >= n) { rate.set(key, a); return false; }
  a.push(now); rate.set(key, a); return true;
}
const clean = (s, max = 80) => String(s || '').replace(/[^\w\-:.\/#,+ ]/g, '').slice(0, max);

// ---------------------------------------------------------------- SSE clients
const clients = new Set(); // { res, leagues:Set, party }
function broadcast(msg, filter) {
  const line = 'data: ' + JSON.stringify(msg) + '\n\n';
  for (const c of clients) if (!filter || filter(c)) c.res.write(line);
}
setInterval(() => { for (const c of clients) c.res.write(': ping\n\n'); }, 20000);

// ---------------------------------------------------------------- central poller
const leagueState = new Map(); // league -> { snap: Map(eventId -> sig), live, next, failures }
function wantedLeagues() {
  const s = new Set(DEFAULT_LEAGUES);
  for (const c of clients) for (const l of c.leagues) s.add(l);
  for (const t of Object.values(tokens.get().activities)) s.add(t.league);
  return [...s].filter((l) => /^[a-z]+\/[a-z0-9.\-]+$/.test(l)).slice(0, 60);
}
function sig(e) {
  const c = e.competitions?.[0] || {};
  const st = c.status || e.status || {};
  return JSON.stringify([st.type?.state, st.displayClock, st.period, (c.competitors || []).map((x) => x.score?.displayValue ?? x.score)]);
}
function scoreOf(e) { return (e.competitions?.[0]?.competitors || []).map((x) => parseInt(x.score?.displayValue ?? x.score ?? '0', 10) || 0); }

async function pollLeague(league) {
  const st = leagueState.get(league) || { snap: new Map(), live: false, next: 0, failures: 0 };
  leagueState.set(league, st);
  if (Date.now() < st.next) return;
  try {
    const d = new Date(); const day = d.toISOString().slice(0, 10).replace(/-/g, '');
    const j = await fetchJSON(`${SITE}/${league}/scoreboard?dates=${day}&limit=300`);
    const changed = []; let live = false;
    for (const e of j.events || []) {
      const s = sig(e); const prev = st.snap.get(e.id);
      if ((e.competitions?.[0]?.status || e.status)?.type?.state === 'in') live = true;
      if (prev && prev.sig !== s) {
        changed.push(e.id);
        const before = prev.score, after = scoreOf(e);
        if (after.some((v, i) => v > (before[i] || 0))) onGoal(league, e, before, after);
        onActivityUpdate(league, e);
      }
      st.snap.set(e.id, { sig: s, score: scoreOf(e) });
    }
    if (changed.length) broadcast({ type: 'changed', league, eventIds: changed }, (c) => c.leagues.has(league));
    st.live = live; st.failures = 0;
    st.next = Date.now() + (live ? LIVE_MS : IDLE_MS);
  } catch (err) {
    st.failures++;
    const back = Math.min(60000, (st.live ? LIVE_MS : IDLE_MS) * 2 ** Math.min(st.failures, 5)) * (err.status === 429 ? 4 : 1);
    st.next = Date.now() + back;
    log('poll', league, err.message, 'backoff', back);
  }
}
async function loop() {
  for (;;) {
    const ls = wantedLeagues();
    await Promise.all(ls.map(pollLeague));
    await new Promise((r) => setTimeout(r, 250 + Math.random() * 250));
  }
}

// ---------------------------------------------------------------- APNs (optional)
const APNS = {
  keyP8: process.env.APNS_KEY_P8 ? process.env.APNS_KEY_P8.replace(/\\n/g, '\n') : (process.env.APNS_KEY_FILE && fs.existsSync(process.env.APNS_KEY_FILE) ? fs.readFileSync(process.env.APNS_KEY_FILE, 'utf8') : ''),
  keyId: process.env.APNS_KEY_ID || '',
  teamId: process.env.APNS_TEAM_ID || '',
  topic: process.env.APNS_TOPIC || 'com.i20i.sport',
  host: process.env.APNS_ENV === 'development' ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com',
};
const apnsEnabled = () => !!(APNS.keyP8 && APNS.keyId && APNS.teamId);
let jwtCache = { tok: '', at: 0 };
function apnsJWT() {
  if (jwtCache.tok && Date.now() - jwtCache.at < 50 * 60 * 1000) return jwtCache.tok;
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const head = b64({ alg: 'ES256', kid: APNS.keyId }), claims = b64({ iss: APNS.teamId, iat: Math.floor(Date.now() / 1000) });
  const sigv = crypto.sign('sha256', Buffer.from(head + '.' + claims), { key: APNS.keyP8, dsaEncoding: 'ieee-p1363' }).toString('base64url');
  jwtCache = { tok: `${head}.${claims}.${sigv}`, at: Date.now() };
  return jwtCache.tok;
}
let apnsSession = null;
function apnsPush(token, payload, headers) {
  if (!apnsEnabled()) return;
  if (!apnsSession || apnsSession.closed || apnsSession.destroyed) apnsSession = http2.connect(APNS.host);
  const req = apnsSession.request({ ':method': 'POST', ':path': '/3/device/' + token, authorization: 'bearer ' + apnsJWT(), ...headers });
  req.on('response', (h) => { if (h[':status'] !== 200) log('apns', h[':status']); });
  req.on('error', (e) => log('apns err', e.message));
  req.end(JSON.stringify(payload));
}
function onGoal(league, e, before, after) {
  const c = e.competitions?.[0]; if (!c) return;
  const teams = (c.competitors || []).map((x) => league + '#' + (x.id || x.team?.id));
  const text = (c.competitors || []).map((x) => `${x.team?.abbreviation || ''} ${x.score?.displayValue ?? x.score}`).join(' – ');
  broadcast({ type: 'goal', league, eventId: e.id, text }, (cl) => cl.leagues.has(league));
  for (const [tok, d] of Object.entries(tokens.get().devices)) {
    if (!d.teams.some((t) => teams.includes(t))) continue;
    apnsPush(tok, { aps: { alert: { title: '⚽', body: text }, sound: 'default', 'thread-id': e.id }, url: `i20sport://game?league=${league}&event=${e.id}` },
      { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': '10' });
  }
}
const laLast = new Map(); // token -> { at, score }
function onActivityUpdate(league, e) {
  if (!apnsEnabled()) return;
  const c = e.competitions?.[0]; const st = c?.status || e.status || {};
  const comp = c?.competitors || [];
  const away = comp.find((x) => x.homeAway === 'away') || comp[0] || {}, home = comp.find((x) => x.homeAway === 'home') || comp[1] || {};
  const REF = 978307200; // Apple reference date (ContentState dates are seconds since 2001-01-01)
  const state = st.type?.state, name = st.type?.name || '';
  const soccer = league.startsWith('soccer/');
  const running = soccer && state === 'in' && !/HALFTIME|END_PERIOD|FINAL|DELAY/.test(name) && typeof st.clock === 'number' && st.clock > 0;
  const lp = c?.situation?.lastPlay;
  const content = { awayScore: String(away.score?.displayValue ?? away.score ?? ''), homeScore: String(home.score?.displayValue ?? home.score ?? ''),
    status: st.type?.shortDetail || '', isLive: state === 'in', isFinal: state === 'post', lastPlay: lp?.text || null,
    lastPlayTeamIsHome: lp?.team?.id ? String(lp.team.id) === String(home.id || home.team?.id) : null, hidden: false,
    updatedAt: Date.now() / 1000 - REF };
  if (running) content.clockAnchor = Date.now() / 1000 - REF - st.clock;
  const scoreKey = content.awayScore + '-' + content.homeScore;
  for (const [tok, a] of Object.entries(tokens.get().activities)) {
    if (a.league !== league || a.eventId !== e.id) continue;
    const prev = laLast.get(tok) || { at: 0, score: '' };
    const scored = prev.score !== scoreKey;
    // Score changes and the final whistle go out at once (priority 10); clock/status refreshes at most
    // every 20 s at priority 5, so the Live Activity budget is never exhausted.
    if (!scored && !content.isFinal && Date.now() - prev.at < 20000) continue;
    laLast.set(tok, { at: Date.now(), score: scoreKey });
    const aps = { timestamp: Math.floor(Date.now() / 1000), event: content.isFinal ? 'end' : 'update', 'content-state': content,
      'stale-date': Math.floor(Date.now() / 1000) + 15 * 60 };
    if (content.isFinal) aps['dismissal-date'] = Math.floor(Date.now() / 1000) + 30 * 60;
    apnsPush(tok, { aps }, { 'apns-topic': APNS.topic + '.push-type.liveactivity', 'apns-push-type': 'liveactivity',
      'apns-priority': (scored || content.isFinal) ? '10' : '5', 'apns-expiration': String(Math.floor(Date.now() / 1000) + 600) });
    if (content.isFinal) { delete tokens.get().activities[tok]; laLast.delete(tok); }
  }
  tokens.save();
}

// ---------------------------------------------------------------- match-centre proxy (cached, rate-limited)
const FM = 'https://www.fotmob.com/api/data';
const cache = new Map(); // key -> { at, ttl, v }
async function cached(key, ttl, fn) {
  const c = cache.get(key); if (c && Date.now() - c.at < c.ttl) return c.v;
  if (!allow('upstream-mc', 3, 1000)) { if (c) return c.v; const e = new Error('busy'); e.status = 503; throw e; }
  const v = await fn(); cache.set(key, { at: Date.now(), ttl, v });
  if (cache.size > 2000) cache.delete(cache.keys().next().value);
  return v;
}
const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/\b(fc|cf|afc|sc|ac|club|de|the)\b/g, '').replace(/[^a-z0-9]/g, '');
function sim(a, b) { a = norm(a); b = norm(b); if (!a || !b) return 0; if (a === b) return 1; if (a.includes(b) || b.includes(a)) return 0.85; let m = 0; for (let i = 0; i < Math.min(a.length, b.length); i++) if (a[i] === b[i]) m++; return m / Math.max(a.length, b.length); }
async function findMatch(date, home, away) {
  const d = await cached('day:' + date, 120000, () => fetchJSON(`${FM}/matches?date=${date}`, 8000, UA_MC));
  let best = null, score = 0;
  for (const l of d.leagues || []) for (const m of l.matches || []) {
    const s = sim(m.home?.name, home) + sim(m.away?.name, away);
    if (s > score) { score = s; best = m; }
  }
  return score >= 1.4 ? { matchId: String(best.id), score } : null;
}
function trimMatch(j) {
  const c = j.content || {}, mf = c.matchFacts || {}, lu = c.lineup || {};
  const side = (t) => t ? {
    id: t.id, name: t.name, rating: t.rating, formation: t.formation, lineupType: lu.lineupType,
    starters: (t.starters || []).map(pl), subs: (t.subs || []).map(pl),
    unavailable: (t.unavailable || []).map((p) => ({ id: p.id, name: p.name, number: p.shirtNumber, type: p.unavailability?.type, injury: p.unavailability?.injuryId || p.unavailability?.type, expectedReturn: p.unavailability?.expectedReturn })),
  } : null;
  function pl(p) { return { id: p.id, name: p.name, number: p.shirtNumber, rating: p.performance?.rating ?? null, x: p.verticalLayout?.x, y: p.verticalLayout?.y, potm: false,
    events: (p.performance?.events || []).map((e) => e.type), subs: (p.performance?.substitutionEvents || []).map((s) => ({ time: s.time, type: s.type })) }; }
  const top = (c.stats?.Periods?.All?.stats || []).find((s) => s.key === 'top_stats');
  return {
    potm: mf.playerOfTheMatch ? { id: mf.playerOfTheMatch.id, name: mf.playerOfTheMatch.name?.fullName, rating: mf.playerOfTheMatch.rating?.num } : null,
    momentum: (c.momentum?.main?.data || []).map((d) => [d.minute, d.value]),
    shots: (c.shotmap?.shots || []).map((s) => ({ teamId: s.teamId, player: s.playerName, playerId: s.playerId, x: s.x, y: s.y, min: s.min, xg: s.expectedGoals, type: s.eventType, onTarget: s.isOnTarget })),
    topStats: (top?.stats || []).map((s) => ({ key: s.key, title: s.title, home: String(s.stats?.[0] ?? ''), away: String(s.stats?.[1] ?? '') })),
    events: (mf.events?.events || []).map((e) => ({ type: e.type, time: e.time, isHome: e.isHome, player: e.nameStr || e.player?.name, playerId: e.playerId, card: e.card, homeScore: e.homeScore, awayScore: e.awayScore, assist: e.assistStr || null })),
    home: side(lu.homeTeam), away: side(lu.awayTeam),
    h2h: c.h2h?.summary || null,
  };
}

// ---------------------------------------------------------------- routes
const routes = {
  'GET /health': (req, res) => send(res, 200, { ok: true, clients: clients.size, leagues: [...leagueState.entries()].map(([l, s]) => ({ l, live: s.live, events: s.snap.size, failures: s.failures })), apns: apnsEnabled(), uptime: Math.round(process.uptime()) }),
  'GET /events': (req, res, url) => {
    const leagues = new Set(clean(url.searchParams.get('leagues'), 2000).split(',').filter(Boolean).slice(0, 60));
    const party = clean(url.searchParams.get('party'), 12).toUpperCase();
    res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' });
    res.write('retry: 3000\n\n');
    const c = { res, leagues, party }; clients.add(c);
    req.on('close', () => clients.delete(c));
  },
  'GET /vote': (req, res, url) => {
    const g = clean(url.searchParams.get('game')), dev = clean(url.searchParams.get('device'), 64);
    const v = votes.get()[g] || {}; const t = { away: 0, draw: 0, home: 0 };
    for (const p of Object.values(v)) if (t[p] !== undefined) t[p]++;
    send(res, 200, { ...t, mine: v[dev] || null });
  },
  'POST /vote': async (req, res) => {
    const b = await readBody(req); const g = clean(b.game), dev = clean(b.device, 64), pick = clean(b.pick, 5);
    if (!g || !dev || !['away', 'draw', 'home'].includes(pick)) return send(res, 400, { error: 'bad' });
    if (!allow('vote:' + dev, 30, 60000)) return send(res, 429, { error: 'slow down' });
    const all = votes.get(); all[g] = all[g] || {};
    if (!all[g][dev]) { all[g][dev] = pick; votes.save(); }          // one vote per device
    return routes['GET /vote'](req, res, new URL(`http://x/vote?game=${encodeURIComponent(g)}&device=${encodeURIComponent(dev)}`));
  },
  'POST /react': async (req, res) => {
    const b = await readBody(req); const party = clean(b.party, 12).toUpperCase(), dev = clean(b.device, 64);
    const emoji = String(b.emoji || '').slice(0, 8);
    if (!party || !/^\p{Extended_Pictographic}/u.test(emoji)) return send(res, 400, { error: 'bad' });
    if (!allow('react:' + dev, 5, 1000)) return send(res, 429, { error: 'slow down' });
    broadcast({ type: 'reaction', party, emoji }, (c) => c.party === party);
    send(res, 200, { ok: true });
  },
  'POST /register/activity': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad' });
    tokens.get().activities[tok] = { league: clean(b.league), eventId: clean(b.eventId, 20), at: Date.now() }; tokens.save();
    send(res, 200, { ok: true, apns: apnsEnabled() });
  },
  'POST /register/device': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad' });
    tokens.get().devices[tok] = { teams: (Array.isArray(b.teams) ? b.teams : []).map((t) => clean(t)).slice(0, 50), at: Date.now() }; tokens.save();
    send(res, 200, { ok: true, apns: apnsEnabled() });
  },
  'GET /mc/find': async (req, res, url) => {
    const date = clean(url.searchParams.get('date'), 8), home = clean(url.searchParams.get('home')), away = clean(url.searchParams.get('away'));
    if (!/^\d{8}$/.test(date)) return send(res, 400, { error: 'bad date' });
    try { const m = await findMatch(date, home, away); send(res, m ? 200 : 404, m || { error: 'not found' }); } catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
  'GET /mc/match': async (req, res, url) => {
    const id = clean(url.searchParams.get('id'), 12); const live = url.searchParams.get('live') === '1';
    if (!/^\d+$/.test(id)) return send(res, 400, { error: 'bad id' });
    try { const v = await cached('m:' + id, live ? 15000 : 600000, async () => trimMatch(await fetchJSON(`${FM}/matchDetails?matchId=${id}`, 8000, UA_MC))); send(res, 200, v); }
    catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
};

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://localhost');
  let p = url.pathname.replace(/^\/i20/, '') || '/';
  p = p.replace(/\/+$/, '') || '/';
  const h = routes[`${req.method} ${p}`];
  const ip = req.headers['x-real-ip'] || req.socket.remoteAddress;
  if (!allow('ip:' + ip, 120, 10000)) return send(res, 429, { error: 'rate limited' });
  if (!h) return send(res, 404, { error: 'not found' });
  try { await h(req, res, url); } catch (e) { log('route', p, e.message); if (!res.headersSent) send(res, 500, { error: 'internal' }); }
});

if (require.main === module) {
  server.listen(PORT, HOST, () => log(`i20 relay on ${HOST}:${PORT} · apns ${apnsEnabled() ? 'ON' : 'off'} · leagues ${DEFAULT_LEAGUES.length}`));
  loop();
}
module.exports = { server, trimMatch, findMatch, sim, sig };
