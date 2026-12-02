'use strict';
// i20 relay — zero-dependency Node 20 service.
//  • polls the public scoreboard feed ONCE centrally (≈1.5 s for leagues with live games, 30 s otherwise)
//  • diffs every event and pushes {type:"changed"} over Server-Sent Events to open apps (near-instant foreground updates)
//  • optional APNs: Live Activity push-to-update + goal alerts (disabled until APNS_* env vars are set)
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
const tokens = store('tokens', { activities: {}, devices: {} });
// Bell subscriptions keyed by push token: [{ scope: game|league|team, league, id, events:[sport.kind], until, at }]
const subsStore = store('subs', {});
const SCOPES = ['game', 'league', 'team'];
function cleanSub(x) {
  if (!x || !SCOPES.includes(x.scope)) return null;
  const league = clean(x.league, 40); const id = clean(x.id, 40);
  if (!/^[a-z\-]+\/[a-z0-9.\-]+$/.test(league) || !id) return null;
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
    if (!r.ok) {
      // 2026-11-30 hotfix: the match-centre JSON API started answering 401 for every call. The same public data is
      // embedded in the site's own pages (__NEXT_DATA__), so read it from there for the calls that have a page.
      if ((r.status === 401 || r.status === 403) && /fotmob\.com\/api\/data\//.test(url)) {
        clearTimeout(to);
        const v = await fmPageFallback(url, Math.max(timeoutMs, 12000));
        if (v) return v;
      }
      const e = new Error('HTTP ' + r.status); e.status = r.status; throw e;
    }
    return await r.json();
  } finally { clearTimeout(to); }
}
async function fmPageFallback(url, timeoutMs) {
  let u; try { u = new URL(url); } catch { return null; }
  const kind = u.pathname.split('/').pop(); const q = u.searchParams;
  const id = (q.get('id') || q.get('matchId') || '').replace(/[^0-9]/g, '');
  if (!id) return null;
  let page, pick;
  if (kind === 'playerData') { page = `/players/${id}/p`; pick = (pp) => pp.data || (pp.fallback || {})['player:' + id]; }
  else if (kind === 'teams') { page = `/teams/${id}/overview/t`; pick = (pp) => (pp.fallback || {})['team-' + id]; }
  else if (kind === 'leagues') { page = `/leagues/${id}/overview/l` + (q.get('season') ? `?season=${encodeURIComponent(q.get('season'))}` : ''); pick = (pp) => { const o = { ...pp }; delete o.appFallback; return o.details ? o : null; }; }
  else if (kind === 'matchDetails') { page = `/match/${id}`; pick = (pp) => { const o = { ...pp }; delete o.appFallback; return o.general ? o : null; }; }
  else return null;
  const ac = new AbortController(); const to = setTimeout(() => ac.abort(), timeoutMs);
  try {
    const r = await fetch('https://www.fotmob.com' + page, { headers: { 'User-Agent': UA_MC, Accept: 'text/html' }, signal: ac.signal, redirect: 'follow' });
    if (!r.ok) return null;
    const h = await r.text();
    const m = h.match(/<script id="__NEXT_DATA__" type="application\/json"[^>]*>([\s\S]*?)<\/script>/);
    if (!m) return null;
    const pp = JSON.parse(m[1])?.props?.pageProps || {};
    return pick(pp) || null;
  } catch { return null; } finally { clearTimeout(to); }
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
const clean = (s, max = 80) => String(s || '').normalize('NFC').replace(/[^\p{L}\p{N}_\-:.\/#,+ ']/gu, '').slice(0, max);   // build 9: keep accented letters (Alavés, Málaga were stripped to Alavs/Mlaga and never matched)

// ---------------------------------------------------------------- SSE clients
const clients = new Set(); // { res, leagues:Set }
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
  return [...s].filter((l) => /^[a-z\-]+\/[a-z0-9.\-]+$/.test(l)).slice(0, 60);
}
// A "unit" is what one alert is about: the game (team sports) or each bout / race session / tennis match.
const INDIVIDUAL = /^(tennis|racing|mma|boxing)\//;
function unitsOf(league, e) {
  const comps = e.competitions || (e.groupings || []).flatMap((g) => g.competitions || []);
  if (!INDIVIDUAL.test(league)) return comps[0] ? [{ id: e.id, e, c: comps[0] }] : [];
  return comps.map((c) => ({ id: e.id + ':' + c.id, e, c }));
}
const num = (x) => parseInt(x?.score?.displayValue ?? x?.score ?? '0', 10) || 0;
// Rest-gaps (tennis): completed sets won, from the linescores alone. A set counts when it is
// FINISHED — 6+ games with a two-game margin, 7-6, or a 10+ super-tiebreak with margin — and,
// while the match is live, never the last set on the board (that one is still being played;
// between sets the alert simply waits for the next set to start, it never fires wrong).
function setComplete(a, b) { return a > b && (a - b >= 2 || (a === 7 && b === 6)); }
function setsWon(x, o, state) {
  const mine = (x?.linescores || []).map((l) => parseFloat(l?.displayValue ?? l?.value ?? '0') || 0);
  const theirs = (o?.linescores || []).map((l) => parseFloat(l?.displayValue ?? l?.value ?? '0') || 0);
  const total = Math.max(mine.length, theirs.length);
  let w = 0;
  for (let i = 0; i < total; i++) {
    if (state === 'in' && i === total - 1) break;
    if (setComplete(mine[i] || 0, theirs[i] || 0)) w++;
  }
  return w;
}
function snapOf(u) {
  const c = u.c || {}; const st = c.status || u.e.status || {}; const comp = c.competitors || [];
  const lp = c.situation?.lastPlay || null;
  return {
    state: st.type?.state, name: st.type?.name || '', period: st.period || 0, clock: typeof st.clock === 'number' ? st.clock : null,
    score: comp.map(num), ids: comp.map((x) => String(x.id || x.team?.id || '')),
    sets: comp.map((x) => (x.linescores || []).length),
    setWins: comp.map((x, i) => setsWon(x, comp[1 - i], st.type?.state)),
    leader: (comp.find((x) => x.order === 1) || {}).id || null,
    // Rest-gaps: cricket wickets per side (the score string "153/9" first, else the innings linescores)
    // and rugby tries per side from the header details the poller already downloads.
    wkts: comp.map((x) => { const m = /(\d+)\/(\d+)/.exec(String(x.score?.displayValue ?? x.score ?? '')); if (m) return +m[2];
      return (x.linescores || []).reduce((a, l) => Math.max(a, +l.wickets || 0), 0); }),
    tries: comp.map((x) => (c.details || []).filter((d) => (d.type?.text || '') === 'try' && String(d.team?.id ?? '') === String(x.id || x.team?.id || '')).length),
    reds: (c.details || []).filter((d) => d.redCard).length,
    vars: (c.details || []).filter((d) => /VAR|offside/i.test(d.type?.text || '')).length,
    lpId: lp?.id || null, lpType: lp?.type?.text || '', lpText: lp?.text || '',
    winner: (comp.find((x) => x.winner) || {}).id || null,
  };
}
// Signature of what the app shows. The running clock is NOT part of it (apps tick soccer minutes locally),
// so a live game only triggers a refresh when something real happens: score, period, status, a new play.
function sigOf(n) { return JSON.stringify([n.state, n.name, n.period, n.score, n.lpId, n.reds, n.vars, n.sets, n.setWins, n.leader, n.winner]); }
function sig(e) { const u = unitsOf('x/x', e)[0]; return u ? sigOf(snapOf(u)) : ''; }

// Event catalogue. Only kinds the free scoreboard reports reliably are produced (see README).
const KINDS = {
  soccer: ['goal', 'red', 'var', 'kickoff', 'halftime', 'secondhalf', 'fulltime'],
  basketball: ['start', 'lead', 'close', 'final'],
  football: ['td', 'fg', 'turnover', 'final'],
  hockey: ['goal', 'final'],
  baseball: ['hr', 'close', 'final'],
  tennis: ['set', 'match'],
  golf: ['start', 'finish'],
  cricket: ['start', 'wicket', 'milestone', 'final'],
  rugby: ['start', 'try', 'final'],
  'rugby-league': ['start', 'try', 'final'],
  'australian-football': ['start', 'goal', 'behind', 'final'],
  lacrosse: ['start', 'goal', 'final'],
  volleyball: ['start', 'final'],
  racing: ['start', 'finish'],
  mma: ['start', 'result'],
  boxing: ['start', 'result'],
};
const ALL_KINDS = Object.entries(KINDS).flatMap(([sp, ks]) => ks.map((k) => sp + '.' + k));
const DEFAULT_OFF = new Set(['soccer.halftime', 'basketball.lead']);
const DEFAULT_KINDS = ALL_KINDS.filter((k) => !DEFAULT_OFF.has(k));
const sportOf = (league) => league.split('/')[0];

// Notif-fix B3: one event per goal in the score delta, not one per poll — two goals first reported
// in the same snapshot used to merge into a single push naming only the last scorer. Each event
// carries meta.after, the running score right after that goal; onMatchEvent keys its dedup and the
// APNs collapse id on it, so every goal alerts (and keeps its own banner) while a re-poll of the
// same snapshot still dedups exactly as before. When the feed's scoring details line up with the
// score (their count is the final goal total and their sides reproduce the delta), they give the
// true order and — for soccer — each scorer's name. Otherwise the fallback is side-grouped running
// scores, earlier goals carry no name (never invent one) and the last goal keeps today's naming.
function goalEvents(p, n, c, names) {
  const up = n.score.map((v, i) => Math.max(0, v - (p.score[i] || 0)));
  const total = up.reduce((a, b) => a + b, 0);
  if (!total) return [];
  const run = [...p.score];
  const out = [];
  const det = (c?.details || []).filter((d) => d.scoringPlay);
  if (det.length === (n.score[0] || 0) + (n.score[1] || 0)) {
    const fresh = det.slice(det.length - total);
    const ids = n.ids || [];
    const cnt = [0, 0]; let ok = fresh.length === total;
    for (const d of fresh) { const i = ids.indexOf(String(d.team?.id ?? '')); if (i < 0 || i > 1) { ok = false; break; } cnt[i]++; }
    if (ok && cnt[0] === up[0] && cnt[1] === (up[1] || 0)) {
      for (const d of fresh) {
        const i = ids.indexOf(String(d.team.id));
        run[i]++;
        const meta = { after: [...run] };
        if (names) meta.who = [d.athletesInvolved?.[0]?.displayName, d.clock?.displayValue].filter(Boolean).join(' ');
        out.push(['goal', i, meta]);
      }
      return out;
    }
  }
  for (let i = 0; i < n.score.length; i++) for (let k = 0; k < up[i]; k++) { run[i]++; out.push(['goal', i, { after: [...run] }]); }
  if (names) for (let j = 0; j < out.length - 1; j++) out[j][2].who = '';
  return out;
}

function unitEvents(sport, p, n, flags, c) {
  const out = [];
  const up = n.score.map((v, i) => v - (p.score[i] || 0));
  const scored = up.findIndex((d) => d > 0);
  const started = p.state === 'pre' && n.state === 'in';
  const ended = p.state === 'in' && n.state === 'post';
  const diff = Math.abs((n.score[0] || 0) - (n.score[1] || 0));
  switch (sport) {
    case 'soccer':
      if (started) out.push(['kickoff']);
      out.push(...goalEvents(p, n, c, true));
      // B3: per-count emission for cards/reviews too — meta.count is the running total after that
      // one, so each dedups (and banners) separately instead of merging into the last.
      for (let k = p.reds + 1; k <= n.reds; k++) out.push(['red', undefined, { count: k }]);
      for (let k = p.vars + 1; k <= n.vars; k++) out.push(['var', undefined, { count: k }]);
      if (/HALFTIME/.test(n.name) && !/HALFTIME/.test(p.name)) out.push(['halftime']);
      // The second-half whistle: the status LEAVES the halftime name (STATUS_HALFTIME) back to in-play
      // with the period at 2. A game first seen already in its second half has no halftime snapshot
      // before it, so it never fires — same cold-baseline rule as every other kind.
      if (/HALFTIME/.test(p.name) && n.state === 'in' && n.period === 2) out.push(['secondhalf']);
      if (ended) out.push(['fulltime']);
      // B3 outage case: the relay holds a pre-match snapshot but missed the whole live window
      // (outage, or the league was unwanted meanwhile) — the goals above and full time are derived
      // from the final state. A game the relay never saw has no prev snapshot and stays silent,
      // so a restart can never spam a baseline of finished games.
      else if (p.state === 'pre' && n.state === 'post' && !/POSTPONED|CANCEL/.test(n.name)) out.push(['fulltime']);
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
      if (n.state === 'in') out.push(...goalEvents(p, n, c, false));
      if (ended) out.push(['final']);
      break;
    case 'baseball':
      if (scored >= 0 && /homer|home run|grand slam/i.test(n.lpText)) out.push(['hr', scored]);
      if (n.state === 'in' && n.period >= 8 && diff <= 1 && !flags.close) { flags.close = true; out.push(['close']); }
      if (ended) out.push(['final']);
      break;
    case 'tennis':
      // Rest-gaps: a set won — one event per newly completed set, meta.count = the winner's
      // running set total, so each dedups (and banners) separately, the B3 pattern.
      for (let i = 0; i < 2; i++) for (let k = (p.setWins?.[i] || 0) + 1; k <= (n.setWins?.[i] || 0); k++) out.push(['set', i, { count: k }]);
      if (ended && n.winner) out.push(['match']);
      break;
    case 'golf':
      if (started) out.push(['start']);
      if (ended) out.push(['finish']);
      break;
    case 'cricket': {
      if (started) out.push(['start']);
      // One event per wicket in the delta (meta.count = the running wicket count, so a multi-wicket
      // poll keeps separate banners, the B3 pattern) and one per 50-run milestone a side crosses.
      for (let i = 0; i < n.score.length; i++) {
        for (let k = (p.wkts[i] || 0) + 1; k <= (n.wkts[i] || 0); k++) out.push(['wicket', i, { count: k, after: [...n.score] }]);
        for (let m = Math.floor((p.score[i] || 0) / 50) + 1; m <= Math.floor((n.score[i] || 0) / 50); m++) out.push(['milestone', i, { after: [...n.score] }]);
      }
      if (ended) out.push(['final']);
      else if (p.state === 'pre' && n.state === 'post' && !/POSTPONED|CANCEL/.test(n.name)) out.push(['final']);
      break;
    }
    case 'rugby': case 'rugby-league': {
      if (started) out.push(['start']);
      for (let i = 0; i < n.score.length; i++) for (let k = (p.tries[i] || 0) + 1; k <= (n.tries[i] || 0); k++) out.push(['try', i, { count: k, after: [...n.score] }]);
      if (ended) out.push(['final']);
      break;
    }
    case 'australian-football': {
      if (started) out.push(['start']);
      // Scores are points totals: decompose a side's delta greedily (a goal is 6, a behind is 1) —
      // the only honest read of a points-only feed.
      for (let i = 0; i < n.score.length; i++) {
        let d = up[i]; const run = [...p.score];
        while (d >= 6) { run[i] += 6; out.push(['goal', i, { after: [...run] }]); d -= 6; }
        while (d >= 1) { run[i] += 1; out.push(['behind', i, { after: [...run] }]); d -= 1; }
      }
      if (ended) out.push(['final']);
      break;
    }
    case 'lacrosse':
      if (started) out.push(['start']);
      if (n.state === 'in') out.push(...goalEvents(p, n, c, false));
      if (ended) out.push(['final']);
      break;
    case 'volleyball':
      if (started) out.push(['start']);
      if (ended) out.push(['final']);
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
    // College feeds default to the ranked top 25: groups=50 (all of Division I basketball) / 80 (FBS football).
    const grp = /college-basketball$/.test(league) ? '&groups=50' : league === 'football/college-football' ? '&groups=80' : '';
    // Day in US Eastern time: ESPN's "day" rolls over there, and late US games are still live after UTC midnight.
    const day = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date()).replace(/-/g, '');
    const fmId = /^soccer\/fm\.(\d+)$/.exec(league);
    const j = fmId ? await fmsb.scoreboard(+fmId[1], day) : await fetchJSON(`${SITE}/${league}/scoreboard?dates=${day}&limit=300${grp}`);
    const changed = new Set(); let live = false;
    { const lg0 = j.leagues?.[0]; const lo = (lg0?.logos || []).find((x) => /default/.test((x.rel || []).join(' '))) || lg0?.logos?.[0]; if (lo?.href) st.logo = lo.href; }   // build 41: league alerts' picture
    for (const e of j.events || []) {
      for (const u of unitsOf(league, e)) {
        const prev = st.snap.get(u.id);
        const now = snapOf(u); now.sig = sigOf(now); now.flags = prev?.flags || {};
        if (now.state === 'in') live = true;
        if (prev && prev.sig !== now.sig) {
          changed.add(e.id);
          for (const [kind, side, meta] of unitEvents(sportOf(league), prev, now, now.flags, u.c)) onMatchEvent(league, u, kind, side, meta);
          if (prev.state === 'in' && now.state === 'post' && !INDIVIDUAL.test(league)) endGameSubs(league, e.id);
        }
        if (!INDIVIDUAL.test(league) && hasActivity(league, e.id)) onActivityUpdate(league, e, prev, now);
        if (!INDIVIDUAL.test(league) && now.state === 'pre') { matchDayCheck(league, e); if (league.startsWith('soccer/')) lineupsCheck(league, e).catch((x) => log('lineups', x.message)); }
        st.snap.set(u.id, now);
      }
    }
    // Build 15: the board the phone would download next is already in memory (served compact by /x/site), and the
    // change itself travels as a small diff (score / clock / status) so lists patch without a refetch.
    if (!fmId) { try { b15.seed(league, day, grp, j); } catch (x) { log('b15 seed', x.message); } }
    if (!grp || grp === '&groups=50') { try { b15d.seed(league, day, j); } catch (x) { log('b15d seed', x.message); } }
    if (changed.size) {
      const diffs = INDIVIDUAL.test(league) ? [] : (j.events || []).filter((e) => changed.has(e.id)).map(b15.diffOf).filter(Boolean);
      broadcast({ type: 'changed', league, eventIds: [...changed], diffs }, (c) => c.leagues.has(league));
    }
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
const apnsStats = { sent: 0, codes: {}, last: [] };
const last4 = (t) => String(t || '').slice(-4);
// Build 41 (owner-approved notification mockups): every alert push carries mutable-content (the app's notification
// service extension downloads `image`, else `image2`, downsizes it and attaches it as the thumbnail on the right;
// without an image, or on builds <= 40 that have no extension, the alert shows exactly as before). Game alerts get
// the "i24.game" category (long-press actions Open game / Mute this game). Images are real source URLs only.
function b41Rich(payload, headers) {
  try {
    if (!payload || !payload.aps || !payload.aps.alert || (headers && headers['apns-push-type'] !== 'alert')) return;
    for (const k of ['image', 'image2']) if (payload[k] && !/^https:\/\//.test(String(payload[k]))) delete payload[k];
    if (!payload.image && payload.image2) { payload.image = payload.image2; delete payload.image2; }
    if (payload.image2 === payload.image) delete payload.image2;
    payload.aps['mutable-content'] = 1;
    if (payload.eventId && payload.league && !payload.aps.category) payload.aps.category = 'i24.game';
  } catch {}
}
/// A smaller copy of an ESPN image through ESPN's own resizer (https, same picture), anything else as it is.
function b41Small(u, w, h) {
  const s = String(u || ''); if (!/^https?:\/\//.test(s)) return null;
  const m = s.match(/^https?:\/\/a\.espncdn\.com\/(i\/[^?#]+\.(?:png|jpg|jpeg))$/i);
  if (m) return `https://a.espncdn.com/combiner/i?img=/${m[1]}&w=${w}&h=${h}`;
  return /^https:\/\//.test(s) ? s : null;
}
const b41Crest = (x) => b41Small(x?.team?.logo || x?.team?.logos?.[0]?.href || '', 200, 200);
/// An id-based headshot the source itself lists for this athlete (string or {href}); never guessed.
const b41Head = (a) => { const h = a && (typeof a.headshot === 'string' ? a.headshot : a.headshot?.href); return h && /\/headshots\//.test(h) ? b41Small(h, 350, 254) : null; };
const b41LeagueLogo = (league) => b41Small(leagueState.get(league)?.logo || '', 200, 200);
/// Images for one match event: { pick(teamKeysFollowed) → [image, image2] }.
function b41EventImages(league, u, kind, meta) {
  const c = u.c || {}; const comp = c.competitors || []; const sport = sportOf(league);
  const byId = (id) => comp.find((x) => String(x.id || x.team?.id) === String(id));
  const home = comp.find((x) => x.homeAway === 'home') || comp[0] || {};
  const leagueLogo = b41LeagueLogo(league);
  if (INDIVIDUAL.test(league)) {
    const w = comp.find((x) => x.winner);
    const a = ['match', 'result', 'finish', 'set'].includes(kind) ? (w || null) : null;
    const head = a ? b41Head(a.athlete) : null;
    return () => [head || leagueLogo, head ? leagueLogo : null];
  }
  let player = null, team = null;
  if (kind === 'goal' || kind === 'red') {
    const ds = (c.details || []).filter((x) => (kind === 'goal' ? x.scoringPlay : x.redCard));
    let d = null;
    if (kind === 'goal' && meta?.after) { const n = meta.after.reduce((a, b) => a + (+b || 0), 0); d = ds[n - 1] || null; }
    if (kind === 'red' && meta?.count) d = ds[meta.count - 1] || null;
    d = d || ds[ds.length - 1] || null;
    if (d) {
      team = byId(d.team?.id) || null;
      const a = d.athletesInvolved?.[0];
      const own = /own goal/i.test(d.type?.text || '') || (a?.team?.id && d.team?.id && String(a.team.id) !== String(d.team.id));
      if (!own) player = b41Head(a);
    }
  } else if (['td', 'fg', 'turnover', 'hr', 'goal'].includes(kind) || (sport !== 'soccer' && kind === 'try')) {
    const lp = c.situation?.lastPlay;
    if (lp) { team = byId(lp.team?.id) || null; player = b41Head(lp.athletesInvolved?.[0] || lp.athlete); }
  }
  const scorerCrest = team ? b41Crest(team) : null;
  return (followed) => {
    const mine = comp.find((x) => followed.includes(league + '#' + (x.id || x.team?.id)));
    const crest = scorerCrest || b41Crest(mine || home) || leagueLogo;
    return player ? [player, crest] : [crest, crest === leagueLogo ? null : leagueLogo];
  };
}
/// Build 41: "Mute this game" (notification long-press action or the app): no alerts for this game on this device.
function b41GameMuted(d, league, eventId) {
  const m = d && d.mutedGames; if (!Array.isArray(m) || !m.length) return false;
  const k = league + '#' + String(eventId); const now = Date.now();
  return m.some((x) => x && x.k === k && !(x.until && x.until < now));
}
// Every send is logged with its status code and APNs reason (token shown by its last 4 characters only).
function apnsPush(token, payload, headers, what = '') {
  if (!apnsEnabled()) return Promise.resolve({ status: 0, reason: 'apns off' });
  b41Rich(payload, headers);
  return new Promise((resolve) => {
    try {
      if (!apnsSession || apnsSession.closed || apnsSession.destroyed) {
        apnsSession = http2.connect(APNS.host);
        apnsSession.on('error', (e) => { log('apns session', e.message); apnsSession = null; });
        apnsSession.on('goaway', () => { apnsSession = null; });
      }
      const req = apnsSession.request({ ':method': 'POST', ':path': '/3/device/' + token, authorization: 'bearer ' + apnsJWT(), ...headers });
      let body = ''; let code = 0;
      req.setEncoding('utf8');
      req.on('response', (h) => { code = h[':status']; });
      req.on('data', (c) => { body += c; });
      req.on('end', () => {
        let reason = ''; try { reason = body ? JSON.parse(body).reason || '' : ''; } catch {}
        apnsStats.sent++; apnsStats.codes[code] = (apnsStats.codes[code] || 0) + 1;
        apnsStats.last.unshift({ at: new Date().toISOString(), type: headers['apns-push-type'], prio: headers['apns-priority'], tok: last4(token), code, reason, what });
        apnsStats.last.length = Math.min(apnsStats.last.length, 30);
        log('apns', headers['apns-push-type'], 'p' + (headers['apns-priority'] || ''), '…' + last4(token), code, reason, what);
        // Uninstalled app / stale token: forget it so we never push to it again.
        if (code === 410 || /BadDeviceToken|Unregistered|ExpiredToken/.test(reason)) {
          delete tokens.get().devices[token]; delete tokens.get().activities[token]; tokens.save();
          if (subsStore.get()[token]) { delete subsStore.get()[token]; subsStore.save(); }
        }
        resolve({ status: code, reason });
      });
      req.on('error', (e) => { log('apns err', e.message); resolve({ status: 0, reason: e.message }); });
      req.end(JSON.stringify(payload));
    } catch (e) { log('apns err', e.message); resolve({ status: 0, reason: e.message }); }
  });
}
// Match events → SSE for open apps + APNs alerts. Build 8+: every event has its own fixed sport sound (real CC0
// recordings, quiet) and the app sends one switch, `soundMode`: 'on' | 'default' (iOS sound) | 'off' (silent banner).
// Builds ≤ 7 (no soundMode) keep their old per-event picks and old file names, which only those builds bundle.
const SOUNDS = ['i20_goal.caf', 'i20_red.caf', 'i20_var.caf', 'i20_kickoff.caf', 'i20_half.caf', 'i20_full.caf', 'i20_chime.caf', 'i20_bell.caf',
  'i20_swish.caf', 'i20_buzzer.caf', 'i20_crowd.caf', 'i20_kick.caf', 'i20_puck.caf', 'i20_bat.caf', 'i20_pop.caf', 'i20_engine.caf'];
const EVENT_SOUND = {
  'soccer.goal': 'i20_goal.caf', 'soccer.red': 'i20_red.caf', 'soccer.var': 'i20_var.caf', 'soccer.kickoff': 'i20_kickoff.caf', 'soccer.halftime': 'i20_half.caf', 'soccer.secondhalf': 'i20_kickoff.caf', 'soccer.fulltime': 'i20_full.caf',
  'basketball.start': 'i20_kickoff.caf', 'basketball.lead': 'i20_swish.caf', 'basketball.close': 'i20_swish.caf', 'basketball.final': 'i20_buzzer.caf',
  'football.td': 'i20_crowd.caf', 'football.fg': 'i20_kick.caf', 'football.turnover': 'i20_kickoff.caf', 'football.final': 'i20_buzzer.caf',
  'hockey.goal': 'i20_puck.caf', 'hockey.final': 'i20_buzzer.caf',
  'baseball.hr': 'i20_bat.caf', 'baseball.close': 'i20_crowd.caf', 'baseball.final': 'i20_crowd.caf',
  'tennis.set': 'i20_pop.caf', 'tennis.match': 'i20_pop.caf', 'racing.start': 'i20_engine.caf', 'racing.finish': 'i20_engine.caf',
  'mma.start': 'i20_bell.caf', 'mma.result': 'i20_bell.caf', 'boxing.start': 'i20_bell.caf', 'boxing.result': 'i20_bell.caf',
};
const PLAYER_SOUND = { goal: 'i20_goal.caf', card: 'i20_red.caf', rating: 'i20_chime.caf' };
const LEGACY_SOUNDS = ['i20_goal.caf', 'i20_red.caf', 'i20_var.caf', 'i20_kickoff.caf', 'i20_half.caf', 'i20_full.caf',
  'i20_chime.caf', 'i20_bell.caf', 'i20_ping.caf', 'i20_pop.caf', 'i20_rise.caf', 'i20_crowd.caf', 'i20_drum.caf', 'i20_airhorn.caf', 'i20_swish.caf', 'i20_alert.caf'];
const LEGACY_DEFAULT = {
  'soccer.goal': 'i20_goal.caf', 'soccer.red': 'i20_red.caf', 'soccer.var': 'i20_var.caf', 'soccer.kickoff': 'i20_kickoff.caf', 'soccer.halftime': 'i20_half.caf', 'soccer.secondhalf': 'i20_kickoff.caf', 'soccer.fulltime': 'i20_full.caf',
  'basketball.start': 'i20_kickoff.caf', 'basketball.lead': 'i20_var.caf', 'basketball.close': 'i20_red.caf', 'basketball.final': 'i20_full.caf',
  'football.td': 'i20_goal.caf', 'football.fg': 'i20_var.caf', 'football.turnover': 'i20_red.caf', 'football.final': 'i20_full.caf',
  'hockey.goal': 'i20_goal.caf', 'hockey.final': 'i20_full.caf', 'baseball.hr': 'i20_goal.caf', 'baseball.close': 'i20_red.caf', 'baseball.final': 'i20_full.caf',
  'tennis.set': 'i20_full.caf', 'tennis.match': 'i20_full.caf', 'racing.start': 'i20_kickoff.caf', 'racing.finish': 'i20_full.caf',
  'mma.start': 'i20_kickoff.caf', 'mma.result': 'i20_full.caf', 'boxing.start': 'i20_kickoff.caf', 'boxing.result': 'i20_full.caf',
};
/// The aps.sound for one alert to one device (undefined = silent banner).
function soundFor(d, key, fixed) {
  if (d && d.soundMode) return d.soundMode === 'off' ? undefined : d.soundMode === 'default' ? 'default' : (fixed || EVENT_SOUND[key] || 'i20_chime.caf');
  const pick = d && d.sounds ? d.sounds[key] : undefined;                       // build ≤ 7
  if (pick === 'none') return undefined;
  if (pick === 'default') return 'default';
  return LEGACY_SOUNDS.includes(pick) ? pick : (LEGACY_DEFAULT[key] || fixed || 'default');
}
const TITLE = {
  en: { goal: 'GOAL', red: 'RED CARD', var: 'VAR', kickoff: 'KICK-OFF', halftime: 'HALF-TIME', secondhalf: 'SECOND HALF', fulltime: 'FULL-TIME', start: 'UNDERWAY', lead: 'LEAD CHANGE',
    close: 'CLOSE GAME', final: 'FINAL', td: 'TOUCHDOWN', fg: 'FIELD GOAL', turnover: 'TURNOVER', hr: 'HOME RUN', set: 'SET WON', match: 'MATCH WON', finish: 'FINISH', result: 'RESULT',
    wicket: 'WICKET', milestone: 'MILESTONE', try: 'TRY', behind: 'BEHIND' },
  ar: { goal: 'هدف', red: 'بطاقة حمراء', var: 'فار', kickoff: 'انطلاق المباراة', halftime: 'نهاية الشوط الأول', secondhalf: 'بداية الشوط الثاني', fulltime: 'نهاية المباراة', start: 'بدأت', lead: 'تغيّر المتقدّم',
    close: 'مباراة متقاربة', final: 'النهاية', td: 'تاتش داون', fg: 'فيلد غول', turnover: 'فقدان الكرة', hr: 'هوم رن', set: 'حسم مجموعة', match: 'فوز بالمباراة', finish: 'خط النهاية', result: 'النتيجة',
    wicket: 'ويكيت', milestone: 'محطة نقاط', try: 'محاولة', behind: 'خلفية' },
};
const I18N = require('./b24i18n'); Object.assign(TITLE, I18N.TITLE_EXTRA);
function nameOf(x) { return x?.team?.shortDisplayName || x?.team?.displayName || x?.athlete?.shortName || x?.athlete?.displayName || ''; }
function lastDetail(c, pred) { const d = (c.details || []).filter(pred); return d[d.length - 1]; }
function alertText(league, u, kind, meta) {
  const c = u.c || {}; const comp = c.competitors || []; const sport = sportOf(league);
  const homeFirst = sport === 'soccer';
  const home = comp.find((x) => x.homeAway === 'home') || comp[0] || {}, away = comp.find((x) => x.homeAway === 'away') || comp[1] || {};
  const [l, r] = homeFirst ? [home, away] : [away, home];
  const sc = (x) => x.score?.displayValue ?? x.score ?? '';
  // Notif-fix B3: one goal out of several in a poll shows the score right after THAT goal
  // (meta.after is in competitors order, like snapOf's score), not the final score.
  const scEv = (x) => meta?.after ? String(meta.after[comp.indexOf(x)] ?? '') : sc(x);
  let line = INDIVIDUAL.test(league) ? (sport === 'racing' ? (u.e.shortName || u.e.name || '') + (c.type?.abbreviation ? ' · ' + c.type.abbreviation : '') : `${nameOf(comp[0])} vs ${nameOf(comp[1])}`)
    : `${nameOf(l)} ${scEv(l)}–${scEv(r)} ${nameOf(r)}`;
  // The second-half whistle announces the restart only — no score in its text, so it can never spoil.
  if (kind === 'secondhalf') line = `${nameOf(l)} vs ${nameOf(r)}`;
  let who = '';
  const clock = (d) => d?.clock?.displayValue;
  if (kind === 'goal' && sport === 'soccer') { if (meta?.who !== undefined) who = meta.who; else { const d = lastDetail(c, (x) => x.scoringPlay); if (d) who = [d.athletesInvolved?.[0]?.displayName, clock(d)].filter(Boolean).join(' '); } }
  // B3: meta.count picks THIS card/review out of the details (their count is the snapshot's red/var
  // count by construction), so two in one poll name their own players instead of both naming the last.
  if (kind === 'red') { const ds = (c.details || []).filter((x) => x.redCard); const d = (meta?.count ? ds[meta.count - 1] : null) || lastDetail(c, (x) => x.redCard); if (d) who = [d.athletesInvolved?.[0]?.displayName, clock(d)].filter(Boolean).join(' '); }
  if (kind === 'var') { const ds = (c.details || []).filter((x) => /VAR|offside/i.test(x.type?.text || '')); const d = (meta?.count ? ds[meta.count - 1] : null) || lastDetail(c, (x) => /VAR|offside/i.test(x.type?.text || '')); if (d) who = [d.type?.text, clock(d)].filter(Boolean).join(' · '); }
  if (['td', 'fg', 'turnover', 'hr'].includes(kind)) who = c.situation?.lastPlay?.text || '';
  if (kind === 'set' && sport === 'tennis') {
    const total = Math.max(...comp.map((x) => (x.linescores || []).length), 0);
    for (let i = total - 1; i >= 0 && !who; i--) {
      if (c.status?.type?.state === 'in' && i === total - 1) continue;
      const a = parseFloat(comp[0]?.linescores?.[i]?.displayValue ?? comp[0]?.linescores?.[i]?.value ?? '0') || 0;
      const b = parseFloat(comp[1]?.linescores?.[i]?.displayValue ?? comp[1]?.linescores?.[i]?.value ?? '0') || 0;
      if (setComplete(a, b)) who = `${nameOf(comp[0])} ${a}-${b} · set ${i + 1}`;
      else if (setComplete(b, a)) who = `${nameOf(comp[1])} ${b}-${a} · set ${i + 1}`;
    }
  }
  if (kind === 'match' || kind === 'result' || kind === 'finish') { const w = comp.find((x) => x.winner); if (w) who = nameOf(w) + (kind === 'finish' ? ' wins' : ' wins'); }
  if (kind === 'close') who = c.status?.type?.shortDetail || '';
  return { line, who: String(who).slice(0, 160) };
}
function inQuiet(d) {
  const q = d.quiet; if (!q || typeof q.start !== 'number' || typeof q.end !== 'number' || q.start === q.end) return false;
  const now = new Date(Date.now() + (q.tz || 0) * 60000); const m = now.getUTCHours() * 60 + now.getUTCMinutes();
  return q.start < q.end ? (m >= q.start && m < q.end) : (m >= q.start || m < q.end);
}
// Notif-fix B1: spoiler mode. A game is hidden for a device when Hide All Scores is on (spoilerAll), or when
// either competitor is in its spoiler-teams set — the app's own semantics (UserPrefs.hidesScore), with the
// same "league#teamId" keys the device sync sends for `teams`. Old apps send neither field, so absent =
// not hidden and their behaviour is exactly what it was before this fix.
function spoilerHidden(d, teams) {
  if (!d) return false;
  if (d.spoilerAll === true) return true;
  const st = d.spoilerTeams;
  if (!Array.isArray(st) || !st.length || !Array.isArray(teams)) return false;
  return teams.some((t) => st.includes(t));
}
const sentAlerts = new Map(); // dedupe "unit:kind:state" for 10 min
function onMatchEvent(league, u, kind, side, meta) {
  const c = u.c || {}; const e = u.e; const sport = sportOf(league); const key = sport + '.' + kind;
  const snap = snapOf(u);
  // Notif-fix B3: per-event dedup — a goal keys on the score right after it, a red/var on its
  // running count, so each event in a multi-goal/card poll dedups on its own. A single-event poll
  // keys exactly as before (the running state IS the final state), so nothing re-alerts.
  const evScore = meta?.after ? meta.after.join('-') : snap.score.join('-');
  const evReds = kind === 'red' && meta?.count != null ? meta.count : snap.reds;
  const evVars = kind === 'var' && meta?.count != null ? meta.count : snap.vars;
  const evSets = kind === 'set' && meta?.count != null ? meta.count : 0;
  const dk = `${u.id}:${kind}:${evScore}:${evReds}:${evVars}:${evSets}:${snap.lpId}`;
  if (sentAlerts.has(dk)) return;
  sentAlerts.set(dk, Date.now());
  for (const [k, t] of sentAlerts) if (Date.now() - t > 600000) sentAlerts.delete(k);
  const { line, who } = alertText(league, u, kind, meta);
  // `kind` keeps the soccer names the app already understands (goal, red, var…); `key` is the full sport.kind.
  broadcast({ type: 'event', kind, key, league, eventId: e.id, text: line, who }, (cl) => cl.leagues.has(league));
  const teams = (c.competitors || []).map((x) => league + '#' + (x.id || x.team?.id));
  const devices = tokens.get().devices, allSubs = subsStore.get();
  const toks = new Set([...Object.keys(devices), ...Object.keys(allSubs)]);
  let pickImg = null; try { pickImg = b41EventImages(league, u, kind, meta); } catch (x) { log('b41 img', x.message); }
  for (const tok of toks) {
    const d = devices[tok] || { teams: [], leagues: [], master: true };
    if (d.master === false) continue;
    if (b41GameMuted(d, league, e.id)) continue;   // build 41: muted from the notification
    const sub = subFor(allSubs[tok], league, e.id, teams);
    let kinds;
    if (sub) kinds = sub.events;
    else {
      if (!devices[tok]) continue;
      const inLeague = (d.leagues || []).includes(league);
      const muted = d.muted || [];
      const myTeams = (d.teams || []).filter((t) => !muted.includes(t));
      // Build 22: a league's own Scores switch (Settings → Notifications → per league) mutes its league-wide alerts.
      const leagueOn = inLeague && !(d.mutedLeagues || []).includes(league);
      const follows = INDIVIDUAL.test(league) ? leagueOn : (myTeams.some((t) => teams.includes(t)) || (d.onlyTeams === false && leagueOn));
      if (!follows) continue;
      kinds = Array.isArray(d.events) ? d.events : DEFAULT_KINDS;
    }
    if (!kinds.includes(key) && !(sport === 'soccer' && kinds.includes(kind))) continue;
    if (inQuiet(d)) continue;
    if (spoilerHidden(d, teams)) continue;   // notif-fix B1: the title carries the score — never push a hidden game (bell subs included: this gate is past subFor)
    const lang = I18N.LANG(d.lang);
    const title = `${(TITLE[lang] || TITLE.en)[kind] || kind.toUpperCase()} · ${line}`;
    let chosen = soundFor(d, key);
    // The two whistle moments (kick-off + second-half restart) sound like a real referee whistle on
    // builds that bundle whistle.caf and flagged it at registration. soundMode stays untouched: an
    // explicit 'off' (silent banners) still wins, and unflagged devices keep exactly today's sound.
    if (d.whistleSound === true && d.soundMode !== 'off' && (key === 'soccer.kickoff' || key === 'soccer.secondhalf')) chosen = 'whistle.caf';
    let im = []; try { im = pickImg ? pickImg((d.teams || []).filter((t) => !(d.muted || []).includes(t))) : []; } catch {}
    apnsPush(tok, { aps: { alert: { title, body: who || line }, ...(chosen ? { sound: chosen } : {}), 'thread-id': e.id, 'interruption-level': ['goal', 'red', 'td', 'hr'].includes(kind) ? 'time-sensitive' : 'active' },
      kind, key, league, eventId: e.id, ...(im[0] ? { image: im[0] } : {}), ...(im[1] ? { image2: im[1] } : {}) }, { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': '10', 'apns-collapse-id': (u.id + kind + (meta?.after ? ':' + meta.after.join('-') : meta?.count != null ? ':' + meta.count : '')).slice(0, 60) }, 'alert ' + key + ' ' + e.id);
  }
  if (['fulltime', 'final', 'finish', 'result', 'match'].includes(kind) && !INDIVIDUAL.test(league)) endGameSubs(league, e.id);
  if (sport === 'soccer' && ['goal', 'red', 'fulltime'].includes(kind)) playerAlerts(league, u, kind).catch((x) => log('player alerts', x.message));
}
const laLast = new Map(); // token -> { at, key, soft }
function hasActivity(league, eventId) {
  for (const a of Object.values(tokens.get().activities)) if (a.league === league && a.eventId === eventId) return true;
  return false;
}
const COUNTDOWN = /^(basketball|football|hockey)\//;
// Live Activity pushes, every poll for games that have an activity. Score / period / status changes go out at
// once at priority 10; play text and clock start/stop at priority 5, at most one per 5 s per activity.
function onActivityUpdate(league, e, prev, now) {
  if (!apnsEnabled()) return;
  const c = e.competitions?.[0]; const st = c?.status || e.status || {};
  const comp = c?.competitors || [];
  const away = comp.find((x) => x.homeAway === 'away') || comp[0] || {}, home = comp.find((x) => x.homeAway === 'home') || comp[1] || {};
  const REF = 978307200; // Apple reference date (ContentState dates are seconds since 2001-01-01)
  const state = st.type?.state, name = st.type?.name || '';
  const nowS = Date.now() / 1000;
  const stopped = /HALFTIME|END_PERIOD|FINAL|DELAY|END_OF|INTERMISSION/.test(name);
  const soccerRunning = league.startsWith('soccer/') && state === 'in' && !stopped && typeof st.clock === 'number' && st.clock > 0;
  // Countdown clocks: running when the clock moved since the previous poll.
  const cdRunning = COUNTDOWN.test(league) && state === 'in' && !stopped && typeof now?.clock === 'number' && typeof prev?.clock === 'number' && now.clock !== prev.clock && now.clock > 0;
  const lp = c?.situation?.lastPlay;
  const content = { awayScore: String(away.score?.displayValue ?? away.score ?? ''), homeScore: String(home.score?.displayValue ?? home.score ?? ''),
    status: st.type?.shortDetail || '', isLive: state === 'in', isFinal: state === 'post', lastPlay: lp?.text || null,
    lastPlayTeamIsHome: lp?.team?.id ? String(lp.team.id) === String(home.id || home.team?.id) : null, hidden: false,
    updatedAt: nowS - REF };
  if (soccerRunning) content.clockAnchor = nowS - REF - st.clock;
  if (cdRunning) content.clockEnd = nowS - REF + now.clock;
  const hard = [content.awayScore, content.homeScore, st.period || 0, state, name].join('|');
  const soft = [content.lastPlay || '', cdRunning ? 1 : 0, soccerRunning ? 1 : 0, cdRunning ? '' : content.status].join('|');
  let changed = false;
  for (const [tok, a] of Object.entries(tokens.get().activities)) {
    if (a.league !== league || a.eventId !== e.id) continue;
    const p = laLast.get(tok) || { at: 0, key: '', soft: '' };
    const isHard = p.key !== hard || content.isFinal;
    if (!isHard && p.soft === soft) continue;
    if (!isHard && Date.now() - p.at < 5000) continue;
    laLast.set(tok, { at: Date.now(), key: hard, soft });
    const aps = { timestamp: Math.floor(nowS), event: content.isFinal ? 'end' : 'update', 'content-state': content,
      'stale-date': Math.floor(nowS) + 15 * 60 };
    if (content.isFinal) aps['dismissal-date'] = Math.floor(nowS) + 30 * 60;
    apnsPush(tok, { aps }, { 'apns-topic': APNS.topic + '.push-type.liveactivity', 'apns-push-type': 'liveactivity',
      'apns-priority': isHard ? '10' : '5', 'apns-expiration': String(Math.floor(nowS) + 600) }, 'la ' + league.split('/')[1] + ' ' + e.id);
    if (content.isFinal) { delete tokens.get().activities[tok]; laLast.delete(tok); changed = true; }
  }
  if (changed) tokens.save();
}

// ---------------------------------------------------------------- match-centre proxy (cached, rate-limited)
const FM = 'https://www.fotmob.com/api/data';
const cache = new Map(); // key -> { at, ttl, v }
// Build 17 (device telemetry: /mc/team 3 of 5 and /mc/league 2 of 3 failed with 503 "busy"): stale-while-revalidate
// (an expired copy answers at once and refreshes behind), one upstream call per key at a time, and a call over the
// 3-per-second upstream budget waits for its turn (up to 6 s) instead of failing.
const cflight = new Map();
const sleepMs = (ms) => new Promise((r) => setTimeout(r, ms));
async function upstreamTurn() {
  for (let i = 0; i < 60; i++) { if (allow('upstream-mc', 3, 1000)) return true; await sleepMs(100 + Math.random() * 60); }
  return false;
}
function refreshCached(key, ttl, fn) {
  let f = cflight.get(key);
  if (!f) {
    f = (async () => {
      if (!(await upstreamTurn())) { const e = new Error('busy'); e.status = 503; throw e; }
      const v = await fn(); cache.set(key, { at: Date.now(), ttl, v });
      if (cache.size > 2000) cache.delete(cache.keys().next().value);
      return v;
    })().finally(() => cflight.delete(key));
    cflight.set(key, f);
  }
  return f;
}
async function cached(key, ttl, fn) {
  const c = cache.get(key); if (c && Date.now() - c.at < c.ttl) return c.v;
  if (c && Date.now() - c.at < Math.max(c.ttl * 20, 600000)) { refreshCached(key, ttl, fn).catch(() => {}); return c.v; }   // stale: answer now, refresh behind
  return refreshCached(key, ttl, fn);
}
const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/\b(fc|cf|afc|sc|ac|club|de|the)\b/g, '').replace(/[^a-z0-9]/g, '');
function sim(a, b) { a = norm(a); b = norm(b); if (!a || !b) return 0; if (a === b) return 1; if (a.includes(b) || b.includes(a)) return 0.85; let m = 0; for (let i = 0; i < Math.min(a.length, b.length); i++) if (a[i] === b[i]) m++; return m / Math.max(a.length, b.length); }

// ---- team-name matching between the scoreboard and the match centre (accents, club prefixes, short forms, cups)
const TEAM_STOP = new Set(['fc', 'cf', 'afc', 'sc', 'ac', 'club', 'de', 'del', 'la', 'le', 'the', 'cd', 'ud', 'sd', 'rc', 'rcd', 'ss', 'ssc', 'as', 'us', 'sv', 'vfb', 'vfl', 'tsg', 'fsv',
  'bv', 'ca', 'cs', 'sk', 'fk', 'nk', 'if', 'bk', 'calcio', 'football', 'futbol', 'clube', 'cp', 'sad', 'kv', 'krc', 'sl', 'aj', 'ogc', 'osc', 'stade', 'deportivo', 'cfc', 'royal', 'sporting']);
const TEAM_ALIAS = [
  [/\bathletic (club|bilbao)\b/g, 'athletic'], [/\bbilbao athletic\b/g, 'athletic b'], [/\bman(chester)? utd\b/g, 'manchester united'], [/\bman city\b/g, 'manchester city'],
  [/\bmunich\b/g, 'munchen'], [/\bmuenchen\b/g, 'munchen'], [/\bkoln\b|\bcologne\b/g, 'koln'], [/\bpsg\b/g, 'paris saint germain'], [/\bparis sg\b/g, 'paris saint germain'],
  [/\bst\.? /g, 'saint '], [/\bnott?m\b/g, 'nottingham'], [/\bspurs\b/g, 'tottenham'], [/\bwolves\b/g, 'wolverhampton'], [/\butd\b/g, 'united'],
  [/\blafc\b/g, 'los angeles'], [/\bla galaxy\b/g, 'los angeles galaxy'], [/\bny\b/g, 'new york'], [/\binter\b(?! miami)/g, 'internazionale'], [/\bata?letico\b/g, 'atletico'],
  [/\bsporting cp\b/g, 'sporting lisbon'], [/\bbetis\b/g, 'betis'], [/\bbrighton (and|&) hove albion\b/g, 'brighton'], [/\bqpr\b/g, 'queens park rangers'],
  [/\bwest brom(wich albion)?\b/g, 'west bromwich'], [/\bsheff(ield)? (utd|united)\b/g, 'sheffield united'], [/\bsheff(ield)? wed(nesday)?\b/g, 'sheffield wednesday'],
  [/\bborussia (monchengladbach|m'gladbach|mgladbach)\b|\bgladbach\b/g, 'monchengladbach'], [/\bbayer leverkusen\b/g, 'leverkusen'], [/\bdortmund\b/g, 'dortmund'],
  [/\beintracht frankfurt\b/g, 'frankfurt'], [/\bvienna\b/g, 'wien'], [/\btolyatti\b/g, 'togliatti'], [/\bii\b/g, 'b'], [/\bu-?23\b/g, 'b'],
  [/\bsportif\b/g, 'sfk'], [/\bbsc\b/g, 'berlin'], [/\bhamburger\b/g, 'hamburg'], [/\bolympique (de )?marseille\b/g, 'marseille'], [/\bolympique lyonnais\b/g, 'lyon'],
];
function teamTokens(name) {
  let s = String(name || '').toLowerCase().replace(/ı/g, 'i').replace(/ø/g, 'o').replace(/æ/g, 'ae').replace(/ß/g, 'ss').replace(/đ/g, 'd').replace(/ł/g, 'l').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/&/g, ' and ').replace(/[().,'’\-\/]/g, ' ').replace(/\s+/g, ' ').trim();
  for (const [re, to] of TEAM_ALIAS) s = s.replace(re, to);
  const t = s.split(' ').filter((w) => w && !TEAM_STOP.has(w) && !/^\d{4}$/.test(w) && !/^\d$/.test(w));
  return t.length ? t : s.split(' ').filter(Boolean);
}
// Words many clubs share: never enough on their own ("Real Madrid" ≠ "Real Sociedad", "Manchester United" ≠ "Manchester City").
const TEAM_GENERIC = new Set(['real', 'atletico', 'sporting', 'union', 'united', 'city', 'town', 'inter', 'internazionale', 'dynamo', 'dinamo', 'racing', 'olympique',
  'athletic', 'new', 'san', 'saint', 'santa', 'los', 'las', 'al', 'el', 'borussia', 'red', 'young', 'west', 'north', 'south', 'east', 'ad', 'manchester', 'sheffield',
  'bristol', 'nottingham', 'birmingham', 'milan', 'madrid', 'rapid', 'austria', 'wien', 'cluj', 'lisbon', 'paris', 'universidad', 'independiente', 'nacional', 'rovers', 'wanderers', 'albion', 'county']);
const tokEq = (a, b) => a === b || (a.length >= 4 && b.length >= 4 && (a.startsWith(b) || b.startsWith(a)));
/// 0…1: how well two team names agree (token overlap with prefix matches, e.g. Hamburg/Hamburger, Inter/Internazionale).
function teamSim(a, b) {
  const A = teamTokens(a), B = teamTokens(b); if (!A.length || !B.length) return 0;
  if (A.join(' ') === B.join(' ')) return 1;
  const hit = A.filter((x) => B.some((y) => tokEq(x, y))).length;
  const hitB = B.filter((y) => A.some((x) => tokEq(x, y))).length;
  // Reserve / youth / women sides must not match the senior team.
  const tag = (T) => T.filter((w) => ['b', 'u19', 'u21', 'women', 'w', 'femenino', 'feminine', 'reserves', 'youth', 'nxt'].includes(w)).map((w) => (w === 'nxt' || w === 'reserves' ? 'b' : w)).sort().join();
  if (tag(A) !== tag(B)) return 0;
  const tok = Math.max(hit / A.length, hitB / B.length) * (Math.min(hit, hitB) / Math.max(A.length, B.length)) ** 0.25;
  const longest = (T) => T.filter((w) => !TEAM_GENERIC.has(w)).reduce((x, y) => (y.length > x.length ? y : x), '');
  const la = longest(A), lb = longest(B);
  // Same distinctive first word ("Hertha …") or the same longest word ("RS Berkane" / "RSB Berkane").
  const first = (A[0] === B[0] && A[0].length >= 4 && !TEAM_GENERIC.has(A[0])) || (la.length >= 5 && B.some((y) => tokEq(la, y))) || (lb.length >= 5 && A.some((x) => tokEq(x, lb))) ? 0.6 : 0;
  const legacy = sim(a, b);
  return Math.max(tok, first, legacy >= 0.85 ? 0.8 : legacy >= 0.7 ? 0.6 : 0);
}
const ymd = (d) => d.toISOString().slice(0, 10).replace(/-/g, '');
const fmUtc = (m) => { const t = Date.parse(m.status?.utcTime || m.time?.utcTime || ''); return Number.isFinite(t) ? t : null; };
// Since 2026-11-30 the day-list endpoint answers 401 to this client and every call falls back to teamDay —
// but the doomed call itself was paid again on every find (its fallback result is cached nowhere). Remember
// a 401/403 for a few minutes and go straight to the fallback; if the endpoint ever recovers, the memo lapses.
let fmDayDeadUntil = 0;
function loadFindDay(day, home, away) {
  if (Date.now() < fmDayDeadUntil) return teamDay(day, home, away);
  // timezone=UTC: without it the day list follows the caller's location (the VPS got an Asian day and lost evening games).
  return cached('dayutc:' + day, 120000, () => fetchJSON(`${FM}/matches?date=${day}&timezone=UTC`, 8000, UA_MC))
    .catch((e) => { if (e.status === 401 || e.status === 403) { fmDayDeadUntil = Date.now() + 10 * 60000; return teamDay(day, home, away); } throw e; });
}
/// The match centre id for a scoreboard game. Looks at the given UTC day and the days either side (time zones,
/// late kick-offs), every competition (cups included). With `kickoff` (ISO), a match within 3 h of it wins.
async function findMatchRaw(date, home, away, kickoff) {
  const ko = Date.parse(kickoff || '');
  const base = new Date(Date.UTC(+date.slice(0, 4), +date.slice(4, 6) - 1, +date.slice(6, 8)));
  const days = [0, -1, 1].map((o) => ymd(new Date(base.getTime() + o * 86400000)));
  let best = null, score = 0;
  const scan = (d, i) => {
    for (const l of d.leagues || []) for (const m of l.matches || []) {
      const hs = teamSim(m.home?.name, home), as = teamSim(m.away?.name, away);
      const t = fmUtc(m);
      const nearKo = Number.isFinite(ko) && t != null && Math.abs(t - ko) <= 3 * 3600000;
      // Both names agree; or one agrees exactly and the other a little, at the same kick-off time (renamed clubs).
      let s = hs >= 0.5 && as >= 0.5 ? hs + as : nearKo && Math.max(hs, as) >= 0.9 && Math.min(hs, as) >= 0.3 ? hs + as : 0;
      if (!s) { const hx = teamSim(m.home?.name, away), ax = teamSim(m.away?.name, home); if (hx >= 0.7 && ax >= 0.7) s = (hx + ax) * 0.9; } // listed the other way round (neutral venue)
      if (!s) continue;
      if (Number.isFinite(ko) && t != null) { const h = Math.abs(t - ko) / 3600000; if (h > 30) continue; s += h <= 3 ? 0.3 : 0; }
      else if (i > 0) s -= 0.15;               // neighbouring day only wins when it is clearly the better match
      if (s > score) { score = s; best = m; }
    }
  };
  const d0 = await loadFindDay(days[0], home, away);   // the main day's errors (busy) reach the app, which retries
  if (d0) scan(d0, 0);
  if (score < 1.9) {                     // exact on the first day: no need to look further
    // The two neighbouring days are independent: load them together, but scan in the original order
    // (day -1 before day +1, and day +1 only if day -1 did not settle it) so results are unchanged.
    const [dm, dp] = await Promise.all([loadFindDay(days[1], home, away).catch(() => null), loadFindDay(days[2], home, away).catch(() => null)]);
    if (dm) scan(dm, 1);
    if (score < 1.9 && dp) scan(dp, 2);
  }
  return best && score >= 1.15 ? { matchId: String(best.id), score: Math.round(score * 100) / 100 } : null;
}
// A fixture's match-centre id never changes once both feeds list it, yet every user opening the same match
// page paid the full search again. Cache the answer: positives for a day, negatives only briefly (a match
// FotMob has not listed yet must still be found soon after it appears). Errors are never cached.
const findCache = new Map();   // key -> { at, ttl, v }
const findFlight = new Map();  // key -> Promise (one search per fixture at a time)
async function findMatch(date, home, away, kickoff) {
  const key = date + '|' + norm(home) + '|' + norm(away) + '|' + (kickoff || '');
  const c = findCache.get(key);
  if (c && Date.now() - c.at < c.ttl) return c.v;
  let f = findFlight.get(key);
  if (!f) {
    f = findMatchRaw(date, home, away, kickoff).then((v) => {
      findCache.set(key, { at: Date.now(), ttl: v ? 24 * 3600000 : 120000, v });
      if (findCache.size > 2000) findCache.delete(findCache.keys().next().value);
      return v;
    }).finally(() => findFlight.delete(key));
    findFlight.set(key, f);
  }
  return f;
}
// 2026-11-30 hotfix: the day list call answers 401 now. Build the same shape from both clubs' own fixture lists
// (team search + team page, which still work) for that UTC day.
async function teamDay(day, home, away) {
  // The two clubs' chains (suggest + team page) are independent: run them together, then merge in the
  // original home-then-away order with the same first-copy-wins dedup, so the day shape is unchanged.
  const per = async (name) => {
    if (!name) return [];
    try {
      const sg = await cached('sgt:' + norm(name), 6 * 3600e3, () => fetchJSON(`${FM}/search/suggest?term=${encodeURIComponent(name)}&hits=20&lang=en`, 8000, UA_MC));
      const teams = []; for (const g of (Array.isArray(sg) ? sg : [])) for (const x of (g.suggestions || [])) if (x.type === 'team') teams.push(x);
      teams.sort((a, b) => teamSim(b.name, name) - teamSim(a.name, name));
      const t = teams[0]; if (!t || teamSim(t.name, name) < 0.5) return [];
      const tj = await cached('tm:' + t.id, 20 * 60000, () => fetchJSON(`${FM}/teams?id=${t.id}`, 12000, UA_MC));
      const mine = [];
      for (const f of (tj?.fixtures?.allFixtures?.fixtures || [])) {
        const ts = fmUtc(f); if (ts == null || ymd(new Date(ts)) !== day) continue;
        mine.push(f);
      }
      return mine;
    } catch { return []; }
  };
  const [h, a] = await Promise.all([per(home), per(away)]);
  const out = []; const seen = new Set();
  for (const f of [...h, ...a]) { if (seen.has(f.id)) continue; seen.add(f.id); out.push(f); }
  return { leagues: [{ matches: out }] };
}
// FIFA/ISO-3 country code -> flag emoji (England/Scotland/Wales use their tag flags). Unknown -> null.
const CC3 = {"ABW":"AW","AFG":"AF","AGO":"AO","AIA":"AI","ALA":"AX","ALB":"AL","AND":"AD","ARE":"AE","ARG":"AR","ARM":"AM","ASM":"AS","ATA":"AQ","ATF":"TF","ATG":"AG","AUS":"AU","AUT":"AT","AZE":"AZ","BDI":"BI","BEL":"BE","BEN":"BJ","BES":"BQ","BFA":"BF","BGD":"BD","BGR":"BG","BHR":"BH","BHS":"BS","BIH":"BA","BLM":"BL","BLR":"BY","BLZ":"BZ","BMU":"BM","BOL":"BO","BRA":"BR","BRB":"BB","BRN":"BN","BTN":"BT","BVT":"BV","BWA":"BW","CAF":"CF","CAN":"CA","CCK":"CC","CHE":"CH","CHL":"CL","CHN":"CN","CIV":"CI","CMR":"CM","COD":"CD","COG":"CG","COK":"CK","COL":"CO","COM":"KM","CPV":"CV","CRI":"CR","CUB":"CU","CUW":"CW","CXR":"CX","CYM":"KY","CYP":"CY","CZE":"CZ","DEU":"DE","DJI":"DJ","DMA":"DM","DNK":"DK","DOM":"DO","DZA":"DZ","ECU":"EC","EGY":"EG","ERI":"ER","ESH":"EH","ESP":"ES","EST":"EE","ETH":"ET","FIN":"FI","FJI":"FJ","FLK":"FK","FRA":"FR","FRO":"FO","FSM":"FM","GAB":"GA","GBR":"GB","GEO":"GE","GGY":"GG","GHA":"GH","GIB":"GI","GIN":"GN","GLP":"GP","GMB":"GM","GNB":"GW","GNQ":"GQ","GRC":"GR","GRD":"GD","GRL":"GL","GTM":"GT","GUF":"GF","GUM":"GU","GUY":"GY","HKG":"HK","HMD":"HM","HND":"HN","HRV":"HR","HTI":"HT","HUN":"HU","IDN":"ID","IMN":"IM","IND":"IN","IOT":"IO","IRL":"IE","IRN":"IR","IRQ":"IQ","ISL":"IS","ISR":"IL","ITA":"IT","JAM":"JM","JEY":"JE","JOR":"JO","JPN":"JP","KAZ":"KZ","KEN":"KE","KGZ":"KG","KHM":"KH","KIR":"KI","KNA":"KN","KOR":"KR","KWT":"KW","LAO":"LA","LBN":"LB","LBR":"LR","LBY":"LY","LCA":"LC","LIE":"LI","LKA":"LK","LSO":"LS","LTU":"LT","LUX":"LU","LVA":"LV","MAC":"MO","MAF":"MF","MAR":"MA","MCO":"MC","MDA":"MD","MDG":"MG","MDV":"MV","MEX":"MX","MHL":"MH","MKD":"MK","MLI":"ML","MLT":"MT","MMR":"MM","MNE":"ME","MNG":"MN","MNP":"MP","MOZ":"MZ","MRT":"MR","MSR":"MS","MTQ":"MQ","MUS":"MU","MWI":"MW","MYS":"MY","MYT":"YT","NAM":"NA","NCL":"NC","NER":"NE","NFK":"NF","NGA":"NG","NIC":"NI","NIU":"NU","NLD":"NL","NOR":"NO","NPL":"NP","NRU":"NR","NZL":"NZ","OMN":"OM","PAK":"PK","PAN":"PA","PCN":"PN","PER":"PE","PHL":"PH","PLW":"PW","PNG":"PG","POL":"PL","PRI":"PR","PRK":"KP","PRT":"PT","PRY":"PY","PSE":"PS","PYF":"PF","QAT":"QA","REU":"RE","ROU":"RO","RUS":"RU","RWA":"RW","SAU":"SA","SDN":"SD","SEN":"SN","SGP":"SG","SGS":"GS","SHN":"SH","SJM":"SJ","SLB":"SB","SLE":"SL","SLV":"SV","SMR":"SM","SOM":"SO","SPM":"PM","SRB":"RS","SSD":"SS","STP":"ST","SUR":"SR","SVK":"SK","SVN":"SI","SWE":"SE","SWZ":"SZ","SXM":"SX","SYC":"SC","SYR":"SY","TCA":"TC","TCD":"TD","TGO":"TG","THA":"TH","TJK":"TJ","TKL":"TK","TKM":"TM","TLS":"TL","TON":"TO","TTO":"TT","TUN":"TN","TUR":"TR","TUV":"TV","TWN":"TW","TZA":"TZ","UGA":"UG","UKR":"UA","UMI":"UM","URY":"UY","USA":"US","UZB":"UZ","VAT":"VA","VCT":"VC","VEN":"VE","VGB":"VG","VIR":"VI","VNM":"VN","VUT":"VU","WLF":"WF","WSM":"WS","YEM":"YE","ZAF":"ZA","ZMB":"ZM","ZWE":"ZW","GER":"DE","NED":"NL","POR":"PT","SUI":"CH","CRO":"HR","DEN":"DK","URU":"UY","PAR":"PY","CHI":"CL","ALG":"DZ","RSA":"ZA","KSA":"SA","UAE":"AE","IRI":"IR","GRE":"GR","BUL":"BG","SLO":"SI","KOS":"XK","ZAM":"ZM","ZIM":"ZW","ANG":"AO","GUI":"GN","CGO":"CG","TOG":"TG","MAD":"MG","BOT":"BW","HAI":"HT","HON":"HN","GUA":"GT","CRC":"CR","TRI":"TT","PHI":"PH","INA":"ID","MAS":"MY","VIE":"VN","KUW":"KW","OMA":"OM","LIB":"LB","PLE":"PS","KVX":"XK","GAM":"GM","MTN":"MR","SUD":"SD","BAN":"BD","NEP":"NP","SRI":"LK","TPE":"TW","MGL":"MN","ARU":"AW","SKN":"KN","VIN":"VC","GRN":"GD","BER":"BM","CAY":"KY","BRU":"BN","CAM":"KH","MYA":"MM","FIJ":"FJ","SAM":"WS","TAH":"PF","VAN":"VU","SOL":"SB","TGA":"TO","CHA":"TD","CTA":"CF","EQG":"GQ","SEY":"SC","MRI":"MU","LES":"LS","MAW":"MW","TAN":"TZ","DRC":"CD","NIG":"NE","ANT":"AG","BAH":"BS","PUR":"PR","ISV":"VI","NCA":"NI","ESA":"SV","BHU":"BT","ASA":"AS","SIN":"SG"};
function flagOf(c3) {
  const c = String(c3 || '').toUpperCase();
  const sub = { ENG: 'gbeng', SCO: 'gbsct', WAL: 'gbwls' }[c];
  if (sub) return String.fromCodePoint(0x1F3F4, ...[...sub].map((ch) => 0xE0000 + ch.charCodeAt(0)), 0xE007F);
  const a2 = c === 'NIR' ? 'GB' : CC3[c]; if (!a2 || !/^[A-Z]{2}$/.test(a2)) return null;
  return String.fromCodePoint(...[...a2].map((ch) => 0x1F1E6 + ch.charCodeAt(0) - 65));
}
// Usual position id: 0 keeper, 1 defender, 2 midfielder, 3 forward.
function positionOf(id) { return ['keeper', 'defender', 'midfielder', 'forward'][id] || null; }
function coachOf(c) { return c && c.name ? { id: c.id ? String(c.id) : null, name: c.name, age: c.age ?? null, country: c.countryName || null, flag: flagOf(c.countryCode) } : null; }
function squadOf(t) { return t ? { avgAge: typeof t.averageStarterAge === 'number' ? Math.round(t.averageStarterAge * 10) / 10 : null, value: typeof t.totalStarterMarketValue === 'number' ? t.totalStarterMarketValue : null } : null; }
function trimMatch(j) {
  const c = j.content || {}, mf = c.matchFacts || {}, lu = c.lineup || {};
  const side = (t) => t ? {
    id: t.id, name: t.name, rating: t.rating, formation: t.formation, lineupType: lu.lineupType,
    starters: (t.starters || []).map(pl), subs: (t.subs || []).map(pl),
    unavailable: (t.unavailable || []).map((p) => ({ id: p.id, name: p.name, number: p.shirtNumber, flag: flagOf(p.countryCode), age: typeof p.age === 'number' ? p.age : null, type: p.unavailability?.type, injury: p.unavailability?.injuryId || p.unavailability?.type, expectedReturn: p.unavailability?.expectedReturn })),
  } : null;
  function pl(p) { return { id: p.id, name: p.name, number: p.shirtNumber, rating: p.performance?.rating ?? null, x: p.verticalLayout?.x, y: p.verticalLayout?.y, potm: false, captain: !!p.isCaptain,
    age: typeof p.age === 'number' ? p.age : null, flag: flagOf(p.countryCode), country: p.countryName || null,
    value: typeof p.marketValue === 'number' && p.marketValue > 0 ? p.marketValue : null, pos: positionOf(p.usualPlayingPositionId ?? p.positionId),
    events: (p.performance?.events || []).map((e) => e.type), subs: (p.performance?.substitutionEvents || []).map((s) => ({ time: s.time, type: s.type })),
    dist: typeof p.performance?.totalDistanceCovered === 'number' ? p.performance.totalDistanceCovered : null,
    speed: typeof p.performance?.topSpeed === 'number' ? p.performance.topSpeed : null,
    fantasy: typeof p.performance?.fantasyScore === 'number' ? p.performance.fantasyScore : null,
    rankDist: p.rankings?.totalDistanceCovered?.rank ?? null, rankDistOf: p.rankings?.totalDistanceCovered?.totalPlayers ?? null,
    rankSpeed: p.rankings?.topSpeed?.rank ?? null, rankSpeedOf: p.rankings?.topSpeed?.totalPlayers ?? null }; }
  const groups = c.stats?.Periods?.All?.stats || [];
  // Soccer gaps #2: the same shaping for the FirstHalf / SecondHalf splits (the Stats tab's period selector).
  const periodStats = (per) => {
    const gs = per?.stats || [];
    const t = gs.find((x) => x.key === 'top_stats');
    return { topStats: (t?.stats || []).map((x) => ({ key: x.key, title: x.title, home: String(x.stats?.[0] ?? ''), away: String(x.stats?.[1] ?? '') })),
      statGroups: gs.filter((g) => g.key !== 'top_stats').map((g) => ({ key: g.key, title: g.title, rows: statRows(g) })).filter((g) => g.rows.length) };
  };
  // Soccer gaps #4: attacking thirds (left / centre / right %), total + per half.
  const zoneLine = (z) => z ? { all: [z.total?.left ?? 0, z.total?.center ?? 0, z.total?.right ?? 0], fh: [z.firstHalf?.left ?? 0, z.firstHalf?.center ?? 0, z.firstHalf?.right ?? 0], sh: [z.secondHalf?.left ?? 0, z.secondHalf?.center ?? 0, z.secondHalf?.right ?? 0] } : null;
  const top = groups.find((s) => s.key === 'top_stats');
  const ib = mf.infoBox || {};
  const ref = ib.Referee || null;
  const rstat = (t) => (ref?.stats || []).find((x) => x.type === t) || null;
  const statRows = (g) => (g.stats || []).filter((x) => x.type !== 'title' && Array.isArray(x.stats)).map((x) => ({ key: x.key, title: x.title, home: String(x.stats?.[0] ?? ''), away: String(x.stats?.[1] ?? '') }));
  // Soccer gaps #14: form entries carry the match behind each letter (opponent, score, date, venue).
  const form = (mf.teamForm || []).map((arr) => (arr || []).slice(0, 5).map((f) => {
    const ourHome = f.home?.isOurTeam === true;
    return { r: f.resultString || '', opp: (ourHome ? f.away?.name : f.home?.name) || '', score: f.score || '',
      date: fmDate(f.date?.utcTime || f.tooltipText?.utcTime), home: ourHome };
  }));
  // Soccer gaps #20: one side's season top scorer line (name + goals / assists / appearances).
  const topScorerOf = (p) => p ? { id: p.playerId ?? null, name: p.fullName || '', goals: p.stats?.goals ?? 0, assists: p.stats?.goalAssist ?? 0, apps: p.stats?.gamesPlayed ?? 0 } : null;
  const topPlayerOf = (p) => ({ id: p.playerId ?? null, name: p.name?.fullName || '', rating: typeof p.playerRating === 'number' ? p.playerRating : null, pos: p.positionLabel?.label || null });
  // Soccer gaps #16: substitution reasons live on the lineup players' own substitution events, keyed by player + type + minute.
  const subReasons = {};
  for (const t of [lu.homeTeam, lu.awayTeam]) for (const p of [...(t?.starters || []), ...(t?.subs || [])])
    for (const se of p.performance?.substitutionEvents || []) if (se.reason) subReasons[String(p.id) + '|' + se.type + '|' + se.time] = se.reason;
  // Soccer gaps #1: the per-player match stat sheet (5 groups, ~30 stats per player) — values formatted here
  // (fractions as "20/30", distance in km, speed in km/h); entries with no value or no key never ship.
  const fmtStat = (e) => {
    const st = e && e.stat; if (!st || st.value == null || typeof st.value === 'boolean') return null;
    const v = st.value;
    switch (st.type) {
      case 'integer': case 'fantasyPoints': return String(Math.round(v));
      case 'double': return String(Math.round(v * 100) / 100);
      case 'speed': return (Math.round(v * 10) / 10) + ' km/h';
      case 'distance': case 'distanceWithPercentage': return (Math.round(v / 10) / 100) + ' km';
      case 'fractionWithPercentage': return st.total != null ? v + '/' + st.total : String(v);
      default: return String(v);
    }
  };
  const playerStats = {};
  for (const [pid, p] of Object.entries(c.playerStats || {})) {
    const groups = (p.stats || []).map((g) => ({ key: g.key, title: g.title, rows: Object.entries(g.stats || {}).map(([label, e]) => {
      const value = e && e.key ? fmtStat(e) : null;
      // The rating row's source label names the provider — never ship it (the UI shows no source names).
      return value == null ? null : { key: e.key, label: e.key === 'rating_title' ? 'Rating' : label, value };
    }).filter(Boolean) })).filter((g) => g.rows.length);
    if (groups.length) playerStats[pid] = groups;
  }
  const w = c.weather || null;
  return {
    potm: mf.playerOfTheMatch ? { id: mf.playerOfTheMatch.id, name: mf.playerOfTheMatch.name?.fullName, rating: mf.playerOfTheMatch.rating?.num } : null,
    momentum: (c.momentum?.main?.data || []).map((d) => [d.minute, d.value]),
    shots: (c.shotmap?.shots || []).map((s) => ({ teamId: s.teamId, player: s.playerName, playerId: s.playerId, x: s.x, y: s.y, min: s.min, xg: s.expectedGoals, type: s.eventType, onTarget: s.isOnTarget,
      added: s.minAdded ?? null, situation: s.situation || null, shotType: s.shotType || null, gy: s.goalCrossedY ?? null, gz: s.goalCrossedZ ?? null, own: !!s.isOwnGoal, period: s.period || null,
      xgot: s.expectedGoalsOnTarget ?? null, blocked: !!s.isBlocked, bx: s.blockedX ?? null, by: s.blockedY ?? null, offLine: !!s.isSavedOffLine, keeperId: s.keeperId ?? null })),
    topStats: (top?.stats || []).map((s) => ({ key: s.key, title: s.title, home: String(s.stats?.[0] ?? ''), away: String(s.stats?.[1] ?? '') })),
    statGroups: groups.filter((g) => g.key !== 'top_stats').map((g) => ({ key: g.key, title: g.title, rows: statRows(g) })).filter((g) => g.rows.length),
    events: (mf.events?.events || []).map((e) => ({ type: e.type, time: e.time, added: e.overloadTime || null, isHome: e.isHome, player: e.nameStr || e.player?.name || null, playerId: e.playerId || e.player?.id || null,
      card: e.card || null, homeScore: e.homeScore, awayScore: e.awayScore, assist: e.assistStr || null,
      subIn: e.swap?.[0]?.name || null, subOut: e.swap?.[1]?.name || null, injured: e.injuredPlayerOut || false,
      subInId: e.swap?.[0]?.id != null ? String(e.swap[0].id) : null, subOutId: e.swap?.[1]?.id != null ? String(e.swap[1].id) : null,
      subReason: (e.swap?.[0]?.id != null ? subReasons[String(e.swap[0].id) + '|subIn|' + e.time] : null) || (e.swap?.[1]?.id != null ? subReasons[String(e.swap[1].id) + '|subOut|' + e.time] : null) || null,
      cardReason: e.cardReason?.defaultText || e.cardDescription || null, goalDesc: e.goalDescription || e.suffix || null, addedStr: e.minutesAddedStr || null,
      var: e.VAR?.decision?.value?.[0] || null, half: e.halfStrShort || null, addedMin: e.minutesAddedInput || null, ownGoal: !!e.ownGoal, penalty: e.goalDescriptionKey === 'penalty' || /penalty/i.test(e.goalDescription || '') })),
    home: side(lu.homeTeam), away: side(lu.awayTeam),
    coaches: { home: lu.homeTeam?.coach?.name || null, away: lu.awayTeam?.coach?.name || null },
    coachInfo: { home: coachOf(lu.homeTeam?.coach), away: coachOf(lu.awayTeam?.coach) },
    squadInfo: { home: squadOf(lu.homeTeam), away: squadOf(lu.awayTeam) },
    hasVideo: !!(mf.highlights && /youtube\.com\/watch\?v=/.test(mf.highlights.url || '')),
    h2h: c.h2h?.summary || null,
    h2hMatches: (c.h2h?.matches || []).filter((m) => m.status?.finished).slice(0, 10).map((m) => ({ utc: fmDate(m.status?.utcTime || m.time?.utcTime), home: m.home?.name, away: m.away?.name, score: m.status?.scoreStr || '', league: m.league?.name })),
    // Soccer gaps #21: the next meeting between the two, when the payload lists one.
    nextMeeting: (() => { const m = (c.h2h?.matches || []).find((x) => !x.status?.finished && !x.status?.cancelled && !x.status?.started);
      return m ? { utc: fmDate(m.status?.utcTime || m.time?.utcTime), home: m.home?.name, away: m.away?.name, score: '', league: m.league?.name } : null; })(),
    form,
    info: {
      venue: ib.Stadium?.name || null, city: ib.Stadium?.city || null, capacity: ib.Stadium?.capacity || null, attendance: ib.Attendance || null,
      country: ib.Stadium?.country || null, surface: ib.Stadium?.surface || null, lat: ib.Stadium?.lat ?? null, lon: ib.Stadium?.long ?? null,
      kickoff: fmDate(ib['Match Date']?.utcTime), round: ib.Tournament?.round || null, leagueId: ib.Tournament?.id ?? ib.Tournament?.parentLeagueId ?? null,
      referee: ref ? { name: ref.text, country: ref.country || null, matches: rstat('matches')?.value ?? null,
        yellows: rstat('yellowCards')?.value ?? null, yellowsAvg: rstat('yellowCards')?.average ?? null, yellowsFill: rstat('yellowCards')?.fillPercentage ?? null,
        fouls: rstat('fouls')?.value ?? null, foulsAvg: rstat('fouls')?.average ?? null, foulsFill: rstat('fouls')?.fillPercentage ?? null,
        reds: rstat('redCards')?.value ?? null, penalties: rstat('penalties')?.value ?? null } : null,
    },
    weather: w && typeof w.temperature === 'number' ? { temp: w.temperature, desc: w.description || null, humidity: w.relativeHumidity ?? null, wind: w.windSpeed ?? null,
      windDir: w.windDirectionCardinal || null, precip: typeof w.precipitation === 'number' ? w.precipitation : null, cloud: typeof w.cloudCover === 'number' ? w.cloudCover : null } : null,
    playerStats,
    periods: { fh: periodStats(c.stats?.Periods?.FirstHalf), sh: periodStats(c.stats?.Periods?.SecondHalf) },
    // Soccer gaps #11: ready-made stat facts (text only, capped).
    insights: (mf.insights || []).filter((x) => x && x.text).slice(0, 6).map((x) => ({ text: x.text,
      home: x.teamId == null ? null : String(x.teamId) === String(lu.homeTeam?.id), playerId: x.playerId ?? null })),
    // Soccer gaps #20: top-3 rated per side + each club's season top scorer.
    topPlayers: { home: (mf.topPlayers?.homeTopPlayers || []).slice(0, 3).map(topPlayerOf), away: (mf.topPlayers?.awayTopPlayers || []).slice(0, 3).map(topPlayerOf) },
    topScorers: { home: topScorerOf(mf.topScorers?.homePlayer), away: topScorerOf(mf.topScorers?.awayPlayer) },
    // Soccer gaps #17: a VAR review is running right now (the settled decisions already ride the events list).
    pendingVAR: !!j.hasPendingVAR,
    // Soccer gaps #13: penalty-shootout kicks for cup matches (null in league payloads — nil-tolerant both sides).
    shootout: (mf.events?.penaltyShootoutEvents || []).map((e) => ({ player: e.nameStr || e.player?.name || null, isHome: !!e.isHome,
      scored: e.type === 'Goal' || e.scored === true || /goal/i.test(e.shotResult || ''),
      penScore: Array.isArray(e.penShootoutScore) ? e.penShootoutScore : null })),
    zones: c.attackingZones ? { home: zoneLine(c.attackingZones.home), away: zoneLine(c.attackingZones.away) } : null,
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
  // Build 15 (owner: every team has its own transfers): players in / out (this and last window as the feed lists
  // them), the other club with its crest, fee / free / loan, date. Contract extensions are left out.
  const trOf = (x, dir) => {
    const inn = dir === 'in';
    const ft = String(x.fee?.feeText || '').toLowerCase();
    return { dir, playerId: String(x.playerId || ''), name: x.name || '', pos: x.position?.label || null, date: fmDate(x.transferDate),
      clubId: String((inn ? x.fromClubId : x.toClubId) || ''), club: (inn ? (x.fromClubFullName || x.fromClub) : (x.toClubFullName || x.toClub)) || '',
      fee: typeof x.fee?.value === 'number' && x.fee.value > 0 ? x.fee.value : null,
      free: /free/.test(ft), loan: !!x.onLoan || /loan/.test(ft),
      until: (fmDate(x.toDate) || '').slice(0, 10) || null };   // build 18: contract (or loan) end, when the feed has it
  };
  const trData = t.transfers?.data || {};
  const transfers = [
    ...(trData['Players in'] || []).filter((x) => !x.contractExtension).slice(0, 40).map((x) => trOf(x, 'in')),
    ...(trData['Players out'] || []).filter((x) => !x.contractExtension).slice(0, 40).map((x) => trOf(x, 'out')),
  ];
  return { teamId: String(id), trophies, transfers, last10, upcoming, injured, topScorer: top ? { id: String(top.id), name: top.name, goals: top.goals || 0, assists: top.assists || 0 } : null, players, tablePos: posOf(id) };
}

// Soccer gaps #7: the full officials crew (referee, assistants, fourth official, VAR + assistant) for a
// Premier League match, from the league's own public feed — matched by kick-off date + both club names,
// then read off the fixture itself. Cached a day; any failure leaves the field out entirely.
async function plOfficials(v) {
  const date = String(v.info?.kickoff || '').slice(0, 10);
  const home = v.home?.name, away = v.away?.name;
  if (!/^\d{4}-\d\d-\d\d$/.test(date) || !home || !away) return null;
  try {
    return await cached('crew:' + date + ':' + home + ':' + away, 24 * 3600e3, async () => {
      const list = await fetchJSON(`https://footballapi.pulselive.com/football/fixtures?comps=1&compCodeForApi=PL&startDate=${date}&endDate=${date}&pageSize=30&page=0`, 10000, UA_MC);
      const fx = (list.content || []).find((f) => {
        const names = (f.teams || []).map((t) => t.team?.name || '');
        return names.some((n) => sim(n, home) > 0.8) && names.some((n) => sim(n, away) > 0.8);
      });
      if (!fx) return null;
      const full = await fetchJSON(`https://footballapi.pulselive.com/football/fixtures/${fx.id}`, 10000, UA_MC);
      const roles = { MAIN: 'Referee', FOURTH_OFFICIAL: 'Fourth official', VAR: 'VAR', ASSISTANT_VAR: 'Assistant VAR' };
      const crew = (full.matchOfficials || []).map((o) => ({ role: roles[o.role] || 'Assistant referee', name: o.name?.display || '' })).filter((o) => o.name);
      return crew.length ? crew : null;
    });
  } catch { return null; }
}

// ---------------------------------------------------------------- routes
const routes = {
  'GET /kinds': (req, res) => send(res, 200, { kinds: KINDS, defaults: DEFAULT_KINDS }),
  'GET /health': (req, res) => send(res, 200, { ok: true, clients: clients.size, leagues: [...leagueState.entries()].map(([l, s]) => ({ l, live: s.live, events: s.snap.size, failures: s.failures })), apns: apnsEnabled(), apnsEnv: APNS.host.includes('sandbox') ? 'sandbox' : 'production', apnsSent: apnsStats.sent, apnsCodes: apnsStats.codes, activities: Object.keys(tokens.get().activities).length, devices: Object.keys(tokens.get().devices).length, uptime: Math.round(process.uptime()) }),
  'GET /events': (req, res, url) => {
    const leagues = new Set(clean(url.searchParams.get('leagues'), 2000).split(',').filter(Boolean).slice(0, 60));
    res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' });
    res.write('retry: 3000\n\n');
    const c = { res, leagues }; clients.add(c);
    req.on('close', () => { clients.delete(c); });
  },
  'POST /register/activity': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad' });
    tokens.get().activities[tok] = { league: clean(b.league), eventId: clean(b.eventId, 20), device: clean(b.device, 64), at: Date.now() }; tokens.save();
    log('register activity …' + last4(tok), clean(b.league), clean(b.eventId, 20));
    send(res, 200, { ok: true, apns: apnsEnabled() });
  },
  'POST /register/device': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad' });
    const q = b.quiet && typeof b.quiet === 'object' ? { start: +b.quiet.start | 0, end: +b.quiet.end | 0, tz: +b.quiet.tz | 0 } : null;
    const sounds = {};
    if (b.sounds && typeof b.sounds === 'object') for (const [k, v] of Object.entries(b.sounds)) if (ALL_KINDS.includes(k) && (LEGACY_SOUNDS.includes(v) || v === 'default' || v === 'none')) sounds[k] = v;
    const soundMode = ['on', 'default', 'off'].includes(b.soundMode) ? b.soundMode : undefined;
    const evs = Array.isArray(b.events) ? b.events.map((k) => (KINDS.soccer.includes(k) ? 'soccer.' + k : k)).filter((k) => ALL_KINDS.includes(k)) : DEFAULT_KINDS;
    tokens.get().devices[tok] = { teams: (Array.isArray(b.teams) ? b.teams : []).map((t) => clean(t)).slice(0, 80),
      leagues: (Array.isArray(b.leagues) ? b.leagues : []).map((t) => clean(t, 40)).slice(0, 40),
      events: evs, sounds, soundMode, quiet: q, master: b.master !== false,
      muted: (Array.isArray(b.muted) ? b.muted : []).map((t) => clean(t)).slice(0, 80), onlyTeams: b.onlyTeams !== false, lang: I18N.LANG(b.lang), at: Date.now(),
      // Notif-fix B1: spoiler state (Hide All Scores + per-team spoiler set), stored so every firing path can
      // refuse to push a score this device hides. Absent from old apps → false / [] → nothing is hidden.
      spoilerAll: b.spoilerAll === true,
      spoilerTeams: (Array.isArray(b.spoilerTeams) ? b.spoilerTeams : []).map((t) => clean(t)).slice(0, 80),
      // Whistle builds bundle whistle.caf (a real referee-whistle blast) and say so here; only those
      // devices get it named as the sound of the two whistle moments (see onMatchEvent). Absent = false.
      whistleSound: b.whistleSound === true,
      // Build 8: followed players (alerts for their goals, red cards and full-time rating) and Match Day.
      device: clean(b.device, 64), matchDay: b.matchDay === true, lineups: b.lineups === true,
      players: (Array.isArray(b.players) ? b.players : []).slice(0, 40).map((x) => ({ id: clean(x && x.id, 20), name: clean(x && x.name, 60), team: clean(x && x.team, 60) })).filter((x) => x.name),
      playerKinds: (Array.isArray(b.playerKinds) ? b.playerKinds : ['goal', 'card', 'rating']).filter((k) => ['goal', 'card', 'rating'].includes(k)),
      leagueNames: Object.fromEntries(Object.entries(b.leagueNames && typeof b.leagueNames === 'object' ? b.leagueNames : {}).slice(0, 80).map(([k, v]) => [clean(k, 40), String(v || '').slice(0, 40)])),
      // Build 22: names of the followed teams (news / video matching), per-league and per-player Scores switches, and
      // the News / Videos prefs (master switches + per target {n, v}); only build-22+ apps send `media`.
      teamNames: Object.fromEntries(Object.entries(b.teamNames && typeof b.teamNames === 'object' ? b.teamNames : {}).slice(0, 80).map(([k, v]) => [clean(k), String(v || '').slice(0, 60)])),
      teamTitles: Object.fromEntries(Object.entries(b.teamTitles && typeof b.teamTitles === 'object' ? b.teamTitles : {}).slice(0, 80).map(([k, v]) => [clean(k), String(v || '').slice(0, 60)])),
      mutedLeagues: (Array.isArray(b.mutedLeagues) ? b.mutedLeagues : []).map((t) => clean(t, 40)).slice(0, 40),
      mutedPlayers: (Array.isArray(b.mutedPlayers) ? b.mutedPlayers : []).map((t) => clean(t, 20)).slice(0, 40),
      // Build 41: per-game mute ("league#eventId", until ms); old apps send none → the relay keeps what /mute/game set.
      mutedGames: Array.isArray(b.mutedGames) ? b.mutedGames.slice(0, 60).map((x) => ({ k: clean(x && x.k, 70), until: Math.min(+(x && x.until) || 0, Date.now() + 2 * 864e5) || Date.now() + 864e5 })).filter((x) => /^[a-z\-]+\/[a-z0-9.\-]+#[\w.-]+$/.test(x.k))
        : (tokens.get().devices[tok]?.mutedGames || []),
      media: b.media && typeof b.media === 'object' ? { news: b.media.news !== false, videos: b.media.videos !== false,
        items: Object.fromEntries(Object.entries(b.media.items && typeof b.media.items === 'object' ? b.media.items : {}).slice(0, 200)
          .map(([k, v]) => [clean(k, 80), { ...(typeof v?.n === 'boolean' ? { n: v.n } : {}), ...(typeof v?.v === 'boolean' ? { v: v.v } : {}) }])) } : undefined }; tokens.save();
    { const d = tokens.get().devices[tok]; log('register device …' + last4(tok), 'teams', d.teams.length, 'leagues', d.leagues.length, 'events', d.events.length, 'master', d.master); }
    send(res, 200, { ok: true, apns: apnsEnabled() });
  },
  'POST /la/end': async (req, res) => {
    const b = await readBody(req); const dev = clean(b.device, 64), league = clean(b.league), ev = clean(b.eventId, 20);
    let n = 0;
    for (const [tok, a] of Object.entries(tokens.get().activities)) if (a.league === league && a.eventId === ev && (!a.device || a.device === dev)) { delete tokens.get().activities[tok]; laLast.delete(tok); n++; }
    if (n) tokens.save();
    log('la end', league, ev, 'removed', n);
    send(res, 200, { ok: true, removed: n });
  },
  'POST /la/start-token': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad' });
    const all = tokens.get(); all.startTokens = all.startTokens || {};
    all.startTokens[clean(b.device, 64) || tok] = { token: tok, at: Date.now() }; tokens.save();
    log('register start-token …' + last4(tok));
    send(res, 200, { ok: true });
  },
  // Settings → Notifications → "Send test notification": one alert to this device right now, with its sound.
  'POST /test/push': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad token' });
    if (!allow('test:' + tok, 5, 60000)) return send(res, 429, { error: 'slow down' });
    const sound = SOUNDS.includes(b.sound) || LEGACY_SOUNDS.includes(b.sound) || b.sound === 'default' ? b.sound : b.sound === 'none' ? undefined : 'i20_goal.caf';
    const lg = I18N.LANG(b.lang);
    const r = await apnsPush(tok, { aps: { alert: { title: I18N.t('testTitle', lg), body: I18N.t('testBody', lg) },
      ...(sound ? { sound } : {}), 'interruption-level': 'active' }, kind: 'test' }, { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': '10' }, 'test');
    send(res, r.status === 200 ? 200 : 502, { ok: r.status === 200, status: r.status, reason: r.reason || null });
  },
  // Build 41: "Mute this game" from a notification's long-press menu (works with the app in the background).
  'POST /mute/game': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad token' });
    if (!allow('mute:' + tok, 30, 60000)) return send(res, 429, { error: 'slow down' });
    const league = clean(b.league, 40), id = clean(b.id, 40);
    if (!/^[a-z\-]+\/[a-z0-9.\-]+$/.test(league) || !/^[\w.-]+$/.test(id)) return send(res, 400, { error: 'bad game' });
    const d = tokens.get().devices[tok]; if (!d) return send(res, 404, { error: 'unknown device' });
    const k = league + '#' + id; const until = Date.now() + 18 * 3600e3;
    d.mutedGames = (d.mutedGames || []).filter((x) => x && x.k !== k && !(x.until && x.until < Date.now())).concat([{ k, until }]).slice(-60);
    if (b.on === false) d.mutedGames = d.mutedGames.filter((x) => x.k !== k);
    tokens.save(); log('mute game …' + last4(tok), k, b.on === false ? 'off' : 'on');
    send(res, 200, { ok: true, muted: b.on !== false });
  },
  'GET /apns/last': (req, res) => send(res, 200, { env: APNS.host, ...apnsStats }),
  // Bell subscriptions (keyed by push token; no account).
  'POST /subscribe': async (req, res) => {
    const b = await readBody(req); const tok = clean(b.token, 200);
    if (!/^[0-9a-f]{32,200}$/.test(tok)) return send(res, 400, { error: 'bad token' });
    if (!allow('sub:' + tok, 60, 60000)) return send(res, 429, { error: 'slow down' });
    const x = cleanSub(b); if (!x) return send(res, 400, { error: 'bad subscription' });
    const all = subsStore.get(); const list = (all[tok] || []).filter((y) => subKey(y) !== subKey(x));
    list.push(x); all[tok] = list.slice(-200); subsStore.save();
    log('subscribe …' + last4(tok), x.scope, x.league, x.id, 'subs', all[tok].length);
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
    const kickoff = clean(url.searchParams.get('kickoff'), 30);
    if (!/^\d{8}$/.test(date)) return send(res, 400, { error: 'bad date' });
    try { const m = await findMatch(date, home, away, kickoff); send(res, m ? 200 : 404, m || { error: 'not found' }); } catch (e) { send(res, e.status || 502, { error: e.message }); }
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
    try { let v = await cached('m:' + id, live ? 15000 : 600000, async () => trimMatch(await fetchJSON(`${FM}/matchDetails?matchId=${id}`, 8000, UA_MC)));
      // Soccer gaps #7: Premier League matches gain the full officials crew (the league's own public
      // feed); every other league keeps the referee-only card — a crew is never invented.
      if (v && v.info?.leagueId === 47 && !v.officials) { const crew = await plOfficials(v); if (crew) v = { ...v, officials: crew }; }
      send(res, 200, v); }
    catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
};

// ---------------------------------------------------------------- fan ratings, official highlight video, transfers, predict
const ratings = store('ratings', {});        // game -> { device: { playerId: 1..10 } }
const preds = store('predictions', {});      // "league|eventId" -> { kickoff, picks: { device: [home, away] } }
const results = store('results', {});       // "league|eventId" -> [home, away] (final scores)
const devOk = (d) => /^[A-Za-z0-9\-]{8,64}$/.test(d);

// Official channels only (league + club accounts). Anything else, or a video that blocks embedding, is not offered.
const OFFICIAL_CHANNELS = new Set(['@premierleague', '@laliga', '@seriea', '@bundesliga', '@ligue1mcdonalds', '@ligue1', '@uefa', '@mls', '@eredivisie',
  '@ligaportugal', '@spl', '@roshnsaudileague', '@ligabbvamx', '@efl', '@skybetchampionship', '@championsleague', '@uefachampionsleague',
  '@fifa', '@libertadores', '@caf_tv', '@theafchub', '@ekstraklasa', '@jleagueinternational', '@kleaguehighlights', '@spflofficial', '@rfefutbol',
  '@aleagues', '@indiansuperleague', '@ligaprofesional', '@legacalcioserieb', '@seriecofficial', '@ligaf_oficial', '@ligue2fr', '@ligue3betclic',
  '@conmebol', '@concacaf', '@uefaeuropaleague', '@saudiproleague']);
function officialChannel(o, teams = []) {
  const u = String(o?.author_url || '').toLowerCase(); const handle = decodeURIComponent(u.replace(/^https:\/\/www\.youtube\.com\//, ''));
  if (OFFICIAL_CHANNELS.has(handle)) return true;
  // A club's own channel ("@LeedsUnited", "@CAFCOfficial" style): the handle carries one of the two team names.
  const h = norm(handle.replace(/official/g, ''));
  if (h.length >= 4 && teams.some((t) => { const n = norm(t); return n.length >= 4 && (h === n || h.includes(n) || n.includes(h)); })) return true;
  return /\bofficial\b/i.test(o?.author_name || '') && /^@[a-z0-9_.\-]+$/.test(handle);
}
async function officialVideo(matchId) {
  const j = await fetchJSON(`${FM}/matchDetails?matchId=${matchId}`, 8000, UA_MC);
  const url = j?.content?.matchFacts?.highlights?.url || '';
  const m = /youtube\.com\/watch\?v=([A-Za-z0-9_\-]{6,20})/.exec(url); if (!m) return null;
  const r = await fetch(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent('https://www.youtube.com/watch?v=' + m[1])}`, { headers: { 'User-Agent': UA_MC } });
  if (!r.ok) return null;                      // 401 = embedding disabled, 404 = gone
  const o = await r.json();
  const g = j?.general || {};
  if (!officialChannel(o, [g.homeTeam?.name, g.awayTeam?.name].filter(Boolean))) return null;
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
// ---------------------------------------------------------------- player search + squads (lineup builder), league status (menu)
async function squadOf2(teamId) {
  return cached('sq:' + teamId, 6 * 3600000, async () => {
    const j = await fetchJSON(`${FM}/teams?id=${teamId}`, 9000, UA_MC);
    const groups = (j?.squad?.squad || []).filter((g) => g.title !== 'coach').map((g) => ({
      key: ({ keepers: 'keeper', defenders: 'defender', midfielders: 'midfielder', attackers: 'forward' })[g.title] || g.title,
      players: (g.members || []).map((m) => ({ id: String(m.id), name: m.name, number: m.shirtNumber != null ? String(m.shirtNumber) : null,
        flag: flagOf(m.ccode), country: m.cname || null, age: m.age ?? null,
        rating: typeof m.rating === 'number' ? m.rating : null, goals: m.goals ?? 0, assists: m.assists ?? 0,
        injured: !!(m.injury || m.injured), pos: m.positionIdsDesc || null, back: m.injury?.expectedReturn || null, susp: m.injury?.id === '-1' })),
    })).filter((g) => g.players.length);
    return { team: { id: String(teamId), name: j?.details?.name || null, color: (typeof j?.details?.teamColor === 'string' ? j.details.teamColor : null) || j?.details?.teamColors?.lightMode || null, league: j?.details?.primaryLeagueName || null }, groups };
  });
}
async function suggest(term) {
  return cached('sg:' + norm(term), 6 * 3600000, () => fetchJSON(`${FM}/search/suggest?term=${encodeURIComponent(term)}&hits=30&lang=en`, 8000, UA_MC));
}
const espnCache = new Map();
// Build 17: stale-while-revalidate (an expired copy answers at once, one refresh per key runs behind).
const espnFlight = new Map();
function espnRefresh(key, url) {
  let f = espnFlight.get(key);
  if (!f) {
    f = fetchJSON(url, 8000).then((v) => { espnCache.set(key, { at: Date.now(), v }); if (espnCache.size > 900) espnCache.delete(espnCache.keys().next().value); return v; })
      .finally(() => espnFlight.delete(key));
    espnFlight.set(key, f);
  }
  return f;
}
async function espnCached(key, ttl, url) {
  const c = espnCache.get(key); if (c && Date.now() - c.at < ttl) return c.v;
  if (c && Date.now() - c.at < 24 * 3600000) { espnRefresh(key, url).catch(() => {}); return c.v; }
  try { return await espnRefresh(key, url); } catch (e) { if (c) return c.v; throw e; }
}
const ESPN_KEY = /^(soccer|basketball|football|hockey|baseball|mma|racing|tennis|golf|cricket|rugby|rugby-league|australian-football|lacrosse|volleyball)\/[a-z0-9.\-]{2,40}$/;
async function leagueStatus(key) {
  const now = new Date(); const ym = (d) => `${d.getUTCFullYear()}${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
  const next = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 1));
  const fmId = /^soccer\/fm\.(\d+)$/.exec(key);
  const [a, b, today] = fmId ? await Promise.all([fmsb.scoreboard(+fmId[1], ym(now)).catch(() => null), fmsb.scoreboard(+fmId[1], ym(next)).catch(() => null), fmsb.scoreboard(+fmId[1], '').catch(() => null)]) : await Promise.all([
    espnCached(`m:${key}:${ym(now)}`, 3600000, `${SITE}/${key}/scoreboard?dates=${ym(now)}&limit=500`).catch(() => null),
    espnCached(`m:${key}:${ym(next)}`, 3600000, `${SITE}/${key}/scoreboard?dates=${ym(next)}&limit=500`).catch(() => null),
    espnCached(`t:${key}`, 60000, `${SITE}/${key}/scoreboard`).catch(() => null),
  ]);
  if (!a && !b && !today) return null;
  const evs = [...(a?.events || []), ...(b?.events || [])];
  const t0 = Date.now() - 12 * 3600000, t1 = Date.now() + 14 * 86400000;
  // Tournaments (tennis, golf, racing) span days: an event counts while it runs.
  const upcoming = evs.some((e) => { const st = Date.parse(e.date), en = Date.parse(e.endDate || e.date); return (st >= t0 && st <= t1) || (st <= Date.now() && en >= Date.now()); });
  const live = (today?.events || []).filter((e) => e.status?.type?.state === 'in' || (e.competitions || []).some((c) => c.status?.type?.state === 'in')).length;
  return { live, offseason: !upcoming && live === 0 };
}

// Build 17: league statuses precomputed (see GET /leagues/status).
const statusMemo = new Map(); const statusSeen = new Map(); const statusFlight = new Map();
function statusWarm(k) {
  let f = statusFlight.get(k);
  if (!f) {
    f = leagueStatus(k).then((v) => { if (v) statusMemo.set(k, { at: Date.now(), v }); return v; }).finally(() => statusFlight.delete(k));
    statusFlight.set(k, f);
  }
  return f;
}
setInterval(async () => {
  const now = Date.now();
  for (const [k, at] of statusSeen) {
    if (now - at > 24 * 3600000) { statusSeen.delete(k); statusMemo.delete(k); continue; }
    const c = statusMemo.get(k);
    if (!c || now - c.at > 40000) { try { await statusWarm(k); } catch {} await sleepMs(150); }
  }
}, 45000).unref();

const extraRoutes = {
  // Build 9: answers from the in-memory index at once; upstream suggestions are merged when they come back within
  // 120 ms (or are cached), otherwise `partial: true` tells the app to ask once more a moment later.
  'GET /players/search': async (req, res, url) => {
    const q = clean(url.searchParams.get('q'), 40).trim();
    if (q.length < 2) return send(res, 200, { players: [] });
    const out = pidx.search(q, 15).map(pidx.toApi);
    const seen = new Set(out.map((p) => p.id));
    let j = null, partial = false;
    const c = cache.get('sg:' + norm(q));
    if (c && Date.now() - c.at < c.ttl) j = c.v;
    else {
      const p = suggest(q).catch(() => null);
      j = await Promise.race([p, new Promise((r) => setTimeout(() => r(undefined), 120))]);
      if (j === undefined) { partial = true; j = null; }
    }
    const sug = (Array.isArray(j) ? j : []).flatMap((g) => g.suggestions || []).filter((x) => x.type === 'player' && !x.isCoach).slice(0, 15);
    for (const x of sug) {
      const id = String(x.id); if (seen.has(id)) continue; seen.add(id);
      const e = pidx.get(id); if (e) { out.push(pidx.toApi(e)); continue; }
      let m = null, pos = null;
      const sc = x.teamId ? cache.get('sq:' + x.teamId) : null;   // enrichment only from squads already in memory
      for (const g of sc?.v?.groups || []) { const f = g.players.find((pl) => pl.id === id); if (f) { m = f; pos = g.key; break; } }
      out.push({ id, name: x.name, teamId: x.teamId ? String(x.teamId) : null, team: x.teamName || null, pos, number: m?.number || null, flag: m?.flag || null });
    }
    send(res, 200, { players: out.slice(0, 20), partial });
  },
  'GET /players/index': async (req, res) => pidx.indexRoute(req, res),
  // Build 10: Arabic team names (free translation table of the football data source), keyed by the folded English
  // name (and short name) of every club in the player index, plus by source team id. Refreshed daily.
  'GET /names/ar': async (req, res) => {
    try {
      const v = await cached('names:ar', 24 * 3600000, async () => {
        const j = await fetchJSON('https://www.fotmob.com/api/translationmapping?locale=ar', 15000, UA_MC);
        const P = j?.Participants || {};
        const byName = {}, byId = {};
        for (const t of pidx.allTeams()) {
          const ar = P[t.i]; if (!ar || typeof ar !== 'string') continue;
          byId[t.i] = ar;
          for (const n of [t.n, t.s]) { const k = norm(n); if (k && !byName[k]) byName[k] = ar; }
        }
        return { v: Object.keys(byId).length, teams: byName, ids: byId };
      });
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'public, max-age=43200' });
      res.end(JSON.stringify(v));
    } catch (e) { send(res, 502, { error: e.message }); }
  },
  // Build 9: crest for a club the scoreboard publishes without one (rugby, cricket …): free team directory lookup,
  // cached 30 days (misses 1 day), answered as a redirect to the image so the app treats it like any logo URL.
  'GET /teams/badge.png': async (req, res, url) => {
    const name = clean(url.searchParams.get('name'), 60).trim(); const sport = clean(url.searchParams.get('sport'), 24);
    const SP = { rugby: 'Rugby', 'rugby-league': 'Rugby', cricket: 'Cricket', 'australian-football': 'Australian Football', lacrosse: 'Lacrosse', volleyball: 'Volleyball' }[sport];
    if (!name || !SP) { res.writeHead(404); return res.end(); }
    const key = 'tb:' + sport + ':' + norm(name);
    let hit = badgeCache.get(key);
    if (!hit || Date.now() - hit.at > (hit.url ? 30 * 864e5 : 864e5)) {
      if (!allow('tsdb', 1, 1500)) { res.writeHead(503, { 'Retry-After': '5' }); return res.end(); }
      let u = null;
      for (const q of [name, name.replace(/\b(rugby|rfc|club|fc)\b/gi, '').trim()]) {
        if (!q || u) continue;
        try {
          const j = await fetchJSON(`https://www.thesportsdb.com/api/v1/json/123/searchteams.php?t=${encodeURIComponent(q)}`, 6000);
          const ts = (j?.teams || []).filter((t) => t.strSport === SP && t.strBadge);
          const best = ts.sort((a, b) => sim(b.strTeam, name) - sim(a.strTeam, name))[0];
          if (best && sim(best.strTeam, name) >= 0.5) u = best.strBadge + '/small';
        } catch {}
      }
      hit = { at: Date.now(), url: u }; badgeCache.set(key, hit);
      if (badgeCache.size > 3000) badgeCache.delete(badgeCache.keys().next().value);
    }
    if (!hit.url) { res.writeHead(404, { 'Cache-Control': 'public, max-age=86400' }); return res.end(); }
    res.writeHead(302, { Location: hit.url, 'Cache-Control': 'public, max-age=2592000' }); res.end();
  },
  'GET /teams/search': async (req, res, url) => {
    const q = clean(url.searchParams.get('q'), 40).trim();
    if (q.length < 2) return send(res, 200, { teams: [] });
    const teams = pidx.searchTeams(q, 12).map((t) => ({ id: t.i, name: t.n, league: t.lg }));
    const seen = new Set(teams.map((t) => t.id));
    const c = cache.get('sg:' + norm(q));
    let j = c && Date.now() - c.at < c.ttl ? c.v : await Promise.race([suggest(q).catch(() => null), new Promise((r) => setTimeout(() => r(null), 120))]);
    for (const x of (Array.isArray(j) ? j : []).flatMap((g) => g.suggestions || []).filter((x) => x.type === 'team')) {
      if (!seen.has(String(x.id)) && teams.length < 12) { seen.add(String(x.id)); teams.push({ id: String(x.id), name: x.name, league: x.leagueName || null }); }
    }
    send(res, 200, { teams });
  },
  'GET /squad': async (req, res, url) => {
    let id = clean(url.searchParams.get('team'), 12); const name = clean(url.searchParams.get('name'), 60);
    try {
      if (!/^\d+$/.test(id) && name) {
        const j = await suggest(name);
        const t = (Array.isArray(j) ? j : []).flatMap((g) => g.suggestions || []).filter((x) => x.type === 'team').sort((p, q2) => sim(q2.name, name) - sim(p.name, name))[0];
        id = t ? String(t.id) : '';
      }
      if (!/^\d+$/.test(id)) return send(res, 404, { error: 'none' });
      send(res, 200, await squadOf2(id));
    } catch (e) { send(res, e.status || 502, { error: e.message }); }
  },
  'GET /leagues/status': async (req, res, url) => {
    // Build 17 (device: 1.5 s): every league's status is kept warm on the relay (refreshed every 45 s for the keys
    // phones asked for in the last day); the answer comes from memory. A key never seen before gets up to 400 ms,
    // the rest of it lands in the next ask.
    const keys = String(url.searchParams.get('keys') || '').split(',').filter((k) => ESPN_KEY.test(k)).slice(0, 60);
    const out = {}; const cold = [];
    for (const k of keys) { statusSeen.set(k, Date.now()); const c = statusMemo.get(k); if (c) out[k] = c.v; else cold.push(k); }
    if (cold.length) {
      await Promise.race([Promise.all(cold.map((k) => statusWarm(k).then((v) => { if (v) out[k] = v; }).catch(() => {}))), sleepMs(400)]);
    }
    send(res, 200, { leagues: out, ...(cold.some((k) => !(k in out)) ? { partial: true } : {}) });
  },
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
  'POST /predict': async (req, res) => {
    const b = await readBody(req); const dev = clean(b.device, 64), league = clean(b.league, 40), id = clean(b.eventId, 20);
    const h = parseInt(b.home, 10), a = parseInt(b.away, 10); const ko = Date.parse(b.kickoff || '');
    if (!devOk(dev) || !/^[a-z\-]+\/[a-z0-9.\-]+$/.test(league) || !/^\d+$/.test(id) || !(h >= 0 && h <= 20) || !(a >= 0 && a <= 20) || !Number.isFinite(ko)) return send(res, 400, { error: 'bad' });
    if (Date.now() > ko - 60000) return send(res, 409, { error: 'locked' });           // closes a minute before kick-off
    if (!allow('pred:' + dev, 120, 3600000)) return send(res, 429, { error: 'slow down' });
    const k = league + '|' + id; const all = preds.get(); const pr = (all[k] = all[k] || { kickoff: new Date(ko).toISOString(), picks: {}, at: {} });
    pr.picks[dev] = [h, a]; pr.at = pr.at || {}; pr.at[dev] = Date.now(); preds.save();
    send(res, 200, { ok: true });
  },
  'GET /predict': async (req, res, url) => {
    await resolveResults(Object.keys(preds.get()));   // was triggered by the removed /pl/board; solo predict reads the same results store
    const dev = clean(url.searchParams.get('device'), 64);
    const keys = clean(url.searchParams.get('games'), 2000).split(',').filter(Boolean).slice(0, 80);
    const out = {}; const res2 = results.get();
    for (const k0 of keys) { const k = k0.replace('#', '|'); const pr = preds.get()[k]; const p = pr?.picks?.[dev]; if (p) out[k0] = { pick: p, result: res2[k] || null, points: res2[k] ? pointsFor(p, res2[k]) : null }; }
    send(res, 200, { picks: out });
  },
};
Object.assign(routes, extraRoutes);
const badgeCache = new Map();
const pidx = require('./pindex').make({ fetchJSON, UA: UA_MC, FM, flagOf, cache, dataDir: DATA, log });
const fmsb = require('./fmsb').make({ fetchJSON, UA: UA_MC, fmDate, cached });

// ---------------------------------------------------------------- build 8: followed players + Match Day
const normName = (x) => String(x || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z ]/g, '').trim();
function samePlayer(a, b) {
  a = normName(a); b = normName(b); if (!a || !b) return false; if (a === b) return true;
  const la = a.split(' ').pop(), lb = b.split(' ').pop();
  return la === lb && la.length > 3 && (a[0] === b[0]);          // "M. Salah" ~ "Mohamed Salah"
}
const playerSent = new Map(); // tok|unit|kind|player -> at
async function playerAlerts(league, u, kind) {
  if (!apnsEnabled()) return;
  const c = u.c || {}; const comp = c.competitors || [];
  const devices = tokens.get().devices;
  const want = Object.entries(devices).filter(([, d]) => d.master !== false && (d.players || []).length);
  if (!want.length) return;
  const home = comp.find((x) => x.homeAway === 'home') || comp[0] || {}, away = comp.find((x) => x.homeAway === 'away') || comp[1] || {};
  const teamKeys = comp.map((x) => league + '#' + (x.id || x.team?.id));
  const line = `${nameOf(home)} ${home.score ?? ''}–${away.score ?? ''} ${nameOf(away)}`;
  let hits = []; // [{ name, text }]
  if (kind === 'goal' || kind === 'red') {
    const d = lastDetail(c, (x) => (kind === 'goal' ? x.scoringPlay : x.redCard));
    const who = d?.athletesInvolved?.[0]?.displayName; if (!who) return;
    const tm = comp.find((x) => String(x.id || x.team?.id) === String(d?.team?.id));
    hits = [{ name: who, kind: kind === 'goal' ? 'goal' : 'card', clock: d?.clock?.displayValue || '', image: b41Head(d?.athletesInvolved?.[0]), crest: tm ? b41Crest(tm) : null }];
  } else {
    // Full time: ratings from the match centre (one lookup per match, only when someone follows a player).
    const names = want.flatMap(([, d]) => d.players.map((p) => p.name));
    const date = String(u.e.date || '').slice(0, 10).replace(/-/g, '');
    const f = await findMatch(date, home.team?.displayName || nameOf(home), away.team?.displayName || nameOf(away)).catch(() => null);
    if (!f) return;
    const m = await cached('mcfull:' + f.matchId, 10 * 60000, () => fetchJSON(`${FM}/matchDetails?matchId=${f.matchId}`, 10000, UA_MC)).catch(() => null);
    if (!m) return;
    const t = trimMatch(m);
    for (const side of [t.home, t.away]) for (const p of [...(side?.starters || []), ...(side?.subs || [])]) {
      if (p.rating && names.some((n) => samePlayer(n, p.name))) hits.push({ name: p.name, kind: 'rating', rating: Number(p.rating).toFixed(1) });
    }
  }
  for (const [tok, d] of want) {
    if (inQuiet(d)) continue;
    if (spoilerHidden(d, teamKeys)) continue;   // notif-fix B1: the body carries the score line
    if (b41GameMuted(d, league, u.e.id)) continue;   // build 41
    const kinds = d.playerKinds || ['goal', 'card', 'rating'];
    for (const h of hits) {
      const p = d.players.find((x) => samePlayer(x.name, h.name)); if (!p || !kinds.includes(h.kind)) continue;
      if ((d.mutedPlayers || []).includes(p.id)) continue;   // build 22: that player's Scores switch is off
      const dk = `${tok}|${u.id}|${h.kind}|${p.name}|${h.clock || ''}`; if (playerSent.has(dk)) continue; playerSent.set(dk, Date.now());
      const ar = d.lang === 'ar';
      const title = h.kind === 'goal' ? I18N.t('goal', d.lang, { n: p.name }) : h.kind === 'card' ? I18N.t('card', d.lang, { n: p.name })
        : I18N.t('rated', d.lang, { n: p.name, r: h.rating });
      apnsPush(tok, { aps: { alert: { title, body: [line, h.clock].filter(Boolean).join(' · ') }, ...(() => { const snd = d.soundMode ? soundFor(d, 'player.' + h.kind, PLAYER_SOUND[h.kind]) : PLAYER_SOUND[h.kind]; return snd ? { sound: snd } : {}; })(),
        'thread-id': u.e.id, 'interruption-level': h.kind === 'rating' ? 'passive' : 'time-sensitive' }, kind: 'player.' + h.kind, league, eventId: u.e.id,
        ...((h.image || h.crest) ? { image: h.image || h.crest } : {}), ...(h.image && h.crest ? { image2: h.crest } : {}) },
        { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': h.kind === 'rating' ? '5' : '10' }, 'player ' + h.kind + ' ' + u.e.id);
    }
  }
  for (const [k, t] of playerSent) if (Date.now() - t > 6 * 3600e3) playerSent.delete(k);
}
// Same file name the app's LogoStore gives a crest URL (djb2, 64-bit wrap over unicode scalars).
function logoFile(url) {
  if (!url) return null;
  let h = 5381n; const M = (1n << 64n) - 1n;
  for (const ch of String(url)) h = ((h << 5n) + h + BigInt(ch.codePointAt(0))) & M;
  return h.toString() + '.png';
}
const mdSent = store('matchday', {}); // "device|league|event" -> at
function matchDayCheck(league, e) {
  if (!apnsEnabled()) return;
  const c = e.competitions?.[0]; if (!c) return;
  const ko = Date.parse(c.date || e.date); const mins = (ko - Date.now()) / 60000;
  if (!(mins > 45 && mins <= 65)) return;                     // ~1 hour before kick-off
  const comp = c.competitors || [];
  const teamKeys = comp.map((x) => league + '#' + (x.id || x.team?.id));
  const starts = tokens.get().startTokens || {};
  const sent = mdSent.get(); let changed = false;
  for (const d of Object.values(tokens.get().devices)) {
    if (!d.matchDay || !d.device || !starts[d.device]) continue;
    const mine = (d.teams || []).filter((t) => teamKeys.includes(t) && !(d.muted || []).includes(t));
    if (!mine.length) continue;
    const k = d.device + '|' + league + '|' + e.id; if (sent[k]) continue;
    // One activity per device already running for this game? The app registers it under the same event.
    if (Object.values(tokens.get().activities).some((a) => a.device === d.device && a.league === league && a.eventId === String(e.id))) { sent[k] = Date.now(); changed = true; continue; }
    sent[k] = Date.now(); changed = true;
    const away = comp.find((x) => x.homeAway === 'away') || comp[0] || {}, home = comp.find((x) => x.homeAway === 'home') || comp[1] || {};
    const REF = 978307200, nowS = Date.now() / 1000;
    const col = (x) => (x.team?.color && x.team.color !== '000000' ? x.team.color : x.team?.alternateColor) || '444444';
    const ar = d.lang === 'ar';
    const attributes = { gameId: String(c.id || e.id), eventId: String(e.id), leagueKey: league, leagueName: d.leagueNames?.[league] || '',
      awayAbbr: away.team?.abbreviation || '', homeAbbr: home.team?.abbreviation || '', awayColorHex: col(away), homeColorHex: col(home),
      awayLogoFile: logoFile(away.team?.logo), homeLogoFile: logoFile(home.team?.logo),
      awayFollowed: mine.includes(league + '#' + (away.id || away.team?.id)), homeFollowed: mine.includes(league + '#' + (home.id || home.team?.id)),
      kickoff: ko / 1000 - REF, subtitle: c.notes?.[0]?.headline || null,
      awayName: away.team?.displayName || null, homeName: home.team?.displayName || null };
    const content = { awayScore: '', homeScore: '', status: '', isLive: false, isFinal: false, lastPlay: null, lastPlayTeamIsHome: null, hidden: false, updatedAt: nowS - REF };
    const who = `${home.team?.shortDisplayName || ''} – ${away.team?.shortDisplayName || ''}`;
    apnsPush(starts[d.device].token, { aps: { timestamp: Math.floor(nowS), event: 'start', 'content-state': content, 'attributes-type': 'GameActivityAttributes', attributes,
      'stale-date': Math.floor(ko / 1000) + 4 * 3600, alert: { title: I18N.t('matchDay', d.lang), body: I18N.t('inHour', d.lang, { w: who }) } } },
      { 'apns-topic': APNS.topic + '.push-type.liveactivity', 'apns-push-type': 'liveactivity', 'apns-priority': '10' }, 'matchday ' + league.split('/')[1] + ' ' + e.id);
    log('matchday start', d.device.slice(0, 6), league, e.id);
  }
  if (changed) { for (const [k, t] of Object.entries(sent)) if (Date.now() - t > 3 * 864e5) delete sent[k]; mdSent.save(); }
}

// ---------------------------------------------------------------- build 10: "lineups are out" (opt-in, followed teams)
const luSent = store('lineupsent', {}); // "token|event" -> at
const luState = new Map();              // event -> { at, out }
async function lineupsCheck(league, e) {
  if (!apnsEnabled()) return;
  const c = e.competitions?.[0]; if (!c) return;
  const ko = Date.parse(c.date || e.date); const mins = (ko - Date.now()) / 60000;
  if (!(mins > 0 && mins <= 75)) return;                       // line-ups are usually published ~60 min before
  const comp = c.competitors || [];
  const teamKeys = comp.map((x) => league + '#' + (x.id || x.team?.id));
  const sent = luSent.get();
  const want = Object.entries(tokens.get().devices).filter(([tok, d]) => d.lineups && d.master !== false && (d.teams || []).some((t) => teamKeys.includes(t) && !(d.muted || []).includes(t)) && !sent[tok + '|' + e.id]);
  if (!want.length) return;
  const st = luState.get(e.id) || { at: 0, out: false };
  if (!st.out && Date.now() - st.at < 4 * 60000) return;         // check FotMob at most every 4 min per game
  st.at = Date.now(); luState.set(e.id, st);
  if (!st.out) {
    const home = comp.find((x) => x.homeAway === 'home') || comp[0] || {}, away = comp.find((x) => x.homeAway === 'away') || comp[1] || {};
    const day = new Date(ko).toISOString().slice(0, 10).replace(/-/g, '');
    const m = await findMatch(day, home.team?.displayName || '', away.team?.displayName || '', c.date || e.date).catch(() => null);
    if (!m) return;
    const j = await fetchJSON(`${FM}/matchDetails?matchId=${m.matchId}`, 8000, UA_MC).catch(() => null);
    const lu = j?.content?.lineup || {};
    const n = (t) => (t?.starters || []).length;
    st.out = lu.lineupType !== 'predicted' && n(lu.homeTeam) >= 11 && n(lu.awayTeam) >= 11;
    if (!st.out) return;
  }
  const home = comp.find((x) => x.homeAway === 'home') || comp[0] || {}, away = comp.find((x) => x.homeAway === 'away') || comp[1] || {};
  const who = `${home.team?.shortDisplayName || ''} – ${away.team?.shortDisplayName || ''}`;
  for (const [tok, d] of want) {
    if (inQuiet(d)) continue;
    if (spoilerHidden(d, teamKeys)) continue;   // notif-fix B1: no pushes at all for a game this device hides
    if (b41GameMuted(d, league, e.id)) continue;   // build 41
    sent[tok + '|' + e.id] = Date.now();
    const ar = d.lang === 'ar';
    const mineT = comp.find((x) => (d.teams || []).includes(league + '#' + (x.id || x.team?.id)) && !(d.muted || []).includes(league + '#' + (x.id || x.team?.id)));
    const luImg = b41Crest(mineT || home);
    apnsPush(tok, { aps: { alert: { title: I18N.t('lineups', d.lang), body: I18N.t('koIn', d.lang, { w: who, m: Math.round(mins) }) }, sound: 'default', 'thread-id': String(e.id) },
      kind: 'lineups', league, eventId: String(e.id), ...(luImg ? { image: luImg } : {}) }, { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': '10', 'apns-collapse-id': ('lu' + e.id).slice(0, 60) }, 'lineups ' + e.id);
  }
  for (const [k, t] of Object.entries(sent)) if (Date.now() - t > 3 * 864e5) delete sent[k];
  luSent.save(); log('lineups out', league, e.id, want.length);
}

// ---------------------------------------------------------------- build 10: people & place pages, crash log
// Build 12: photo mirror (two sizes, long cache); people/place payloads get their photos mirrored as they go out.
const b12 = require('./b12').make({ dataDir: DATA, log, UA: 'i20Sport/1.0 (https://i20i.com; m0290477@gmail.com) relay' });
Object.assign(routes, b12.routes);
const b10 = require('./b10').make({ fetchJSON, UA: UA_MC, FM, cached, send: (res, code, obj, hdr) => { if (code === 200) b12.scan(obj); return send(res, code, obj, hdr); }, readBody: (req, limit) => new Promise((ok, no) => { let n = 0, b = ''; req.on('data', (c) => { n += c.length; if (n > limit) { no(new Error('big')); req.destroy(); } else b += c; }); req.on('end', () => ok(b)); req.on('error', no); }),
  clean, allow, store, log, dataDir: DATA, fmLeague, FM_LEAGUE, findTeamId, flagOf });
b10.setCacheDel((k) => cache.delete(k));
Object.assign(routes, b10.routes);
// Build 29 (item 9): a club page for any free-data team id (career / transfer / table clubs outside the scanned leagues).
Object.assign(routes, require('./b29ids').make({ fetchJSON, UA: UA_MC, FM, cached, send, clean }).routes);

// Build 15: compact scoreboard / summary for the phone (pruned, resized crests, gzip + ETag) and live diffs.
const b15 = require('./b15').make({ SITE, UA, log, dataDir: DATA });
Object.assign(routes, b15.routes);
const b15hub = require('./b15hub').make({ UA, log });
Object.assign(routes, b15hub.routes);
const b15d = require('./b15derive').make({ UA, log, PORT, dataDir: DATA });
Object.assign(routes, b15d.routes);
// Build 17: face boxes for the most popular players worked out ahead (never on a phone's wait).
setTimeout(() => { try { b15d.prewarmFaces(pidx.topIds(4000).map((id) => `https://images.fotmob.com/image_resources/playerimages/${id}.png`)); } catch (e) { log('face prewarm', e.message); } }, 90000);
setInterval(() => { try { b15d.prewarmFaces(pidx.topIds(4000).map((id) => `https://images.fotmob.com/image_resources/playerimages/${id}.png`)); } catch {} }, 24 * 3600000).unref();
// Build 16: on-device speed telemetry (POST /perf, GET /perf/summary on the loopback).
const b16perf = require('./b16perf').make({ dataDir: DATA, log, allow });
Object.assign(routes, b16perf.routes);
// Build 18: new signings (soccer transfer feed + US league transactions, polled every 15 min, pushed on change).
const b18sign = require('./b18sign').make({ fetchJSON, UA_MC, FM, fmDate, findTeamId, sim, broadcast, log, dataDir: DATA, UA, fmLeague, tableRows, cached });
Object.assign(routes, b18sign.routes);
// Build 22: news + video push alerts for what each device follows (b22push.js); every new b19media item passes by.
const b22push = require('./b22push').make({ apnsPush, apnsEnabled, APNS, tokens, inQuiet, aliases: require('./teamalias'), send, readBody, log, dataDir: DATA });
Object.assign(routes, b22push.routes);
// Build 25: small news thumbnails from our server (/x/thumb), made ahead for every headline we publish.
let b19media = null;
const b25thumb = require('./b25thumb').make({ dataDir: DATA, log, isKnown: (u) => !!(b19media && b19media.thumbKnown(u)) });
Object.assign(routes, b25thumb.routes);
const b25racing = require('./b25racing').make({ fetchJSON, send, log, UA: UA_MC });
Object.assign(routes, b25racing.routes);
const b25pll = require('./b25pll').make({ send, log });
Object.assign(routes, b25pll.routes);
b19media = require('./b19media').make({ log, broadcast: (m, f) => { broadcast(m, f); try { b22push.onMedia(m); } catch (e) { log('b22push', e.message); } }, dataDir: DATA, onThumb: (u) => b25thumb.prewarm(u) });   // build 19: official highlight videos + headlines (fast poll + WebSub + /events push since 2026-11-30)
Object.assign(routes, b19media.routes);
// Build 24: live-row extras (down & distance, timeouts, bonus, count/bases, red cards, power play, last play).
const b24live = require('./b24live').make({ log });
Object.assign(routes, b24live.routes);
// Build 24: subscribed calendar feed per team (webcal), auto-updates on reschedule.
const b24cal = require('./b24cal').make({ log });
// Build 26: seasonal / occasion theme for the app (date + language + region), ?theme= preview for QA.
const b26theme = require('./b26theme').make({ log });
Object.assign(routes, b26theme.routes);
// Build 34: football awards by year and by player (Wikipedia winners tables + Wikidata ids / names / photos), rebuilt daily.
const b34awards = require('./b34awards').make({ log, dataDir: DATA, UA: 'i20Sport/1.0 (https://i20i.com; m0290477@gmail.com) relay', UA_WEB: UA_MC });
Object.assign(routes, b34awards.routes);

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://localhost');
  let p = url.pathname.replace(/^\/i20/, '') || '/';
  p = p.replace(/\/+$/, '') || '/';
  const h = routes[`${req.method} ${p}`];
  const ip = req.headers['x-real-ip'] || req.socket.remoteAddress;
  // Photos come in bursts (a legends grid): their own, larger budget.
  if (p === '/img' || p === '/x/u' || p === '/x/thumb' ? !allow('img:' + ip, 900, 10000) : !allow('ip:' + ip, 120, 10000)) return send(res, 429, { error: 'rate limited' });
  if (!h && (req.method === 'GET' || req.method === 'HEAD') && p.startsWith('/x/cal/')) { if (await b24cal.handle(p, url, req, res)) return; }
  if (!h && req.method === 'GET' && p.startsWith('/x/')) { if (await b15.handle(p, url, req, res)) return; }
  if (!h && req.method === 'GET' && p.startsWith('/sb/')) { if (await fmsb.handle(p, url, send, res)) return; }
  if (!h) return send(res, 404, { error: 'not found' });
  try { await h(req, res, url); } catch (e) { log('route', p, e.message); if (!res.headersSent) send(res, 500, { error: 'internal' }); }
});

if (require.main === module) {
  server.listen(PORT, HOST, () => log(`i20 relay on ${HOST}:${PORT} · apns ${apnsEnabled() ? 'ON' : 'off'} · leagues ${DEFAULT_LEAGUES.length}`));
  loop();
  b19media.start();
}
module.exports = { logoFile, samePlayer, matchDayCheck, playerAlerts, subFor, cleanSub, endGameSubs, subsStore, onMatchEvent, tokens, unitEvents, snapOf, ALL_KINDS, DEFAULT_KINDS, inQuiet, spoilerHidden, alertText, server, trimMatch, findMatch, teamSim, teamTokens, soundFor, EVENT_SOUND, sim, sig, matchEvents, leagueCentre, teamCentre, fmDate };
