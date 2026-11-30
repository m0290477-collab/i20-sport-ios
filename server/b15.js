'use strict';
// Build 15 (owner: "we have a server, nothing should stall"): the phone's two heaviest downloads, served compact.
//  /x/site/<sport>/<league>/scoreboard?dates=&limit=&groups=   and   /x/site/<sport>/<league>/summary?event=
// Same JSON shape as the public feed (the app's parsers stay exactly as they are), pruned to the field names the
// app reads (Shared/ESPNClient.swift), crest URLs rewritten to 160 px images, gzip + ETag (304 when unchanged).
// Today's boards come straight from the live poller's memory (no upstream request). If anything fails the phone
// goes to the original source itself.
const zlib = require('zlib');
const crypto = require('crypto');
const KEEP = new Set(["CLINCH", "D", "HD", "OTL", "P", "PTS", "R", "T", "abbreviation", "age", "alt", "altGameNote", "alternateColor", "athlete", "athletes", "athletesInvolved", "awayScore", "balls", "boxscore", "broadcast", "broadcasts", "children", "citizenship", "clock", "color", "commentary", "competitions", "competitors", "curatedRank", "current", "date", "description", "detail", "details", "displayClock", "displayName", "displayValue", "downDistanceText", "drives", "duration", "endDate", "entries", "events", "flag", "formation", "formationPlace", "fullName", "gameResult", "geoBroadcasts", "groupings", "groups", "header", "headline", "headshot", "homeAway", "homeScore", "homeWinPercentage", "href", "id", "items", "jersey", "keyEvents", "label", "labels", "lastFiveGames", "lastPlay", "leaders", "leagues", "linescores", "links", "location", "logo", "logos", "media", "mobile", "name", "names", "note", "notes", "number", "onFirst", "onSecond", "onThird", "order", "outs", "ownGoal", "participants", "penaltyKick", "period", "play", "players", "plays", "position", "possession", "previous", "priority", "rank", "record", "records", "redCard", "roster", "rosters", "score", "scoringPlay", "scoringPlays", "season", "seasonseries", "seed", "sequence", "shortDetail", "shortDisplayName", "shortDownDistanceText", "shortName", "shortText", "situation", "source", "sports", "standingSummary", "standings", "startDate", "starter", "state", "statistics", "stats", "status", "statusType", "strikes", "subbedIn", "subbedInFor", "subbedOut", "substitution", "summary", "team", "teams", "text", "thumbnail", "tiebreak", "time", "type", "value", "venue", "videos", "web", "winner", "winprobability", "yellowCard"]);

// Scoreboard answers only need what the scoreboard mapping reads (lines 145-306 of ESPNClient.swift).
const KEEP_SB = new Set(["abbreviation", "altGameNote", "alternateColor", "athlete", "athletes", "athletesInvolved", "balls", "broadcast", "broadcasts", "clock", "color", "competitions", "competitors", "curatedRank", "current", "date", "description", "detail", "details", "displayClock", "displayName", "displayValue", "downDistanceText", "endDate", "events", "flag", "fullName", "geoBroadcasts", "groupings", "headline", "headshot", "homeAway", "href", "id", "lastPlay", "leagues", "linescores", "location", "logo", "logos", "media", "name", "names", "notes", "onFirst", "onSecond", "onThird", "order", "outs", "ownGoal", "penaltyKick", "period", "possession", "record", "records", "roster", "score", "scoringPlay", "season", "seed", "shortDetail", "shortDisplayName", "shortDownDistanceText", "shortName", "situation", "startDate", "state", "status", "strikes", "summary", "team", "text", "tiebreak", "type", "value", "venue", "winner"]);

function make({ SITE, UA, log }) {
  const mem = new Map();        // key -> { at, ttl, etag, gz, body, raw, out, live }
  const inflight = new Map();
  const logos = new Map();      // '/i/teamlogos/.../500/x.png' -> resized url (dark variant when it exists) | null pending
  const stats = { req: 0, n304: 0, built: 0, seeded: 0, rawBytes: 0, outBytes: 0, gzBytes: 0, upstreamMs: 0, buildMs: 0, errors: 0 };

  function checkLogo(path) {
    if (logos.has(path)) return;
    logos.set(path, null);
    const dark = path.replace('/500/', '/500-dark/');
    fetch('https://a.espncdn.com' + dark, { method: 'HEAD' }).then((r) => {
      logos.set(path, 'https://a.espncdn.com/combiner/i?img=' + (r.ok ? dark : path) + '&w=160&h=160');
    }).catch(() => logos.delete(path));
    if (logos.size > 20000) logos.delete(logos.keys().next().value);
  }
  const LOGO = /^https?:\/\/a\.espncdn\.com(\/i\/teamlogos\/[a-z0-9\-\/]+\/500\/[A-Za-z0-9_\-]+\.png)$/;
  function logoOf(s) {
    const m = LOGO.exec(s); if (!m) return s;
    const v = logos.get(m[1]); if (v) return v;
    checkLogo(m[1]); return s;          // first sight: original URL (the app sizes it); resized from the next build on
  }
  function prune(v, keep = KEEP) {
    if (Array.isArray(v)) return v.map((x) => prune(x, keep));
    if (v && typeof v === 'object') {
      const o = {};
      for (const k of Object.keys(v)) if (keep.has(k)) o[k] = prune(v[k], keep);
      return o;
    }
    if (typeof v === 'string' && v.length > 30 && v.charCodeAt(0) === 104) return logoOf(v);
    return v;
  }
  const isLive = (j) => (j.events || []).some((e) => (e.status?.type?.state || e.competitions?.[0]?.status?.type?.state) === 'in')
    || j.header?.competitions?.[0]?.status?.type?.state === 'in';
  function ttlFor(kind, q, j) {
    const live = isLive(j);
    if (kind === 'summary') {
      const st = j.header?.competitions?.[0]?.status?.type?.state;
      return live ? 2000 : st === 'post' ? 600000 : 60000;
    }
    if (live) return 1500;
    return (q.get('dates') || '').length === 6 ? 600000 : 15000;
  }
  function pack(j, rawBytes, keep) {
    const t0 = Date.now();
    const body = Buffer.from(JSON.stringify(prune(j, keep)));
    const gz = zlib.gzipSync(body, { level: 6 });
    const etag = '"' + crypto.createHash('sha1').update(body).digest('hex').slice(0, 20) + '"';
    stats.buildMs += Date.now() - t0; stats.rawBytes += rawBytes; stats.outBytes += body.length; stats.gzBytes += gz.length;
    return { body, gz, etag, raw: rawBytes, out: body.length };
  }
  const keyOf = (path, q) => path + '?' + ['dates', 'event', 'groups', 'limit'].filter((k) => q.get(k)).map((k) => k + '=' + q.get(k)).join('&');

  // The live poller hands over every today board it reads (same request the phone makes: dates=<day>&limit=300).
  function seed(league, day, grp, j) {
    if (grp && grp !== '&groups=50') return;
    const q = new URLSearchParams('dates=' + day + '&limit=300' + (grp || ''));
    const k = keyOf('/' + league + '/scoreboard', q);
    const old = mem.get(k);
    const p = pack(j, old?.raw || 0, KEEP_SB);
    mem.set(k, { ...p, at: Date.now(), ttl: isLive(j) ? 2500 : 20000 });
    stats.seeded++;
  }

  async function build(kind, league, q) {
    const qs = kind === 'summary' ? 'event=' + q.get('event') : ['dates', 'limit', 'groups'].filter((k) => q.get(k)).map((k) => k + '=' + q.get(k)).join('&');
    const t0 = Date.now();
    const ac = new AbortController(); const to = setTimeout(() => ac.abort(), 9000);
    let r;
    try { r = await fetch(SITE + '/' + league + '/' + kind + '?' + qs, { headers: { 'User-Agent': UA, Accept: 'application/json' }, signal: ac.signal }); }
    finally { clearTimeout(to); }
    if (!r.ok) { const e = new Error('HTTP ' + r.status); e.status = r.status; throw e; }
    const text = await r.text();
    stats.upstreamMs += Date.now() - t0;
    const j = JSON.parse(text);
    const p = pack(j, Buffer.byteLength(text), kind === 'scoreboard' ? KEEP_SB : KEEP);
    stats.built++;
    return { ...p, at: Date.now(), ttl: ttlFor(kind, q, j) };
  }

  const PATH = /^\/x\/site\/([a-z\-]+\/[a-z0-9.\-]+)\/(scoreboard|summary)$/;
  async function handle(p, url, req, res) {
    const m = PATH.exec(p); if (!m) return false;
    const league = m[1], kind = m[2], q = url.searchParams;
    if (kind === 'summary' && !/^\d{1,12}$/.test(q.get('event') || '')) { res.writeHead(400); res.end(); return true; }
    if (kind === 'scoreboard' && !/^\d{6,8}(-\d{8})?$/.test(q.get('dates') || '')) { res.writeHead(400); res.end(); return true; }
    stats.req++;
    const k = keyOf('/' + league + '/' + kind, q);
    let e = mem.get(k);
    if (!e || Date.now() - e.at > e.ttl) {
      try {
        let f = inflight.get(k);
        if (!f) { f = build(kind, league, q).finally(() => inflight.delete(k)); inflight.set(k, f); }
        e = await f; mem.set(k, e);
        if (mem.size > 3000) mem.delete(mem.keys().next().value);
      } catch (err) {
        stats.errors++;
        if (!e) { res.writeHead(err.status && err.status < 500 ? err.status : 502, { 'X-Up': '1', 'Cache-Control': 'no-store' }); res.end(); return true; }
      }
    }
    if (req.headers['if-none-match'] === e.etag) { stats.n304++; res.writeHead(304, { ETag: e.etag, 'Cache-Control': 'no-store' }); res.end(); return true; }
    const gz = /\bgzip\b/.test(req.headers['accept-encoding'] || '');
    const body = gz ? e.gz : e.body;
    res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ETag: e.etag, ...(gz ? { 'Content-Encoding': 'gzip' } : {}),
      'Content-Length': body.length, 'X-I20-Raw': String(e.raw), 'X-I20-Out': String(e.out), 'X-I20-Gz': String(e.gz.length) });
    res.end(body);
    return true;
  }

  // Small live diffs for the existing event stream: score / clock / status per changed game.
  function diffOf(e) {
    const c = (e.competitions || [])[0]; if (!c) return null;
    const st = c.status || e.status || {};
    const s = {}; for (const x of c.competitors || []) s[String(x.id || x.team?.id || '')] = String(x.score?.displayValue ?? x.score ?? '');
    return { e: String(e.id), c: String(c.id || e.id), st: st.type?.state || null, sd: st.type?.shortDetail || null, d: st.type?.detail || null,
      p: st.period ?? null, k: typeof st.clock === 'number' ? st.clock : null, dc: st.displayClock || null, s };
  }

  const routes = { 'GET /x/stats': (req, res) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ ...stats, entries: mem.size, logos: logos.size })); } };
  return { handle, seed, diffOf, routes, prune, stats };
}
module.exports = { make };
