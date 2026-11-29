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
// Bell subscriptions keyed by push token: [{ scope: game|league|team, league, id, events:[sport.kind], until, at }]
const subsStore = store('subs', {});
const SCOPES = ['game', 'league', 'team'];
function cleanSub(x) {
  if (!x || !SCOPES.includes(x.scope)) return null;
  const league = clean(x.league, 40); const id = clean(x.id, 40);
  if (!/^[a-z]+\/[a-z0-9.\-]+$/.test(league) || !id) return null;
  const events = (Array.isArray(x.events) ? x.events : []).map((k) => clean(k, 30)).filter((k) => ALL_KINDS.includes(k)).slice(0, 20);
  const until = Number.isFinite(+x.until) && +x.until > 0 ? Math.min(+x.until, Date.now() + 30 * 864e5) : null;
  return { scope: x.scope, league, id, events, until, at: Date.now() };
}
const subKey = (x) => x.scope + '|' + x.league + '|' + x.id;
function pruneSubs() {
  const all = subsStore.get(); let changed = false;
  for (const [tok, list] of Object.entries(all)) {
    const keep = list.filter((x) => !(x.until && x.until < Date.now()));
    if (keep.length !== list.length) { changed = true; if (keep.length) all[tok] = keep; else delete all[tok]; }
  }
  if (changed) subsStore.save();
}
setInterval(pruneSubs, 10 * 60000);
// Per-game subscriptions end at full time / final / result.
function endGameSubs(league, eventId) {
  const all = subsStore.get(); let changed = false;
  for (const [tok, list] of Object.entries(all)) {
    const keep = list.filter((x) => !(x.scope === 'game' && x.league === league && x.id === String(eventId)));
    if (keep.length !== list.length) { changed = true; if (keep.length) all[tok] = keep; else delete all[tok]; }
  }
  if (changed) subsStore.save();
}
// The most specific matching subscription decides (game > team > league); null = none matches.
function subFor(list, league, eventId, teams) {
  if (!list || !list.length) return null;
  const now = Date.now();
  const live = list.filter((x) => x.league === league && !(x.until && x.until < now));
  return live.find((x) => x.scope === 'game' && x.id === String(eventId))
    || live.find((x) => x.scope === 'team' && teams.includes(league + '#' + x.id))
    || live.find((x) => x.scope === 'league') || null;
}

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
  for (const d of Object.values(tokens.get().devices)) { for (const l of d.leagues || []) s.add(l); for (const t of d.teams || []) s.add(String(t).split('#')[0]); }
  for (const list of Object.values(subsStore.get())) for (const x of list) s.add(x.league);
  return [...s].filter((l) => /^[a-z]+\/[a-z0-9.\-]+$/.test(l)).slice(0, 60);
}
// A "unit" is what one alert is about: the game (team sports) or each bout / race session / tennis match.
const INDIVIDUAL = /^(tennis|racing|mma|boxing)\//;
function unitsOf(league, e) {
  const comps = e.competitions || (e.groupings || []).flatMap((g) => g.competitions || []);
  if (!INDIVIDUAL.test(league)) return comps[0] ? [{ id: e.id, e, c: comps[0] }] : [];
  return comps.map((c) => ({ id: e.id + ':' + c.id, e, c }));
}
const num = (x) => parseInt(x?.score?.displayValue ?? x?.score ?? '0', 10) || 0;
function snapOf(u) {
  const c = u.c || {}; const st = c.status || u.e.status || {}; const comp = c.competitors || [];
  const lp = c.situation?.lastPlay || null;
  return {
    state: st.type?.state, name: st.type?.name || '', period: st.period || 0, clock: typeof st.clock === 'number' ? st.clock : null,
    score: comp.map(num), ids: comp.map((x) => String(x.id || x.team?.id || '')),
    sets: comp.map((x) => (x.linescores || []).length),
    leader: (comp.find((x) => x.order === 1) || {}).id || null,
    reds: (c.details || []).filter((d) => d.redCard).length,
    vars: (c.details || []).filter((d) => /VAR|offside/i.test(d.type?.text || '')).length,
    lpId: lp?.id || null, lpType: lp?.type?.text || '', lpText: lp?.text || '',
    winner: (comp.find((x) => x.winner) || {}).id || null,
  };
}
// Signature of what the app shows. The running clock is NOT part of it (apps tick soccer minutes locally),
// so a live game only triggers a refresh when something real happens: score, period, status, a new play.
function sigOf(n) { return JSON.stringify([n.state, n.name, n.period, n.score, n.lpId, n.reds, n.vars, n.sets, n.leader, n.winner]); }
function sig(e) { const u = unitsOf('x/x', e)[0]; return u ? sigOf(snapOf(u)) : ''; }

// Event catalogue. Only kinds the free scoreboard reports reliably are produced (see README).
const KINDS = {
  soccer: ['goal', 'red', 'var', 'kickoff', 'halftime', 'fulltime'],
  basketball: ['start', 'lead', 'close', 'final'],
  football: ['td', 'fg', 'turnover', 'final'],
  hockey: ['goal', 'final'],
  baseball: ['hr', 'close', 'final'],
  tennis: ['match'],
  racing: ['start', 'finish'],
  mma: ['start', 'result'],
  boxing: ['start', 'result'],
};
const ALL_KINDS = Object.entries(KINDS).flatMap(([sp, ks]) => ks.map((k) => sp + '.' + k));
const DEFAULT_OFF = new Set(['soccer.halftime', 'basketball.lead']);
const DEFAULT_KINDS = ALL_KINDS.filter((k) => !DEFAULT_OFF.has(k));
const sportOf = (league) => league.split('/')[0];

function unitEvents(sport, p, n, flags) {
  const out = [];
  const up = n.score.map((v, i) => v - (p.score[i] || 0));
  const scored = up.findIndex((d) => d > 0);
  const started = p.state === 'pre' && n.state === 'in';
  const ended = p.state === 'in' && n.state === 'post';
  const diff = Math.abs((n.score[0] || 0) - (n.score[1] || 0));
  switch (sport) {
    case 'soccer':
      if (started) out.push(['kickoff']);
      if (scored >= 0) out.push(['goal', scored]);
      if (n.reds > p.reds) out.push(['red']);
      if (n.vars > p.vars) out.push(['var']);
      if (/HALFTIME/.test(n.name) && !/HALFTIME/.test(p.name)) out.push(['halftime']);
      if (ended) out.push(['fulltime']);
      break;
    case 'basketball': {
      if (started) out.push(['start']);
      const lead = (s) => (s[0] > s[1] ? 0 : s[1] > s[0] ? 1 : -1);
      if (n.state === 'in' && lead(p.score) >= 0 && lead(n.score) >= 0 && lead(p.score) !== lead(n.score)) out.push(['lead', lead(n.score)]);
      if (n.state === 'in' && n.period >= 4 && n.clock !== null && n.clock <= 300 && diff <= 5 && !flags.close) { flags.close = true; out.push(['close']); }
      if (ended) out.push(['final']);
      break;
    }
    case 'football':
      if (scored >= 0 && up[scored] >= 6) out.push(['td', scored]);
      else if (scored >= 0 && up[scored] === 3) out.push(['fg', scored]);
      if (n.lpId && n.lpId !== p.lpId && /interception|fumble recovery \(opponent\)|fumble return|blocked punt|blocked field goal/i.test(n.lpType + ' ' + n.lpText)) out.push(['turnover']);
      if (ended) out.push(['final']);
      break;
    case 'hockey':
      if (scored >= 0 && n.state === 'in') out.push(['goal', scored]);
      if (ended) out.push(['final']);
      break;
    case 'baseball':
      if (scored >= 0 && /homer|home run|grand slam/i.test(n.lpText)) out.push(['hr', scored]);
      if (n.state === 'in' && n.period >= 8 && diff <= 1 && !flags.close) { flags.close = true; out.push(['close']); }
      if (ended) out.push(['final']);
      break;
    case 'tennis':
      if (ended && n.winner) out.push(['match']);
      break;
    case 'racing':
      if (started) out.push(['start']);
      if (ended) out.push(['finish']);
      break;
    case 'mma': case 'boxing':
      if (started) out.push(['start']);
      if (p.state !== 'post' && n.state === 'post' && n.winner) out.push(['result']);
      break;
  }
  return out;
}
// kept for tests of the soccer rules
function matchEvents(prev, now) { return unitEvents('soccer', { ...prev, score: prev.score }, now, {}).map((x) => x[0] === 'var' ? 'var' : x[0]); }

async function pollLeague(league) {
  const st = leagueState.get(league) || { snap: new Map(), live: false, next: 0, failures: 0 };
  leagueState.set(league, st);
  if (Date.now() < st.next) return;
  try {
    const d = new Date(); const day = d.toISOString().slice(0, 10).replace(/-/g, '');
    const j = await fetchJSON(`${SITE}/${league}/scoreboard?dates=${day}&limit=300`);
    const changed = new Set(); let live = false;
    for (const e of j.events || []) {
      for (const u of unitsOf(league, e)) {
        const prev = st.snap.get(u.id);
        const now = snapOf(u); now.sig = sigOf(now); now.flags = prev?.flags || {};
        if (now.state === 'in') live = true;
        if (prev && prev.sig !== now.sig) {
          changed.add(e.id);
          for (const [kind, side] of unitEvents(sportOf(league), prev, now, now.flags)) onMatchEvent(league, u, kind, side);
          if (prev.state === 'in' && now.state === 'post' && !INDIVIDUAL.test(league)) endGameSubs(league, e.id);
          if (!INDIVIDUAL.test(league)) onActivityUpdate(league, e);
        }
        st.snap.set(u.id, now);
      }
    }
    if (changed.size) broadcast({ type: 'changed', league, eventIds: [...changed] }, (c) => c.leagues.has(league));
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
  let body = '';
  req.on('data', (c) => { body += c; });
  req.on('response', (h) => {
    const code = h[':status'];
    if (code === 200) return;
    req.on('end', () => {
      log('apns', code, body.slice(0, 120));
      // Uninstalled app / stale token: forget it so we never push to it again.
      if (code === 410 || /BadDeviceToken|Unregistered/.test(body)) { delete tokens.get().devices[token]; delete tokens.get().activities[token]; tokens.save(); if (subsStore.get()[token]) { delete subsStore.get()[token]; subsStore.save(); } }
    });
  });
  req.on('error', (e) => log('apns err', e.message));
  req.end(JSON.stringify(payload));
}
// Match events → SSE for open apps + APNs alerts. Each kind has a default i20 sound; the user can pick another
// per event in Settings (sent at registration as `sounds`). Quiet hours are honoured here, in the user's time zone.
const SOUNDS = ['i20_goal.caf', 'i20_red.caf', 'i20_var.caf', 'i20_kickoff.caf', 'i20_half.caf', 'i20_full.caf',
  'i20_chime.caf', 'i20_bell.caf', 'i20_ping.caf', 'i20_pop.caf', 'i20_rise.caf', 'i20_crowd.caf', 'i20_drum.caf', 'i20_airhorn.caf', 'i20_swish.caf', 'i20_alert.caf'];
const DEFAULT_SOUND = {
  'soccer.goal': 'i20_goal.caf', 'soccer.red': 'i20_red.caf', 'soccer.var': 'i20_var.caf', 'soccer.kickoff': 'i20_kickoff.caf', 'soccer.halftime': 'i20_half.caf', 'soccer.fulltime': 'i20_full.caf',
  'basketball.start': 'i20_kickoff.caf', 'basketball.lead': 'i20_var.caf', 'basketball.close': 'i20_red.caf', 'basketball.final': 'i20_full.caf',
  'football.td': 'i20_goal.caf', 'football.fg': 'i20_var.caf', 'football.turnover': 'i20_red.caf', 'football.final': 'i20_full.caf',
  'hockey.goal': 'i20_goal.caf', 'hockey.final': 'i20_full.caf',
  'baseball.hr': 'i20_goal.caf', 'baseball.close': 'i20_red.caf', 'baseball.final': 'i20_full.caf',
  'tennis.match': 'i20_full.caf', 'racing.start': 'i20_kickoff.caf', 'racing.finish': 'i20_full.caf',
  'mma.start': 'i20_kickoff.caf', 'mma.result': 'i20_full.caf', 'boxing.start': 'i20_kickoff.caf', 'boxing.result': 'i20_full.caf',
};
const TITLE = {
  en: { goal: 'GOAL', red: 'RED CARD', var: 'VAR', kickoff: 'KICK-OFF', halftime: 'HALF-TIME', fulltime: 'FULL-TIME', start: 'UNDERWAY', lead: 'LEAD CHANGE',
    close: 'CLOSE GAME', final: 'FINAL', td: 'TOUCHDOWN', fg: 'FIELD GOAL', turnover: 'TURNOVER', hr: 'HOME RUN', match: 'MATCH WON', finish: 'FINISH', result: 'RESULT' },
  ar: { goal: 'هدف', red: 'بطاقة حمراء', var: 'فار', kickoff: 'انطلاق المباراة', halftime: 'نهاية الشوط الأول', fulltime: 'نهاية المباراة', start: 'بدأت', lead: 'تغيّر المتقدّم',
    close: 'مباراة متقاربة', final: 'النهاية', td: 'تاتش داون', fg: 'فيلد غول', turnover: 'فقدان الكرة', hr: 'هوم رن', match: 'فوز بالمباراة', finish: 'خط النهاية', result: 'النتيجة' },
};
function nameOf(x) { return x?.team?.shortDisplayName || x?.team?.displayName || x?.athlete?.shortName || x?.athlete?.displayName || ''; }
function lastDetail(c, pred) { const d = (c.details || []).filter(pred); return d[d.length - 1]; }
function alertText(league, u, kind) {
  const c = u.c || {}; const comp = c.competitors || []; const sport = sportOf(league);
  const homeFirst = sport === 'soccer';
  const home = comp.find((x) => x.homeAway === 'home') || comp[0] || {}, away = comp.find((x) => x.homeAway === 'away') || comp[1] || {};
  const [l, r] = homeFirst ? [home, away] : [away, home];
  const sc = (x) => x.score?.displayValue ?? x.score ?? '';
  let line = INDIVIDUAL.test(league) ? (sport === 'racing' ? (u.e.shortName || u.e.name || '') + (c.type?.abbreviation ? ' · ' + c.type.abbreviation : '') : `${nameOf(comp[0])} vs ${nameOf(comp[1])}`)
    : `${nameOf(l)} ${sc(l)}–${sc(r)} ${nameOf(r)}`;
  let who = '';
  const clock = (d) => d?.clock?.displayValue;
  if (kind === 'goal' && sport === 'soccer') { const d = lastDetail(c, (x) => x.scoringPlay); if (d) who = [d.athletesInvolved?.[0]?.displayName, clock(d)].filter(Boolean).join(' '); }
  if (kind === 'red') { const d = lastDetail(c, (x) => x.redCard); if (d) who = [d.athletesInvolved?.[0]?.displayName, clock(d)].filter(Boolean).join(' '); }
  if (kind === 'var') { const d = lastDetail(c, (x) => /VAR|offside/i.test(x.type?.text || '')); if (d) who = [d.type?.text, clock(d)].filter(Boolean).join(' · '); }
  if (['td', 'fg', 'turnover', 'hr'].includes(kind)) who = c.situation?.lastPlay?.text || '';
  if (kind === 'match' || kind === 'result' || kind === 'finish') { const w = comp.find((x) => x.winner); if (w) who = nameOf(w) + (kind === 'finish' ? ' wins' : ' wins'); }
  if (kind === 'close') who = c.status?.type?.shortDetail || '';
  return { line, who: String(who).slice(0, 160) };
}
function inQuiet(d) {
  const q = d.quiet; if (!q || typeof q.start !== 'number' || typeof q.end !== 'number' || q.start === q.end) return false;
  const now = new Date(Date.now() + (q.tz || 0) * 60000); const m = now.getUTCHours() * 60 + now.getUTCMinutes();
  return q.start < q.end ? (m >= q.start && m < q.end) : (m >= q.start || m < q.end);
}
const sentAlerts = new Map(); // dedupe "unit:kind:state" for 10 min
function onMatchEvent(league, u, kind) {
  const c = u.c || {}; const e = u.e; const sport = sportOf(league); const key = sport + '.' + kind;
  const snap = snapOf(u);
  const dk = `${u.id}:${kind}:${snap.score.join('-')}:${snap.reds}:${snap.vars}:${snap.lpId}`;
  if (sentAlerts.has(dk)) return;
  sentAlerts.set(dk, Date.now());
  for (const [k, t] of sentAlerts) if (Date.now() - t > 600000) sentAlerts.delete(k);
  const { line, who } = alertText(league, u, kind);
  // `kind` keeps the soccer names the app already understands (goal, red, var…); `key` is the full sport.kind.
  broadcast({ type: 'event', kind, key, league, eventId: e.id, text: line, who }, (cl) => cl.leagues.has(league));
  const teams = (c.competitors || []).map((x) => league + '#' + (x.id || x.team?.id));
  const devices = tokens.get().devices, allSubs = subsStore.get();
  const toks = new Set([...Object.keys(devices), ...Object.keys(allSubs)]);
  for (const tok of toks) {
    const d = devices[tok] || { teams: [], leagues: [], master: true };
    if (d.master === false) continue;
    const sub = subFor(allSubs[tok], league, e.id, teams);
    let kinds;
    if (sub) kinds = sub.events;
    else {
      if (!devices[tok]) continue;
      const inLeague = (d.leagues || []).includes(league);
      const muted = d.muted || [];
      const myTeams = (d.teams || []).filter((t) => !muted.includes(t));
      const follows = INDIVIDUAL.test(league) ? inLeague : (myTeams.some((t) => teams.includes(t)) || (d.onlyTeams === false && inLeague));
      if (!follows) continue;
      kinds = Array.isArray(d.events) ? d.events : DEFAULT_KINDS;
    }
    if (!kinds.includes(key) && !(sport === 'soccer' && kinds.includes(kind))) continue;
    if (inQuiet(d)) continue;
    const lang = d.lang === 'ar' ? 'ar' : 'en';
    const title = `${TITLE[lang][kind] || kind.toUpperCase()} · ${line}`;
    const pick = d.sounds ? d.sounds[key] : undefined;
    const chosen = SOUNDS.includes(pick) ? pick : pick === 'default' ? 'default' : pick === 'none' ? undefined : (DEFAULT_SOUND[key] || 'default');
    apnsPush(tok, { aps: { alert: { title, body: who || line }, ...(chosen ? { sound: chosen } : {}), 'thread-id': e.id, 'interruption-level': ['goal', 'red', 'td', 'hr'].includes(kind) ? 'time-sensitive' : 'active' },
      kind, key, league, eventId: e.id }, { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': '10', 'apns-collapse-id': (u.id + kind).slice(0, 60) });
  }
  if (['fulltime', 'final', 'finish', 'result', 'match'].includes(kind) && !INDIVIDUAL.test(league)) endGameSubs(league, e.id);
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
function coachOf(c) { return c && c.name ? { id: c.id ? String(c.id) : null, name: c.name, age: c.age ?? null, country: c.countryName || null } : null; }
function squadOf(t) { return t ? { avgAge: typeof t.averageStarterAge === 'number' ? Math.round(t.averageStarterAge * 10) / 10 : null, value: typeof t.totalStarterMarketValue === 'number' ? t.totalStarterMarketValue : null } : null; }
function trimMatch(j) {
  const c = j.content || {}, mf = c.matchFacts || {}, lu = c.lineup || {};
  const side = (t) => t ? {
    id: t.id, name: t.name, rating: t.rating, formation: t.formation, lineupType: lu.lineupType,
    starters: (t.starters || []).map(pl), subs: (t.subs || []).map(pl),
    unavailable: (t.unavailable || []).map((p) => ({ id: p.id, name: p.name, number: p.shirtNumber, type: p.unavailability?.type, injury: p.unavailability?.injuryId || p.unavailability?.type, expectedReturn: p.unavailability?.expectedReturn })),
  } : null;
  function pl(p) { return { id: p.id, name: p.name, number: p.shirtNumber, rating: p.performance?.rating ?? null, x: p.verticalLayout?.x, y: p.verticalLayout?.y, potm: false,
    events: (p.performance?.events || []).map((e) => e.type), subs: (p.performance?.substitutionEvents || []).map((s) => ({ time: s.time, type: s.type })) }; }
  const groups = c.stats?.Periods?.All?.stats || [];
  const top = groups.find((s) => s.key === 'top_stats');
  const ib = mf.infoBox || {};
  const ref = ib.Referee || null;
  const rstat = (t) => (ref?.stats || []).find((x) => x.type === t) || null;
  const statRows = (g) => (g.stats || []).filter((x) => x.type !== 'title' && Array.isArray(x.stats)).map((x) => ({ key: x.key, title: x.title, home: String(x.stats?.[0] ?? ''), away: String(x.stats?.[1] ?? '') }));
  const form = (mf.teamForm || []).map((arr) => (arr || []).slice(0, 5).map((f) => f.resultString));
  const w = c.weather || null;
  return {
    potm: mf.playerOfTheMatch ? { id: mf.playerOfTheMatch.id, name: mf.playerOfTheMatch.name?.fullName, rating: mf.playerOfTheMatch.rating?.num } : null,
    momentum: (c.momentum?.main?.data || []).map((d) => [d.minute, d.value]),
    shots: (c.shotmap?.shots || []).map((s) => ({ teamId: s.teamId, player: s.playerName, playerId: s.playerId, x: s.x, y: s.y, min: s.min, xg: s.expectedGoals, type: s.eventType, onTarget: s.isOnTarget,
      added: s.minAdded ?? null, situation: s.situation || null, shotType: s.shotType || null, gy: s.goalCrossedY ?? null, gz: s.goalCrossedZ ?? null, own: !!s.isOwnGoal, period: s.period || null })),
    topStats: (top?.stats || []).map((s) => ({ key: s.key, title: s.title, home: String(s.stats?.[0] ?? ''), away: String(s.stats?.[1] ?? '') })),
    statGroups: groups.filter((g) => g.key !== 'top_stats').map((g) => ({ key: g.key, title: g.title, rows: statRows(g) })).filter((g) => g.rows.length),
    events: (mf.events?.events || []).map((e) => ({ type: e.type, time: e.time, added: e.overloadTime || null, isHome: e.isHome, player: e.nameStr || e.player?.name || null, playerId: e.playerId || e.player?.id || null,
      card: e.card || null, homeScore: e.homeScore, awayScore: e.awayScore, assist: e.assistStr || null,
      subIn: e.swap?.[0]?.name || null, subOut: e.swap?.[1]?.name || null, injured: e.injuredPlayerOut || false,
      var: e.VAR?.decision?.value?.[0] || null, half: e.halfStrShort || null, addedMin: e.minutesAddedInput || null, ownGoal: !!e.ownGoal, penalty: e.goalDescriptionKey === 'penalty' || /penalty/i.test(e.goalDescription || '') })),
    home: side(lu.homeTeam), away: side(lu.awayTeam),
    coaches: { home: lu.homeTeam?.coach?.name || null, away: lu.awayTeam?.coach?.name || null },
    coachInfo: { home: coachOf(lu.homeTeam?.coach), away: coachOf(lu.awayTeam?.coach) },
    squadInfo: { home: squadOf(lu.homeTeam), away: squadOf(lu.awayTeam) },
    hasVideo: !!(mf.highlights && /youtube\.com\/watch\?v=/.test(mf.highlights.url || '')),
    h2h: c.h2h?.summary || null,
    h2hMatches: (c.h2h?.matches || []).filter((m) => m.status?.finished).slice(0, 5).map((m) => ({ utc: fmDate(m.status?.utcTime || m.time?.utcTime), home: m.home?.name, away: m.away?.name, score: m.status?.scoreStr || '', league: m.league?.name })),
    form,
    info: {
      venue: ib.Stadium?.name || null, city: ib.Stadium?.city || null, capacity: ib.Stadium?.capacity || null, attendance: ib.Attendance || null,
      country: ib.Stadium?.country || null, surface: ib.Stadium?.surface || null, lat: ib.Stadium?.lat ?? null, lon: ib.Stadium?.long ?? null,
      kickoff: fmDate(ib['Match Date']?.utcTime), round: ib.Tournament?.round || null,
      referee: ref ? { name: ref.text, country: ref.country || null, matches: rstat('matches')?.value ?? null,
        yellows: rstat('yellowCards')?.value ?? null, yellowsAvg: rstat('yellowCards')?.average ?? null, yellowsFill: rstat('yellowCards')?.fillPercentage ?? null,
        fouls: rstat('fouls')?.value ?? null, foulsAvg: rstat('fouls')?.average ?? null, foulsFill: rstat('fouls')?.fillPercentage ?? null,
        reds: rstat('redCards')?.value ?? null, penalties: rstat('penalties')?.value ?? null } : null,
    },
    weather: w && typeof w.temperature === 'number' ? { temp: w.temperature, desc: w.description || null, humidity: w.relativeHumidity ?? null, wind: w.windSpeed ?? null } : null,
  };
}

// ---------------------------------------------------------------- league & team centre (top scorers, form, fixture difficulty, team news)
const FM_LEAGUE = { 'soccer/eng.1': 47, 'soccer/esp.1': 87, 'soccer/ita.1': 55, 'soccer/ger.1': 54, 'soccer/fra.1': 53, 'soccer/uefa.champions': 42,
  'soccer/uefa.europa': 73, 'soccer/usa.1': 130, 'soccer/ksa.1': 536, 'soccer/ned.1': 57, 'soccer/por.1': 61, 'soccer/eng.2': 48, 'soccer/mex.1': 230 };
async function fmLeague(key) {
  const id = FM_LEAGUE[key]; if (!id) { const e = new Error('unsupported'); e.status = 404; throw e; }
  return cached('lg:' + id, 30 * 60000, () => fetchJSON(`${FM}/leagues?id=${id}`, 10000, UA_MC));
}
async function statList(url) {
  if (!/^https:\/\/data\.fotmob\.com\/stats\/\d+\/season\/\d+\/[a-z0-9_]+\.json$/.test(url || '')) return [];
  const j = await cached('st:' + url, 30 * 60000, () => fetchJSON(url, 10000, UA_MC));
  return (j.TopLists?.[0]?.StatList || []).slice(0, 20).map((p) => ({ id: String(p.ParticiantId ?? p.ParticipantId ?? ''), name: p.ParticipantName, team: p.TeamName, teamId: String(p.TeamId ?? ''), value: p.StatValue, matches: p.MatchesPlayed ?? null, rank: p.Rank }));
}
function tableRows(lg) {
  const t = lg.table?.[0]?.data; const all = t?.table?.all || t?.tables?.[0]?.table?.all || [];
  return all.map((r) => ({ id: String(r.id), name: r.name, short: r.shortName, pos: r.idx, pts: r.pts, played: r.played }));
}
async function leagueCentre(key) {
  const lg = await fmLeague(key);
  const links = lg.stats?.players || [];
  const url = (name) => links.find((x) => x.name === name)?.fetchAllUrl;
  const [scorers, assists] = await Promise.all([statList(url('goals')).catch(() => []), statList(url('goal_assist')).catch(() => [])]);
  return { scorers, assists, table: tableRows(lg) };
}
async function findTeamId(key, name) {
  const lg = await fmLeague(key);
  let best = null, score = 0;
  for (const r of tableRows(lg)) { const s = Math.max(sim(r.name, name), sim(r.short, name)); if (s > score) { score = s; best = r; } }
  return score >= 0.7 ? best.id : null;
}
function fmDate(s) {
  s = String(s || '');
  if (/^\d{4}-\d\d-\d\dT/.test(s)) { const d = new Date(s); return isNaN(d) ? null : d.toISOString(); }
  const m = s.match(/(\d{4})-(\d\d)-(\d\d) (\d{1,2}):(\d\d) (AM|PM).*UTC([+-])(\d\d):(\d\d)/);
  if (!m) return null;
  let h = parseInt(m[4], 10) % 12 + (m[6] === 'PM' ? 12 : 0);
  const off = (m[7] === '-' ? -1 : 1) * (parseInt(m[8], 10) * 60 + parseInt(m[9], 10));
  return new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], h, +m[5]) - off * 60000).toISOString();
}
async function teamCentre(key, name) {
  const id = await findTeamId(key, name); if (!id) { const e = new Error('team not found'); e.status = 404; throw e; }
  const t = await cached('tm:' + id, 20 * 60000, () => fetchJSON(`${FM}/teams?id=${id}`, 10000, UA_MC));
  const lg = await fmLeague(key).catch(() => null);
  const table = lg ? tableRows(lg) : [];
  const posOf = (oid) => table.find((r) => r.id === String(oid))?.pos ?? null;
  const fx = t.fixtures?.allFixtures?.fixtures || [];
  const finished = fx.filter((f) => f.status?.finished && !f.status?.cancelled);
  const last10 = finished.slice(-10).map((f) => {
    const home = String(f.home?.id) === String(id);
    const [hs, as] = String(f.status?.scoreStr || '').split('-').map((x) => parseInt(x, 10));
    const gf = home ? hs : as, ga = home ? as : hs;
    return { opponent: f.opponent?.name, opponentId: String(f.opponent?.id ?? ''), home, gf, ga, result: f.result === 1 ? 'W' : f.result === 0 ? 'D' : f.result === -1 ? 'L' : (gf > ga ? 'W' : gf === ga ? 'D' : 'L'), utc: fmDate(f.status?.utcTime), league: f.tournament?.name || null };
  });
  const upcoming = fx.filter((f) => !f.status?.finished && !f.status?.cancelled && !f.status?.started).slice(0, 6).map((f) => {
    const home = String(f.home?.id) === String(id);
    const pos = posOf(f.opponent?.id);
    const n = table.length || 20;
    // 1 (easy) … 5 (hardest): opponent's table position, a step harder away from home.
    let diff = pos ? Math.max(1, Math.min(5, Math.ceil((n + 1 - pos) / (n / 5)))) : 3;
    if (!home && diff < 5) diff += 0; // keep the scale honest: position only
    return { opponent: f.opponent?.name, opponentId: String(f.opponent?.id ?? ''), home, utc: fmDate(f.status?.utcTime), league: f.tournament?.name || null, opponentPos: pos, difficulty: diff };
  });
  const squad = (t.squad?.squad || []).flatMap((g) => (g.members || []).map((m) => ({ ...m, group: g.title })));
  const injured = squad.filter((m) => m.injury).map((m) => ({ id: String(m.id), name: m.name, number: m.shirtNumber ?? null, type: m.injury?.id === '-1' ? 'suspension' : 'injury', expectedReturn: m.injury?.expectedReturn || null }));
  const top = squad.filter((m) => m.group !== 'coach').sort((a, b) => (b.goals || 0) - (a.goals || 0))[0] || null;
  const players = squad.filter((m) => m.group !== 'coach').map((m) => ({ id: String(m.id), name: m.name, number: m.shirtNumber ?? null, group: m.group, rating: m.rating ?? null, goals: m.goals ?? 0, assists: m.assists ?? 0, age: m.age ?? null, country: m.cname || null }));
  const trophies = (t.history?.trophyList || []).filter((x) => (x.won || 0) > 0).map((x) => ({ name: String(x.name || ''), won: x.won || 0, runnerup: x.runnerup || 0,
    last: String(x.seasonsWon || '').split(',')[0] || null })).sort((a, b) => b.won - a.won).slice(0, 12);
  return { teamId: String(id), trophies, last10, upcoming, injured, topScorer: top ? { id: String(top.id), name: top.name, goals: top.goals || 0, assists: top.assists || 0 } : null, players, tablePos: posOf(id) };
}

// ---------------------------------------------------------------- routes
const routes = {
  'GET /kinds': (req, res) => send(res, 200, { kinds: KINDS, defaults: DEFAULT_KINDS }),
  'GET /health': (req, res) => send(res, 200, { ok: true, clients: clients.size, leagues: [...leagueState.entries()].map(([l, s]) => ({ l, live: s.live, events: s.snap.size, failures: s.failures })), apns: apnsEnabled(), uptime: Math.round(process.uptime()) }),
  'GET /events': (req, res, url) => {
    const leagues = new Set(clean(url.searchParams.get('leagues'), 2000).split(',').filter(Boolean).slice(0, 60));
    const party = clean(url.searchParams.get('party'), 12).toUpperCase();
    res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' });
    res.write('retry: 3000\n\n');
    const c = { res, leagues, party }; clients.add(c);
    const presence = () => { if (!party) return; const n = [...clients].filter((x) => x.party === party).length; broadcast({ type: 'presence', party, count: n }, (x) => x.party === party); };
    presence();
    req.on('close', () => { clients.delete(c); presence(); });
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
    const q = b.quiet && typeof b.quiet === 'object' ? { start: +b.quiet.start | 0, end: +b.quiet.end | 0, tz: +b.quiet.tz | 0 } : null;
    const sounds = {};
    if (b.sounds && typeof b.sounds === 'object') for (const [k, v] of Object.entries(b.sounds)) if (ALL_KINDS.includes(k) && (SOUNDS.includes(v) || v === 'default' || v === 'none')) sounds[k] = v;
    const evs = Array.isArray(b.events) ? b.events.map((k) => (KINDS.soccer.includes(k) ? 'soccer.' + k : k)).filter((k) => ALL_KINDS.includes(k)) : DEFAULT_KINDS;
    tokens.get().devices[tok] = { teams: (Array.isArray(b.teams) ? b.teams : []).map((t) => clean(t)).slice(0, 80),
      leagues: (Array.isArray(b.leagues) ? b.leagues : []).map((t) => clean(t, 40)).slice(0, 40),
      events: evs, sounds, quiet: q, master: b.master !== false,
      muted: (Array.isArray(b.muted) ? b.muted : []).map((t) => clean(t)).slice(0, 80), onlyTeams: b.onlyTeams !== false, lang: b.lang === 'ar' ? 'ar' : 'en', at: Date.now() }; tokens.save();
    send(res, 200, { ok: true, apns: apnsEnabled() });
  },
  // Bell subscriptions (keyed by push token; no account).
  'POST /subscribe': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad token' });
    if (!allow('sub:' + tok, 60, 60000)) return send(res, 429, { error: 'slow down' });
    const x = cleanSub(b); if (!x) return send(res, 400, { error: 'bad subscription' });
    const all = subsStore.get(); const list = (all[tok] || []).filter((y) => subKey(y) !== subKey(x));
    list.push(x); all[tok] = list.slice(-200); subsStore.save();
    send(res, 200, { ok: true, count: all[tok].length });
  },
  'POST /unsubscribe': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad token' });
    const k = subKey({ scope: b.scope, league: clean(b.league, 40), id: clean(b.id, 40) });
    const all = subsStore.get(); const list = (all[tok] || []).filter((y) => subKey(y) !== k);
    if (list.length) all[tok] = list; else delete all[tok];
    subsStore.save(); send(res, 200, { ok: true, count: list.length });
  },
  'POST /subs/sync': async (req, res) => {
    const b = await readBody(req, 64 * 1024); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad token' });
    if (!allow('sub:' + tok, 60, 60000)) return send(res, 429, { error: 'slow down' });
    const list = (Array.isArray(b.subs) ? b.subs : []).map(cleanSub).filter(Boolean).slice(0, 200);
    const all = subsStore.get(); if (list.length) all[tok] = list; else delete all[tok];
    subsStore.save(); send(res, 200, { ok: true, count: list.length });
  },
  'GET /subs': (req, res, url) => {
    const tok = clean(url.searchParams.get('token'), 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad token' });
    send(res, 200, { subs: subsStore.get()[tok] || [] });
  },
  'GET /mc/find': async (req, res, url) => {
    const date = clean(url.searchParams.get('date'), 8), home = clean(url.searchParams.get('home')), away = clean(url.searchParams.get('away'));
    if (!/^\d{8}$/.test(date)) return send(res, 400, { error: 'bad date' });
    try { const m = await findMatch(date, home, away); send(res, m ? 200 : 404, m || { error: 'not found' }); } catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
  'GET /mc/league': async (req, res, url) => {
    const key = clean(url.searchParams.get('key'), 40);
    try { send(res, 200, await leagueCentre(key)); } catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
  'GET /mc/team': async (req, res, url) => {
    const key = clean(url.searchParams.get('key'), 40), name = clean(url.searchParams.get('name'));
    try { send(res, 200, await cached('tc:' + key + ':' + name, 10 * 60000, () => teamCentre(key, name))); } catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
  'GET /mc/match': async (req, res, url) => {
    const id = clean(url.searchParams.get('id'), 12); const live = url.searchParams.get('live') === '1';
    if (!/^\d+$/.test(id)) return send(res, 400, { error: 'bad id' });
    try { const v = await cached('m:' + id, live ? 15000 : 600000, async () => trimMatch(await fetchJSON(`${FM}/matchDetails?matchId=${id}`, 8000, UA_MC))); send(res, 200, v); }
    catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
};

// ---------------------------------------------------------------- fan ratings, official highlight video, transfers, predict leagues
const ratings = store('ratings', {});        // game -> { device: { playerId: 1..10 } }
const plStore = store('pleagues', {});       // code -> { name, owner, at, members: { device: { nick, at } } }
const preds = store('predictions', {});      // "league|eventId" -> { kickoff, picks: { device: [home, away] } }
const results = store('results', {});       // "league|eventId" -> [home, away] (final scores)
const nick = (s, max = 20) => String(s || '').normalize('NFC').replace(/[^\p{L}\p{N} _.\-]/gu, '').replace(/\s+/g, ' ').trim().slice(0, max);
const devOk = (d) => /^[A-Za-z0-9\-]{8,64}$/.test(d);

// Official channels only (league + club accounts). Anything else, or a video that blocks embedding, is not offered.
const OFFICIAL_CHANNELS = new Set(['@premierleague', '@laliga', '@seriea', '@bundesliga', '@ligue1mcdonalds', '@ligue1', '@uefa', '@mls', '@eredivisie',
  '@ligaportugal', '@spl', '@roshnsaudileague', '@ligabbvamx', '@efl', '@skybetchampionship', '@championsleague', '@uefachampionsleague']);
function officialChannel(o) {
  const u = String(o?.author_url || '').toLowerCase(); const handle = u.replace(/^https:\/\/www\.youtube\.com\//, '');
  if (OFFICIAL_CHANNELS.has(handle)) return true;
  return /\bofficial\b/i.test(o?.author_name || '') && /^@[a-z0-9_.\-]+$/.test(handle);
}
async function officialVideo(matchId) {
  const j = await fetchJSON(`${FM}/matchDetails?matchId=${matchId}`, 8000, UA_MC);
  const url = j?.content?.matchFacts?.highlights?.url || '';
  const m = /youtube\.com\/watch\?v=([A-Za-z0-9_\-]{6,20})/.exec(url); if (!m) return null;
  const r = await fetch(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent('https://www.youtube.com/watch?v=' + m[1])}`, { headers: { 'User-Agent': UA_MC } });
  if (!r.ok) return null;                      // 401 = embedding disabled, 404 = gone
  const o = await r.json();
  if (!officialChannel(o)) return null;
  return { videoId: m[1], title: String(o.title || '').slice(0, 140) };
}

function pointsFor(p, r) {
  if (!p || !r) return 0;
  if (p[0] === r[0] && p[1] === r[1]) return 3;
  return Math.sign(p[0] - p[1]) === Math.sign(r[0] - r[1]) ? 1 : 0;
}
async function resolveResults(keys) {
  const all = results.get(); let n = 0;
  for (const k of keys) {
    if (all[k] || n >= 15) continue;
    const pr = preds.get()[k]; if (!pr || Date.parse(pr.kickoff) > Date.now() - 105 * 60000) continue;
    const [league, id] = k.split('|');
    try {
      n++;
      const j = await cached('res:' + k, 10 * 60000, () => fetchJSON(`${SITE}/${league}/summary?event=${id}`, 8000));
      const comp = j?.header?.competitions?.[0];
      if (!comp?.status?.type?.completed) continue;
      const h = comp.competitors.find((c) => c.homeAway === 'home'), a = comp.competitors.find((c) => c.homeAway === 'away');
      if (h && a) { all[k] = [parseInt(h.score, 10) || 0, parseInt(a.score, 10) || 0]; results.save(); }
    } catch {}
  }
}
function boardOf(code) {
  const lg = plStore.get()[code]; if (!lg) return null;
  const res = results.get(); const rows = {};
  for (const [dev, m] of Object.entries(lg.members)) rows[dev] = { nick: m.nick, points: 0, exact: 0, played: 0 };
  for (const [k, pr] of Object.entries(preds.get())) {
    const r = res[k]; if (!r) continue;
    for (const [dev, p] of Object.entries(pr.picks)) {
      const row = rows[dev]; if (!row) continue;
      if ((pr.at?.[dev] || 0) < (lg.members[dev]?.at || 0) - 864e5) continue;   // picks before joining don't count
      const pts = pointsFor(p, r); row.points += pts; row.played++; if (pts === 3) row.exact++;
    }
  }
  return Object.entries(rows).map(([dev, r]) => ({ id: crypto.createHash('sha1').update(dev).digest('hex').slice(0, 10), ...r }))
    .sort((a, b) => b.points - a.points || b.exact - a.exact || a.nick.localeCompare(b.nick));
}
function newCode() { const A = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; let c; do { c = Array.from(crypto.randomBytes(6), (b) => A[b % A.length]).join(''); } while (plStore.get()[c]); return c; }

const extraRoutes = {
  'GET /mc/video': async (req, res, url) => {
    const id = clean(url.searchParams.get('id'), 12);
    if (!/^\d+$/.test(id)) return send(res, 400, { error: 'bad id' });
    try { const v = await cached('vid:' + id, 3 * 3600000, () => officialVideo(id)); send(res, v ? 200 : 404, v || { error: 'none' }); }
    catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
  'GET /ratings': (req, res, url) => {
    const g = clean(url.searchParams.get('game')), dev = clean(url.searchParams.get('device'), 64);
    const all = ratings.get()[g] || {}; const agg = {};
    for (const m of Object.values(all)) for (const [pid, r] of Object.entries(m)) { const a = agg[pid] || (agg[pid] = { sum: 0, n: 0 }); a.sum += r; a.n++; }
    const players = {}; for (const [pid, a] of Object.entries(agg)) players[pid] = { avg: Math.round((a.sum / a.n) * 10) / 10, n: a.n };
    send(res, 200, { players, mine: all[dev] || {} });
  },
  'POST /rate': async (req, res) => {
    const b = await readBody(req); const g = clean(b.game), dev = clean(b.device, 64), pid = clean(b.player, 20); const r = Math.round(+b.rating);
    if (!g || !devOk(dev) || !pid || !(r >= 1 && r <= 10)) return send(res, 400, { error: 'bad' });
    if (!allow('rate:' + dev, 60, 60000)) return send(res, 429, { error: 'slow down' });
    const all = ratings.get(); const m = (all[g] = all[g] || {}); const mine = (m[dev] = m[dev] || {});
    if (mine[pid] === undefined) { mine[pid] = r; ratings.save(); }          // one rating per player per device
    return extraRoutes['GET /ratings'](req, res, new URL(`http://x/ratings?game=${encodeURIComponent(g)}&device=${encodeURIComponent(dev)}`));
  },
  'GET /transfers': async (req, res, url) => {
    const top = url.searchParams.get('top') === '1'; const page = Math.max(1, Math.min(5, parseInt(url.searchParams.get('page') || '1', 10) || 1));
    try {
      const j = await cached(`tr:${top}:${page}`, 30 * 60000, () => fetchJSON(`${FM}/transfers?${top ? 'showTop=true&' : ''}page=${page}`, 10000, UA_MC));
      const list = (j.transfers || []).filter((t) => !t.contractExtension && t.fromClubId && t.toClubId).map((t) => ({
        playerId: String(t.playerId), name: t.name, position: t.position?.label || null, date: fmDate(t.transferDate),
        from: { id: String(t.fromClubId), name: t.fromClub, color: t.fromClubColors?.darkMode || null },
        to: { id: String(t.toClubId), name: t.toClub, color: t.toClubColors?.darkMode || null },
        fee: typeof t.fee?.value === 'number' ? t.fee.value : null, feeKind: t.fee?.feeText || null, loan: !!t.onLoan, marketValue: t.marketValue ?? null,
      }));
      send(res, 200, { transfers: list });
    } catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
  // Predict game: private leagues (anonymous nickname + invite code, no money).
  'POST /pl/create': async (req, res) => {
    const b = await readBody(req); const dev = clean(b.device, 64), nk = nick(b.nick), name = nick(b.name, 30);
    if (!devOk(dev) || !nk || !name) return send(res, 400, { error: 'bad' });
    if (!allow('plc:' + dev, 5, 3600000)) return send(res, 429, { error: 'slow down' });
    const code = newCode(); plStore.get()[code] = { name, owner: dev, at: Date.now(), members: { [dev]: { nick: nk, at: Date.now() } } }; plStore.save();
    send(res, 200, { code, name });
  },
  'POST /pl/join': async (req, res) => {
    const b = await readBody(req); const dev = clean(b.device, 64), nk = nick(b.nick), code = clean(b.code, 8).toUpperCase();
    if (!devOk(dev) || !nk || !/^[A-Z0-9]{6}$/.test(code)) return send(res, 400, { error: 'bad' });
    if (!allow('plj:' + dev, 20, 3600000)) return send(res, 429, { error: 'slow down' });
    const lg = plStore.get()[code]; if (!lg) return send(res, 404, { error: 'no such league' });
    if (!lg.members[dev] && Object.keys(lg.members).length >= 50) return send(res, 409, { error: 'full' });
    lg.members[dev] = { nick: nk, at: lg.members[dev]?.at || Date.now() }; plStore.save();
    send(res, 200, { code, name: lg.name });
  },
  'POST /pl/leave': async (req, res) => {
    const b = await readBody(req); const dev = clean(b.device, 64), code = clean(b.code, 8).toUpperCase();
    const all = plStore.get(); const lg = all[code];
    if (lg && lg.members[dev]) { delete lg.members[dev]; if (!Object.keys(lg.members).length) delete all[code]; plStore.save(); }
    send(res, 200, { ok: true });
  },
  'GET /pl/mine': (req, res, url) => {
    const dev = clean(url.searchParams.get('device'), 64);
    const out = Object.entries(plStore.get()).filter(([, lg]) => lg.members[dev]).map(([code, lg]) => ({ code, name: lg.name, members: Object.keys(lg.members).length, nick: lg.members[dev].nick }));
    send(res, 200, { leagues: out });
  },
  'GET /pl/board': async (req, res, url) => {
    const code = clean(url.searchParams.get('code'), 8).toUpperCase(), dev = clean(url.searchParams.get('device'), 64);
    const lg = plStore.get()[code]; if (!lg || !lg.members[dev]) return send(res, 404, { error: 'not a member' });
    await resolveResults(Object.keys(preds.get()));
    const me = crypto.createHash('sha1').update(dev).digest('hex').slice(0, 10);
    send(res, 200, { code, name: lg.name, rows: boardOf(code), me });
  },
  'POST /predict': async (req, res) => {
    const b = await readBody(req); const dev = clean(b.device, 64), league = clean(b.league, 40), id = clean(b.eventId, 20);
    const h = parseInt(b.home, 10), a = parseInt(b.away, 10); const ko = Date.parse(b.kickoff || '');
    if (!devOk(dev) || !/^[a-z]+\/[a-z0-9.\-]+$/.test(league) || !/^\d+$/.test(id) || !(h >= 0 && h <= 20) || !(a >= 0 && a <= 20) || !Number.isFinite(ko)) return send(res, 400, { error: 'bad' });
    if (Date.now() > ko - 60000) return send(res, 409, { error: 'locked' });           // closes a minute before kick-off
    if (!allow('pred:' + dev, 120, 3600000)) return send(res, 429, { error: 'slow down' });
    const k = league + '|' + id; const all = preds.get(); const pr = (all[k] = all[k] || { kickoff: new Date(ko).toISOString(), picks: {}, at: {} });
    pr.picks[dev] = [h, a]; pr.at = pr.at || {}; pr.at[dev] = Date.now(); preds.save();
    send(res, 200, { ok: true });
  },
  'GET /predict': async (req, res, url) => {
    const dev = clean(url.searchParams.get('device'), 64);
    const keys = clean(url.searchParams.get('games'), 2000).split(',').filter(Boolean).slice(0, 80);
    const out = {}; const res2 = results.get();
    for (const k0 of keys) { const k = k0.replace('#', '|'); const pr = preds.get()[k]; const p = pr?.picks?.[dev]; if (p) out[k0] = { pick: p, result: res2[k] || null, points: res2[k] ? pointsFor(p, res2[k]) : null }; }
    send(res, 200, { picks: out });
  },
};
Object.assign(routes, extraRoutes);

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
module.exports = { subFor, cleanSub, endGameSubs, subsStore, onMatchEvent, tokens, unitEvents, snapOf, ALL_KINDS, DEFAULT_KINDS, inQuiet, alertText, server, trimMatch, findMatch, sim, sig, matchEvents, leagueCentre, teamCentre, fmDate };
