'use strict';
// Build 15 (owner: "we have a server, nothing should stall"): the phone's two heaviest downloads, served compact.
//  /x/site/<sport>/<league>/scoreboard?dates=&limit=&groups=   and   /x/site/<sport>/<league>/summary?event=
// Same JSON shape as the public feed (the app's parsers stay exactly as they are), pruned to the field names the
// app reads (Shared/ESPNClient.swift), crest URLs rewritten to 160 px images, gzip + ETag (304 when unchanged).
// Today's boards come straight from the live poller's memory (no upstream request). If anything fails the phone
// goes to the original source itself.
const zlib = require('zlib');
const crypto = require('crypto');
const KEEP = new Set(["active", "ejected", "didNotPlay", "CLINCH", "D", "HD", "OTL", "P", "PTS", "R", "T", "abbreviation", "age", "alt", "altGameNote", "alternateColor", "athlete", "athletes", "athletesInvolved", "awayScore", "balls", "boxscore", "broadcast", "broadcasts", "children", "citizenship", "clock", "color", "commentary", "competitions", "competitors", "curatedRank", "current", "date", "description", "detail", "details", "displayClock", "displayName", "displayValue", "downDistanceText", "drives", "duration", "endDate", "entries", "events", "flag", "formation", "formationPlace", "fullName", "gameResult", "geoBroadcasts", "groupings", "groups", "header", "headline", "headshot", "homeAway", "homeScore", "homeWinPercentage", "href", "id", "items", "jersey", "keyEvents", "label", "labels", "lastFiveGames", "lastPlay", "leaders", "leagues", "linescores", "links", "location", "logo", "logos", "media", "mobile", "name", "names", "note", "notes", "number", "onFirst", "onSecond", "onThird", "order", "outs", "ownGoal", "participants", "penaltyKick", "period", "play", "players", "plays", "position", "possession", "previous", "priority", "rank", "record", "records", "redCard", "roster", "rosters", "score", "scoringPlay", "scoringPlays", "season", "seasonseries", "seed", "sequence", "shortDetail", "shortDisplayName", "shortDownDistanceText", "shortName", "shortText", "situation", "source", "sports", "standingSummary", "standings", "startDate", "starter", "state", "statistics", "stats", "status", "statusType", "strikes", "subbedIn", "subbedInFor", "subbedOut", "substitution", "summary", "team", "teams", "text", "thumbnail", "tiebreak", "time", "type", "value", "venue", "videos", "web", "winner", "winprobability", "yellowCard", "commentaries", "matchcards", "featuredAthletes", "wickets", "runs", "overs", "isBatting", "fours", "sixes", "target", "playerDetails", "playerName", "dismissal", "ballsFaced", "conceded", "maidens", "economyRate", "partnershipRuns", "partnershipOvers", "partnershipWicketName", "player1Name", "player2Name", "player1Runs", "player2Runs", "inningsNumber", "typeID", "extras", "preText", "fallOfWickets", "headToHeadGames", "format", "regulation", "categories", "batting", "bowling", "controlPercentage", "remainingBalls", "requiredRunRate", "runRate", "ballLimit", "boundary", "over", "ball", "featuredAthletes", "sequenceNumber", "goals", "behinds", "cumulativeGoalsDisplayValue", "cumulativeBehindsDisplayValue", "cumulativeDisplayValue", "lastTen", "timeline", "homeTeamValue", "awayTeamValue", "descriptions", "totals"]);

// nba-gaps (2026-12-01): basketball gap round — fields the app now consumes from summaries: timeouts
// (header competitors + situation), DNP reason + team totals (box score), gameInfo (officials /
// attendance / venue images), injuries, play coordinates + shooting flags + wallclock (shot chart),
// the post-game article (recap) and pickcenter (odds). Keys are name-based and recursive, so "x"/"y"
// also keep shot coordinates and "location"/"side"/"returnDate" keep injury details.
for (const k of ["timeoutsRemaining", "homeTimeouts", "awayTimeouts", "reason", "totals", "gameInfo",
  "officials", "attendance", "injuries", "coordinate", "x", "y", "shootingPlay", "scoreValue",
  "pointsAttempted", "wallclock", "article", "pickcenter", "provider", "spread", "overUnder",
  "moneyLine", "homeTeamOdds", "awayTeamOdds", "favorite", "underdog", "images", "location",
  "side", "returnDate", "teamId"]) KEEP.add(k);

// nfl-gaps (2026-12-01): football gap round — play situation (start/end, down & distance, yards to
// endzone), per-play yards, structured penalties and turnover flags, drives (yard line, result, time
// elapsed), the win-probability tie share and its play linkage, full broadcast entries, venue grass.
for (const k of ["tiePercentage", "playId", "start", "end", "down", "distance", "yardsToEndzone",
  "possessionText", "statYardage", "penalty", "isPenalty", "isTurnover", "yardLine", "yards", "result",
  "displayResult", "shortDisplayResult", "timeElapsed", "isScore", "offensivePlays", "grass",
  "station", "market", "lang", "isNational"]) KEEP.add(k);

// Scoreboard answers only need what the scoreboard mapping reads (lines 145-306 of ESPNClient.swift).
const KEEP_SB = new Set(["abbreviation", "altGameNote", "alternateColor", "athlete", "athletes", "athletesInvolved", "balls", "broadcast", "broadcasts", "clock", "color", "competitions", "competitors", "curatedRank", "current", "date", "description", "detail", "details", "displayClock", "displayName", "displayValue", "downDistanceText", "endDate", "events", "flag", "fullName", "geoBroadcasts", "groupings", "headline", "headshot", "homeAway", "href", "id", "lastPlay", "leagues", "linescores", "location", "logo", "logos", "media", "name", "names", "notes", "onFirst", "onSecond", "onThird", "order", "outs", "ownGoal", "penaltyKick", "period", "possession", "record", "records", "roster", "score", "scoringPlay", "season", "seed", "shortDetail", "shortDisplayName", "shortDownDistanceText", "shortName", "situation", "startDate", "state", "status", "strikes", "summary", "team", "text", "tiebreak", "type", "value", "venue", "winner", "timeoutsRemaining", "homeTimeouts", "awayTimeouts", "wickets", "runs", "overs", "isBatting", "fours", "sixes", "target"]);

// rest-gaps (2026-12-01): remaining-sports gap round — hockey coordinates / strength / penalty /
// on-ice / shot info, baseball pitch + at-bat + R/H/E fields, tennis round + court, golf score
// types, MMA accolades, probable pitchers and batting order.
for (const k of ["accolades", "alternativeText", "atBatId", "atBatPitchNumber", "athleteid", "batOrder", "court", "errors",
  "fantasyStatus", "hitCoordinate", "hits", "onIce", "penaltyMinutes", "penaltyType", "pitchCoordinate", "pitchType",
  "pitchVelocity", "probables", "resultCount", "round", "scoreType", "shotInfo", "strength", "summaryType", "trajectory",
  "whereabouts"]) KEEP.add(k);
for (const k of ["accolades", "court", "errors", "hits", "probables", "round"]) KEEP_SB.add(k);

// Build 15 (owner: "the app talks only to the server"): every other upstream the app reads goes through
// /x/u?url=… — fetched once here, cached (JSON in memory, pictures on disk), gzip + ETag. Hosts are whitelisted.
const HOSTS = new Set(['a.espncdn.com', 'site.api.espn.com', 'site.web.api.espn.com', 'sports.core.api.espn.com', 'images.fotmob.com',
  'apigw.fotmob.com', 'thumb.wikimedia.org', 'upload.wikimedia.org', 'commons.wikimedia.org', 'en.wikipedia.org', 'ar.wikipedia.org',
  'www.wikidata.org', 'statsapi.mlb.com', 'api-web.nhle.com', 'api.nhle.com', 'api.open-meteo.com', 'geocoding-api.open-meteo.com']);
const fs = require('fs');
const path = require('path');

function make({ SITE, UA, log, dataDir = '/data' }) {
  const mem = new Map();        // key -> { at, ttl, etag, gz, body, raw, out, live }
  // Memory stays bounded by bytes (container limit 384 MB): oldest answers go first past 96 MB.
  let memBytes = 0;
  const MAX_BYTES = 96 * 1024 * 1024;
  function put(k, e) {
    const old = mem.get(k); if (old) { memBytes -= old.body.length + old.gz.length; mem.delete(k); }
    mem.set(k, e); memBytes += e.body.length + e.gz.length;
    while (memBytes > MAX_BYTES && mem.size > 1) {
      const [k0, e0] = mem.entries().next().value; mem.delete(k0); memBytes -= e0.body.length + e0.gz.length;
    }
  }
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
      return live ? 4000 : st === 'post' ? 600000 : 60000;
    }
    if (kind === 'standings') return 300000;
    if (kind.startsWith('teams')) return 900000;
    if (live) return 1500;
    return (q.get('dates') || '').length === 6 ? 600000 : 15000;
  }
  // Day lists leave here already in kick-off order (the phone only checks).
  const byDate = (j) => (Array.isArray(j?.events) && j.events.length > 1 ? { ...j, events: [...j.events].sort((a, b) => (Date.parse(a.date) || 0) - (Date.parse(b.date) || 0)) } : j);
  // Build 25 (owner IMG_9050): who is on the court now in a live basketball game, worked out once here. ESPN's
  // per-athlete `active` flag first, then the starters walked through the substitution plays; a team is only
  // included when it comes to exactly 5 (otherwise the phone draws no dots).
  function onCourt(j) {
    const comp = j.header?.competitions?.[0];
    if (comp?.status?.type?.state !== 'in' || !/basketball/i.test(String(j.header?.league?.slug || '') + String(comp?.competitors?.[0]?.team?.uid || '') + (Array.isArray(j.boxscore?.players) && j.boxscore.players[0]?.statistics?.[0]?.keys?.includes('fieldGoalsMade-fieldGoalsAttempted') ? 'basketball' : ''))) return null;
    const out = {};
    for (const t of j.boxscore?.players || []) {
      const tid = String(t.team?.id || ''); const ath = t.statistics?.[0]?.athletes || [];
      const ids = new Set(ath.map((a) => String(a.athlete?.id || '')));
      const act = ath.filter((a) => a.active === true).map((a) => String(a.athlete?.id));
      if (act.length === 5) { out[tid] = act; continue; }
      const on = new Set(ath.filter((a) => a.starter === true).map((a) => String(a.athlete?.id)));
      if (on.size !== 5) continue;
      let bad = false;
      for (const p of j.plays || []) {
        if (String(p.team?.id || '') !== tid || String(p.type?.text || '').toLowerCase() !== 'substitution') continue;
        const pa = (p.participants || []).map((x) => String(x.athlete?.id || ''));
        if (pa.length !== 2) { bad = true; break; }
        on.add(pa[0]); on.delete(pa[1]);
      }
      if (!bad && on.size === 5 && [...on].every((x) => ids.has(x))) out[tid] = [...on];
    }
    return Object.keys(out).length ? out : null;
  }
  function pack(j, rawBytes, keep) {
    const t0 = Date.now();
    if (keep === KEEP_SB) j = byDate(j);
    const pr = prune(j, keep);
    if (keep === KEEP) { const oc = onCourt(j); if (oc) pr.i24 = { onCourt: oc }; }
    const body = Buffer.from(JSON.stringify(pr));
    const gz = zlib.gzipSync(body, { level: 6 });
    const etag = '"' + crypto.createHash('sha1').update(body).digest('hex').slice(0, 20) + '"';
    stats.buildMs += Date.now() - t0; stats.rawBytes += rawBytes; stats.outBytes += body.length; stats.gzBytes += gz.length;
    return { body, gz, etag, raw: rawBytes, out: body.length };
  }
  const keyOf = (path, q) => path + '?' + ['dates', 'event', 'fixture', 'groups', 'limit'].filter((k) => q.get(k)).map((k) => k + '=' + q.get(k)).join('&');

  // The live poller hands over every today board it reads (same request the phone makes: dates=<day>&limit=300).
  function seed(league, day, grp, j) {
    if (grp && grp !== '&groups=50') return;
    const q = new URLSearchParams('dates=' + day + '&limit=300' + (grp || ''));
    const k = keyOf('/' + league + '/scoreboard', q);
    const old = mem.get(k);
    const p = pack(j, old?.raw || 0, KEEP_SB);
    put(k, { ...p, at: Date.now(), ttl: isLive(j) ? 2500 : 20000 });
    stats.seeded++;
  }

  async function build(kind, league, q, prev) {
    const qs = kind === 'summary' ? 'event=' + q.get('event') : ['dates', 'limit', 'groups', 'fixture'].filter((k) => q.get(k)).map((k) => k + '=' + encodeURIComponent(q.get(k))).join('&');
    const base = kind === 'standings' ? SITE.replace('/apis/site/v2/', '/apis/v2/') : SITE;
    const t0 = Date.now();
    const ac = new AbortController(); const to = setTimeout(() => ac.abort(), 9000);
    let r;
    try { r = await fetch(base + '/' + league + '/' + kind + (qs ? '?' + qs : ''), { headers: { 'User-Agent': UA, Accept: 'application/json' }, signal: ac.signal }); }
    finally { clearTimeout(to); }
    if (!r.ok) { const e = new Error('HTTP ' + r.status); e.status = r.status; throw e; }
    const text = await r.text();
    stats.upstreamMs += Date.now() - t0;
    const th = require('crypto').createHash('sha1').update(text).digest('base64');
    if (prev && prev.th === th) { stats.reused = (stats.reused || 0) + 1; return { ...prev, at: Date.now() }; }
    const j = JSON.parse(text);
    const p = pack(j, Buffer.byteLength(text), (kind === 'scoreboard' || kind.endsWith('/schedule')) ? KEEP_SB : KEEP);
    stats.built++;
    return { ...p, th, at: Date.now(), ttl: ttlFor(kind, q, j) };
  }

  // Mirrored paths: site API scoreboard / summary / teams / team / schedule / roster, and the v2 standings.
  const PATH = /^\/x\/(site|v2)\/([a-z\-]+\/[a-z0-9.\-]+)\/(scoreboard|summary|standings|teams|teams\/\d{1,8}|teams\/\d{1,8}\/schedule|teams\/\d{1,8}\/roster)$/;
  async function handle(p, url, req, res) {
    const m = PATH.exec(p); if (!m) return false;
    const api = m[1], league = m[2], kind = m[3], q = url.searchParams;
    if ((api === 'v2') !== (kind === 'standings')) { res.writeHead(400); res.end(); return true; }
    if (kind === 'summary' && !/^\d{1,12}$/.test(q.get('event') || '')) { res.writeHead(400); res.end(); return true; }
    if (kind === 'scoreboard' && !/^\d{6,8}(-\d{8})?$/.test(q.get('dates') || '')) { res.writeHead(400); res.end(); return true; }
    stats.req++;
    const k = keyOf('/' + league + '/' + kind, q);
    let e = mem.get(k);
    if (!e || Date.now() - e.at > e.ttl) {
      try {
        let f = inflight.get(k);
        if (!f) { f = build(kind, league, q, e).finally(() => inflight.delete(k)); inflight.set(k, f); }
        e = await f; put(k, e);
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
    return { e: String(e.id), c: String(c.id || e.id), st: st.type?.state || null, sn: st.type?.name || null, sd: st.type?.shortDetail || null, d: st.type?.detail || null,
      p: st.period ?? null, k: typeof st.clock === 'number' ? st.clock : null, dc: st.displayClock || null, s };
  }

  // ---- /x/u: generic cached pass-through
  const IMG_DIR = path.join(dataDir, 'xu');
  try { fs.mkdirSync(IMG_DIR, { recursive: true }); } catch {}
  const umem = new Map(); let umemBytes = 0; const UMAX = 48 * 1024 * 1024;
  const uflight = new Map();
  const ustats = { req: 0, hit: 0, diskHit: 0, fetched: 0, bytesOut: 0, errors: 0, n304: 0 };
  function uput(k, e) {
    const o = umem.get(k); if (o) { umemBytes -= o.size; umem.delete(k); }
    umem.set(k, e); umemBytes += e.size;
    while (umemBytes > UMAX && umem.size > 1) { const [k0, e0] = umem.entries().next().value; umem.delete(k0); umemBytes -= e0.size; }
  }
  const isImg = (ct) => /^image\//.test(ct || '');
  function ttlU(host, ct) {
    if (isImg(ct)) return 7 * 86400000;
    if (host === 'site.api.espn.com' || host === 'site.web.api.espn.com' || host === 'sports.core.api.espn.com') return 20000;
    if (host === 'api.open-meteo.com') return 1800000;
    return 600000;
  }
  const fileOf = (k) => path.join(IMG_DIR, crypto.createHash('sha1').update(k).digest('hex'));
  async function fetchU(target) {
    const ac = new AbortController(); const to = setTimeout(() => ac.abort(), 12000);
    try {
      const r = await fetch(target, { headers: { 'User-Agent': UA, Accept: '*/*' }, signal: ac.signal, redirect: 'follow' });
      const buf = Buffer.from(await r.arrayBuffer());
      const ct = r.headers.get('content-type') || 'application/octet-stream';
      return { status: r.status, ct, buf };
    } finally { clearTimeout(to); }
  }
  let trimAt = 0;
  function trimDisk() {
    if (Date.now() - trimAt < 600000) return; trimAt = Date.now();
    try {
      const files = fs.readdirSync(IMG_DIR).map((f) => { const st = fs.statSync(path.join(IMG_DIR, f)); return { f, t: st.mtimeMs, n: st.size }; }).sort((a, b) => a.t - b.t);
      let total = files.reduce((a, x) => a + x.n, 0);
      for (const x of files) { if (total < 1.5e9) break; fs.unlinkSync(path.join(IMG_DIR, x.f)); total -= x.n; }
    } catch (e) { log('xu trim', e.message); }
  }
  async function handleU(url, req, res) {
    const raw = url.searchParams.get('url') || '';
    let t; try { t = new URL(raw); } catch { res.writeHead(400); res.end(); return; }
    if (t.protocol !== 'https:' || !HOSTS.has(t.hostname)) { res.writeHead(403); res.end(); return; }
    ustats.req++;
    const k = t.toString();
    let e = umem.get(k);
    if (e && Date.now() - e.at > e.ttl) e = null;
    if (!e) {
      // Pictures: disk copy first.
      const f = fileOf(k);
      try {
        const st = fs.statSync(f + '.bin');
        if (Date.now() - st.mtimeMs < 7 * 86400000) {
          const meta = JSON.parse(fs.readFileSync(f + '.json', 'utf8'));
          const buf = fs.readFileSync(f + '.bin');
          e = { at: Date.now(), ttl: 3600000, status: 200, ct: meta.ct, buf, gz: null, etag: meta.etag, size: buf.length };
          ustats.diskHit++;
        }
      } catch {}
      if (!e) {
        try {
          let fl = uflight.get(k);
          if (!fl) { fl = fetchU(k).finally(() => uflight.delete(k)); uflight.set(k, fl); }
          const r = await fl;
          ustats.fetched++;
          const etag = '"' + crypto.createHash('sha1').update(r.buf).digest('hex').slice(0, 20) + '"';
          const text = /json|text|xml|javascript/.test(r.ct);
          const gz = text && r.buf.length > 512 ? zlib.gzipSync(r.buf, { level: 6 }) : null;
          e = { at: Date.now(), ttl: r.status === 200 ? ttlU(t.hostname, r.ct) : 60000, status: r.status, ct: r.ct, buf: r.buf, gz, etag, size: r.buf.length + (gz ? gz.length : 0) };
          if (r.status === 200 && isImg(r.ct)) {
            fs.promises.writeFile(f + '.bin', r.buf).then(() => fs.promises.writeFile(f + '.json', JSON.stringify({ ct: r.ct, etag }))).catch(() => {});
            trimDisk();
          }
        } catch (err) { ustats.errors++; res.writeHead(502, { 'Cache-Control': 'no-store' }); res.end(); return; }
      }
      if (!isImg(e.ct) || e.size < 512 * 1024) uput(k, e);
    } else ustats.hit++;
    if (e.status !== 200) { res.writeHead(e.status, { 'X-Up': '1', 'Cache-Control': 'no-store' }); res.end(); return; }
    if (req.headers['if-none-match'] === e.etag) { ustats.n304++; res.writeHead(304, { ETag: e.etag }); res.end(); return; }
    const useGz = e.gz && /\bgzip\b/.test(req.headers['accept-encoding'] || '');
    const body = useGz ? e.gz : e.buf;
    ustats.bytesOut += body.length;
    res.writeHead(200, { 'Content-Type': e.ct, ETag: e.etag, 'Content-Length': body.length, 'Cache-Control': isImg(e.ct) ? 'public, max-age=604800' : 'no-store', ...(useGz ? { 'Content-Encoding': 'gzip' } : {}) });
    res.end(body);
  }

  const routes = { 'GET /x/u': (req, res, url) => handleU(url, req, res), 'GET /x/ustats': (req, res) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ ...ustats, entries: umem.size, memMB: Math.round(umemBytes / 1048576) })); }, 'GET /x/stats': (req, res) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ ...stats, entries: mem.size, memMB: Math.round(memBytes / 1048576), logos: logos.size, rssMB: Math.round(process.memoryUsage().rss / 1048576) })); } };
  return { handle, seed, diffOf, routes, prune, stats };
}
module.exports = { make };
